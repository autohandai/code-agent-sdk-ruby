# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "shellwords"

require_relative "configuration"
require_relative "cli_installer"
require_relative "errors"

module AutohandSDK
  # Process-generation ownership and JSON-RPC framing are kept together deliberately.
  # rubocop:disable-next Metrics/ClassLength
  class Transport
    PROCESS_STOP_TIMEOUT = 1.0
    READER_JOIN_TIMEOUT = 0.5
    READ_CHUNK_BYTES = 65_536
    COMPACT_THRESHOLD_BYTES = 65_536
    STDERR_LINE_LIMIT = 50
    MD_EXT_RE = /\.md\z/i
    PATH_SEP_RE = %r{[/\\]}
    BUNDLER_SCRUB_KEYS = %w[RUBYOPT RUBYLIB GEM_HOME GEM_PATH].freeze

    class Waiter
      def initialize
        @mutex = Mutex.new
        @condition = ConditionVariable.new
        @resolved = false
        @value = nil
        @error = nil
      end

      def resolve(value)
        @mutex.synchronize do
          return if @resolved

          @resolved = true
          @value = value
          @condition.broadcast
        end
      end

      def reject(error)
        @mutex.synchronize do
          return if @resolved

          @resolved = true
          @error = error
          @condition.broadcast
        end
      end

      def wait(timeout:, message:)
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout

        @mutex.synchronize do
          until @resolved
            remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
            raise RequestTimeoutError, message if remaining <= 0

            @condition.wait(@mutex, remaining)
          end

          raise @error if @error

          @value
        end
      end
    end

    Generation = Struct.new(
      :id,
      :stdin,
      :stdout,
      :stderr,
      :wait_thread,
      :stdout_thread,
      :stderr_thread,
      :starting,
      :stopping,
      :startup_error,
      :pending_termination_error,
      keyword_init: true
    )

    def initialize(config = nil, **)
      @config = Configuration.from(config, **)
      @request_id = 0
      @pending = {}
      @pending_mutex = Mutex.new
      @notification_callbacks = Hash.new { |hash, key| hash[key] = [] }
      @termination_callbacks = []
      @callbacks_mutex = Mutex.new
      @stderr_lines = []
      @stderr_mutex = Mutex.new
      @state_mutex = Mutex.new
      @lifecycle_mutex = Mutex.new
      @write_mutex = Mutex.new
      @generation_sequence = 0
      @generation = nil
      @last_startup_error = nil
    end

    def stderr_tail
      @stderr_mutex.synchronize { @stderr_lines.join("\n") }
    end

    def generation_id
      current_generation&.id
    end

    def start
      deferred_error = nil
      failed_generation = nil

      @lifecycle_mutex.synchronize do
        return self if running?

        retire_stale_generation
        copy_skill_files if @config.copy_skill_files && (@config.skills.any? || @config.skill_files.any?)

        generation = spawn_generation
        activate_generation(generation)
        generation.stdout_thread = Thread.new { read_stdout(generation) }
        generation.stderr_thread = Thread.new { read_stderr(generation) }
        Thread.pass

        deferred_error, alive = finish_generation_startup(generation)
        unless alive
          error = resolve_startup_exit_error(generation, deferred_error)
          claimed = shutdown_generation(generation, error: error)
          failed_generation = generation if deferred_error && claimed
          deferred_error = error if failed_generation
          raise error
        end
      end

      self
    ensure
      notify_termination(deferred_error, failed_generation.id) if failed_generation
    end

    def stop
      @lifecycle_mutex.synchronize do
        @state_mutex.synchronize { @last_startup_error = nil }
        generation = current_generation
        return self unless generation

        shutdown_generation(
          generation,
          error: TransportError.new("Transport stopped before receiving a response")
        )
      end

      self
    end

    def request(method, params = {})
      generation = current_running_generation
      unless generation
        startup_err = await_startup_error(current_generation)
        raise startup_err if startup_err

        raise TransportNotStartedError, "Transport not started"
      end

      request_id = next_request_id
      waiter = Waiter.new
      @pending_mutex.synchronize { @pending[request_id] = waiter }

      payload = {
        jsonrpc: "2.0",
        method: method,
        params: params || {},
        id: request_id
      }

      begin
        @write_mutex.synchronize do
          unless generation_current_and_running?(generation)
            startup_err = await_startup_error(generation)
            raise startup_err if startup_err

            raise TransportNotStartedError, "Transport generation is no longer running"
          end

          generation.stdin.write("#{JSON.generate(payload)}\n")
          generation.stdin.flush
        end
      rescue IOError, Errno::EPIPE => e
        remove_waiter(request_id)
        startup_err = await_startup_error(generation)
        raise startup_err if startup_err

        raise TransportError,
              "Failed to write RPC request #{method} to CLI stdin#{format_stderr_tail}: #{e.message}"
      end

      response = waiter.wait(timeout: @config.timeout.to_f / 1_000, message: "Request timeout: #{method}")
      remove_waiter(request_id)
      raise_rpc_error(method, response) if response.key?("error")

      response["result"]
    ensure
      remove_waiter(request_id) if request_id
    end

    def on_notification(method, &block)
      raise ArgumentError, "notification callback required" unless block

      @callbacks_mutex.synchronize { @notification_callbacks[method] << block }
      lambda do
        @callbacks_mutex.synchronize { @notification_callbacks[method].delete(block) }
      end
    end

    def on_termination(&block)
      raise ArgumentError, "termination callback required" unless block

      @callbacks_mutex.synchronize { @termination_callbacks << block }
      -> { @callbacks_mutex.synchronize { @termination_callbacks.delete(block) } }
    end

    def running?
      generation = current_generation
      generation ? generation_running?(generation) : false
    end

    private

    def next_request_id
      @pending_mutex.synchronize do
        @request_id += 1
      end
    end

    def remove_waiter(request_id)
      @pending_mutex.synchronize { @pending.delete(request_id) }
    end

    def spawn_generation
      env = build_environment
      args = build_args
      stdin, stdout, stderr, wait_thread = Open3.popen3(
        env,
        *args,
        chdir: @config.cwd,
        unsetenv_others: true
      )
      stdin.sync = true
      @stderr_mutex.synchronize { @stderr_lines.clear }
      @state_mutex.synchronize { @last_startup_error = nil }

      Generation.new(
        id: next_generation_id,
        stdin: stdin,
        stdout: stdout,
        stderr: stderr,
        wait_thread: wait_thread,
        starting: true,
        stopping: false,
        startup_error: nil,
        pending_termination_error: nil
      )
    end

    def next_generation_id
      @state_mutex.synchronize do
        @generation_sequence += 1
      end
    end

    def activate_generation(generation)
      @state_mutex.synchronize { @generation = generation }
    end

    def current_generation
      @state_mutex.synchronize { @generation }
    end

    def current_running_generation
      @state_mutex.synchronize do
        generation = @generation
        generation if generation && !generation.stopping && generation.wait_thread.alive?
      end
    end

    def generation_running?(generation)
      @state_mutex.synchronize do
        @generation.equal?(generation) && !generation.stopping && generation.wait_thread.alive?
      end
    end

    def generation_current_and_running?(generation)
      generation_running?(generation)
    end

    def retire_stale_generation
      generation = current_generation
      return unless generation

      shutdown_generation(
        generation,
        error: TransportError.new("Previous CLI transport generation ended")
      )
    end

    def shutdown_generation(generation, error:)
      claimed = @state_mutex.synchronize do
        next unless @generation.equal?(generation)

        generation.stopping = true
        @generation = nil
        generation
      end
      return unless claimed

      fail_pending_requests(error)
      @write_mutex.synchronize { close_io(generation.stdin) }
      terminate_process(generation)
      close_io(generation.stdout)
      close_io(generation.stderr)
      join_reader_threads(generation)
      generation
    end

    def finish_generation_startup(generation)
      @state_mutex.synchronize do
        alive = @generation.equal?(generation) &&
                !generation.stopping &&
                generation.pending_termination_error.nil? &&
                generation.wait_thread.alive?
        generation.starting = false if alive
        [generation.pending_termination_error, alive]
      end
    end

    def resolve_startup_exit_error(generation, deferred_error)
      startup_err = await_startup_error(generation)
      return startup_err if startup_err
      return deferred_error || TransportError.new("CLI stdout closed") if generation.wait_thread.alive?

      generation.stderr_thread&.join(0.2)
      code = generation.wait_thread.value&.exitstatus
      TransportError.new("CLI process exited during startup with code #{code}#{format_stderr_tail}")
    end

    def handle_unexpected_termination(generation, error)
      deferred = @state_mutex.synchronize do
        if generation.starting
          if generation.pending_termination_error.nil? || error.is_a?(StartupRPCError)
            generation.pending_termination_error = error
          end
          true
        else
          false
        end
      end
      return if deferred

      claimed = @lifecycle_mutex.synchronize do
        shutdown_generation(generation, error: error)
      end
      notify_termination(error, generation.id) if claimed
    end

    def join_reader_threads(generation)
      [generation.stdout_thread, generation.stderr_thread].each do |thread|
        next unless thread
        next if thread.equal?(Thread.current)
        next if thread.join(READER_JOIN_TIMEOUT)

        thread.kill
        thread.join(READER_JOIN_TIMEOUT)
      end
      generation.stdout_thread = nil
      generation.stderr_thread = nil
    end

    def notify_termination(error, generation_id)
      callbacks = @callbacks_mutex.synchronize { @termination_callbacks.dup }
      callbacks.each do |callback|
        case callback.arity
        when 0 then callback.call
        when 1 then callback.call(error)
        else callback.call(error, generation_id)
        end
      rescue StandardError => e
        @config.logger.error("Unhandled termination callback error: #{e.class}: #{e.message}")
      end
    end

    def build_args
      args = [cli_binary, "--mode", "rpc"]
      append_current_runtime_options(args)
      append_cli3_runtime_options(args)
      append_flag(args, "--unrestricted", @config.unrestricted)
      append_flag(args, "--restricted", @config.restricted)
      append_flag(args, "--plan", @config.plan)
      append_flag(args, "--auto-mode", @config.auto_mode)
      append_flag(args, "--auto-skill", @config.auto_skill)
      append_context_compact(args)
      append_session_options(args)
      append_value(args, "--max-tokens", @config.max_tokens)
      append_value(args, "--compression-threshold", @config.compression_threshold)
      append_value(args, "--summarization-threshold", @config.summarization_threshold)
      append_skill_and_permission_options(args)
      append_limit_and_prompt_options(args)
      @config.add_dir.each { |directory| append_value(args, "--add-dir", directory) }
      args.concat(@config.extra_args)
      args
    end

    def append_session_options(args)
      append_flag(args, "--persist-session", @config.persist_session)
      append_value(args, "--session-id", @config.session_id)
      append_flag(args, "--resume", @config.resume)
      append_flag(args, "--continue", @config.continue_session)
      append_value(args, "--sdk-session-reference", @config.sdk_session_reference)
      append_flag(args, "--sdk-resume-last", @config.sdk_resume_last)
      append_value(args, "--session-path", @config.session_path)
      append_value(args, "--auto-save-interval", @config.auto_save_interval)
    end

    def append_skill_and_permission_options(args)
      append_value(args, "--skills", @config.skills.join(",")) unless @config.skills.empty?
      append_value(args, "--skill-sources", normalized_skill_sources.join(",")) unless normalized_skill_sources.empty?
      append_flag(args, "--install-missing-skills", @config.install_missing_skills)
      append_value(args, "--permission-mode", @config.permission_mode) if startup_permission_mode?
      unless @config.permission_allow_list.empty?
        append_value(args, "--permission-allow-list", @config.permission_allow_list.join(","))
      end
      unless @config.permission_deny_list.empty?
        append_value(args, "--permission-deny-list", @config.permission_deny_list.join(","))
      end
      append_value(args, "--allowed-tools", @config.allowed_tools.join(",")) unless @config.allowed_tools.empty?
      return if @config.disallowed_tools.empty?

      append_value(args, "--disallowed-tools", @config.disallowed_tools.join(","))
    end

    def append_limit_and_prompt_options(args)
      append_value(args, "--max-iterations", @config.max_iterations)
      append_value(args, "--max-runtime", @config.max_runtime)
      append_value(args, "--max-cost", @config.max_cost)
      append_value(args, "--max-requests", @config.max_requests)
      append_value(args, "--max-duration", @config.max_duration)
      append_value(args, "--sys-prompt", @config.sys_prompt)
      append_value(args, "--append-sys-prompt", @config.append_sys_prompt)
      append_value(args, "--model", @config.model)
      append_value(args, "--temperature", @config.temperature)
      append_value(args, "--yolo", @config.yolo)
      append_value(args, "--yolo-timeout", @config.yolo_timeout)
    end

    def append_current_runtime_options(args)
      append_flag(args, "--bare", @config.bare)
      args << "--no-idle-logout" if @config.idle_logout == false
      append_flag(args, "--auto-commit", @config.auto_commit)
      append_flag(args, "--agents-md-create", @config.agents_md_create)
      append_flag(args, "--agents-md-auto-update", @config.agents_md_auto_update)
      args << "--agents-md" if @config.agents_md_enable == true
      args << "--no-agents-md" if @config.agents_md_enable == false
      append_value(args, "--agents-md-path", @config.agents_md_path)
      append_value(args, "--fork", @config.fork)
      append_value(args, "--system-prompt-file", @config.system_prompt_file)
      append_value(args, "--append-system-prompt-file", @config.append_system_prompt_file)
      append_value(args, "--display-language", @config.display_language)
      append_value(args, "--mcp-config", @config.mcp_config)
      append_value(args, "--agents", @config.agents)
      append_value(args, "--plugin-dir", @config.plugin_dir)
    end

    def append_cli3_runtime_options(args)
      args << "--no-daemon" if @config.no_daemon || @config.daemon == false
      append_flag(args, "--offline", @config.offline)
      append_flag(args, "--ephemeral", @config.ephemeral)
      append_worktree_option(args)
      if @config.client_context && !@config.client_context.empty?
        ctx = @config.client_context == "chrome" ? "browser" : @config.client_context
        append_value(args, "--client-context", ctx)
      end
      append_dream_and_browser_options(args)
      append_value(args, "--search-engine", @config.search_engine) if present_string?(@config.search_engine)
      append_value(args, "--profile", @config.profile) if present_string?(@config.profile)
      merged_overrides.each { |entry| append_value(args, "--set", entry) }
      return unless sdk_settings_envelope_needed?

      append_value(args, "--sdk-settings-version", @config.sdk_settings_version || 1)
    end

    def append_dream_and_browser_options(args)
      args << "--dream" << "on" if @config.dream == true
      args << "--no-dream" if @config.dream == false
      args << "--browser" if @config.browser == true
      args << "--no-browser" if @config.browser == false
    end

    def sdk_settings_envelope_needed?
      !(@config.sdk_settings_version.nil? && effective_run_settings.nil? &&
        !@config.env_vars.key?("AUTOHAND_RUN_SETTINGS"))
    end

    def append_worktree_option(args)
      case @config.worktree
      when true
        args << "--worktree"
      when false
        args << "--no-worktree"
      when String
        append_value(args, "--worktree", @config.worktree) unless @config.worktree.empty?
      end
    end

    def merged_overrides
      (@config.set + @config.config_overrides).map(&:to_s).reject(&:empty?).uniq
    end

    def present_string?(value)
      !value.nil? && !value.to_s.empty?
    end

    def build_environment
      env = clean_subprocess_environment.merge("AUTOHAND_STREAM_TOOL_OUTPUT" => "1")
      if @config.provider == "autohandai"
        env["AUTOHAND_AI_PLAN"] = @config.autohand_ai_plan || "cloud"
        env["AUTOHAND_AI_API_KEY"] = @config.api_key if @config.api_key
        env["AUTOHAND_AI_BASE_URL"] = @config.base_url if @config.base_url
      end
      env.merge!(@config.env_vars)
      envelope = effective_run_settings
      env["AUTOHAND_RUN_SETTINGS"] = JSON.generate(envelope) if envelope
      env["AUTOHAND_PROVIDER"] = @config.provider if @config.provider
      env
    end

    def effective_run_settings
      base = @config.run_settings.is_a?(Hash) ? @config.run_settings.transform_keys(&:to_s) : {}
      provider = @config.provider
      return base.empty? ? nil : base unless provider

      section = build_provider_run_section(provider)
      return base.empty? ? nil : base if section.empty?

      section["model"] ||= @config.model if @config.model
      merge_provider_section(base, provider, section)
    end

    def build_provider_run_section(provider)
      section = {}
      populate_non_autohandai_credentials(section, provider) unless provider == "autohandai"
      section["reasoningEffort"] = @config.reasoning_effort if @config.reasoning_effort
      populate_provider_auth_modes(section, provider)
      section
    end

    def populate_non_autohandai_credentials(section, provider)
      if @config.api_key
        key_name = provider == "vertexai" ? "authToken" : "apiKey"
        section[key_name] = @config.api_key
        section["authMode"] = "api-key" if %w[openai xai].include?(provider)
        section["authMethod"] = "api-key" if provider == "azure"
        section["authMode"] = "bedrock-api-key" if provider == "bedrock"
      end
      return unless @config.base_url

      url_key = %w[vertexai bedrock].include?(provider) ? "endpoint" : "baseUrl"
      section[url_key] = @config.base_url
    end

    def populate_provider_auth_modes(section, provider)
      case provider
      when "openai"
        section["authMode"] = @config.openai_auth_mode if @config.openai_auth_mode
      when "xai"
        section["authMode"] = @config.xai_auth_mode if @config.xai_auth_mode
      when "bedrock"
        section["apiMode"] = @config.bedrock_api_mode if @config.bedrock_api_mode
        section["authMode"] = @config.bedrock_auth_mode if @config.bedrock_auth_mode
      end
    end

    def merge_provider_section(base, provider, section)
      result = base.dup
      if provider.start_with?("custom:")
        id = provider.delete_prefix("custom:")
        custom = (result["customProviders"] || {}).transform_keys(&:to_s)
        custom[id] = (custom[id] || {}).transform_keys(&:to_s).merge(section)
        result["customProviders"] = custom
      elsif provider.start_with?("extension:")
        ext = (result["extensionProviders"] || {}).transform_keys(&:to_s)
        ext[provider] = (ext[provider] || {}).transform_keys(&:to_s).merge(section)
        result["extensionProviders"] = ext
      else
        existing = result[provider].is_a?(Hash) ? result[provider].transform_keys(&:to_s) : {}
        result[provider] = existing.merge(section)
      end
      result
    end

    def clean_subprocess_environment
      base_env = if defined?(::Bundler) && ::Bundler.respond_to?(:unbundled_env)
                   ::Bundler.unbundled_env
                 else
                   ENV.to_h
                 end

      base_env.reject do |key, _value|
        key.start_with?("BUNDLE_") || BUNDLER_SCRUB_KEYS.include?(key)
      end
    end

    def append_context_compact(args)
      case @config.context_compact
      when true then args << "--context-compact"
      when false then args << "--no-context-compact"
      end
    end

    def startup_permission_mode?
      @config.permission_mode && @config.permission_mode != "plan"
    end

    def append_flag(args, flag, enabled)
      args << flag if enabled
    end

    def append_value(args, flag, value)
      return if value.nil?

      args << flag << value.to_s
    end

    def normalized_skill_sources
      @normalized_skill_sources ||= @config.skill_sources.filter_map do |source|
        case source
        when Hash
          normalized = Utils.normalize_hash(source)
          normalized[:name] || normalized[:path] || normalized[:url]
        else
          source
        end
      end.map(&:to_s)
    end

    def cli_binary
      AutohandSDK::CLIInstaller.detect!(
        explicit_path: @config.cli_path,
        path: @config.env_vars.fetch("PATH", ENV.fetch("PATH", nil))
      )
    end

    def copy_skill_files
      skills_dir = File.join(Dir.home, ".autohand", "skills")
      skill_files = (@config.skill_files + @config.skills).select { |skill| skill_file_reference?(skill) }

      skill_files.each do |skill|
        raw_path = File.expand_path(skill.to_s, @config.cwd)
        next unless File.file?(raw_path)

        name = skill_name_for_path(skill.to_s)
        destination = File.join(skills_dir, name, "SKILL.md")
        FileUtils.mkdir_p(File.dirname(destination))
        FileUtils.cp(raw_path, destination)
      end
    end

    def skill_file_reference?(skill)
      value = skill.to_s
      value.include?("/") || value.include?("\\") || MD_EXT_RE.match?(value)
    end

    def skill_name_for_path(path)
      parts = path.split(PATH_SEP_RE).reject { |part| part.empty? || part == "." || part == ".." }
      name = parts.last || "custom-skill"
      name = parts[-2] if name.casecmp("SKILL.md").zero? && parts.length > 1
      name.sub(MD_EXT_RE, "")
    end

    # Cursor-compacted binary chunk reader: zero O(N^2) string shifts on large NDJSON streams.
    def read_stdout(generation)
      error = nil
      buffer = "".b
      read_offset = 0
      chunk = "".b

      until generation.stopping
        begin
          generation.stdout.readpartial(READ_CHUNK_BYTES, chunk)
        rescue EOFError
          if read_offset < buffer.bytesize
            tail = buffer.byteslice(read_offset, buffer.bytesize - read_offset)
            handle_stdout_line(tail, generation)
          end
          break
        end

        buffer << chunk
        until generation.stopping
          newline_index = buffer.byteindex("\n", read_offset)
          break unless newline_index

          line_end = if newline_index > read_offset && buffer.getbyte(newline_index - 1) == 13
                       newline_index - 1
                     else
                       newline_index
                     end
          if line_end > read_offset
            frame = buffer.byteslice(read_offset, line_end - read_offset)
            handle_stdout_line(frame, generation)
          end
          read_offset = newline_index + 1
        end

        next unless read_offset.positive? &&
                    (read_offset >= COMPACT_THRESHOLD_BYTES || read_offset * 2 >= buffer.bytesize)

        if read_offset == buffer.bytesize
          buffer.clear
        else
          buffer.bytesplice(0, read_offset, "".b)
        end
        read_offset = 0
      end
    rescue IOError
      error = TransportError.new("CLI stdout closed")
    rescue StandardError => e
      error = TransportError.new("Failed reading CLI stdout: #{e.message}")
    ensure
      unless generation.stopping
        handle_unexpected_termination(
          generation,
          generation.startup_error || error || TransportError.new("CLI stdout closed")
        )
      end
    end

    def handle_stdout_line(line, generation = current_generation)
      encoded = line.encoding == Encoding::UTF_8 ? line : line.dup.force_encoding(Encoding::UTF_8)
      message = JSON.parse(encoded)
      if message.is_a?(Array)
        message.each { |item| handle_rpc_message(item, generation) if item.is_a?(Hash) }
      elsif message.is_a?(Hash)
        handle_rpc_message(message, generation)
      end
    rescue JSON::ParserError, EncodingError
      @config.logger.debug("Ignoring non-JSON RPC stdout line: #{line.inspect}") if @config.debug
    end

    def handle_rpc_message(message, generation = current_generation)
      if message.key?("id")
        if message["id"].nil? && message["error"].is_a?(Hash)
          handle_null_id_error(message["error"], generation)
          return
        end
        waiter_for(message["id"])&.resolve(message)
        return
      end

      method = message["method"]
      return unless method.is_a?(String)

      raw_params = message["params"]
      params = raw_params.is_a?(Hash) ? raw_params.dup : { "value" => raw_params }
      params.instance_variable_set(:@autohand_raw_params, raw_params)
      params["_method"] = method
      callbacks_for(method).each { |callback| safely_call_notification(callback, params) }
    end

    def handle_null_id_error(err, generation)
      code = err["code"].is_a?(Integer) ? err["code"] : nil
      startup_err = StartupRPCError.new(
        (err["message"] || "CLI startup failed").to_s,
        code: code,
        data: err["data"]
      )
      @state_mutex.synchronize { @last_startup_error = startup_err }
      if generation
        generation.startup_error = startup_err
        handle_unexpected_termination(generation, startup_err)
      else
        fail_pending_requests(startup_err)
      end
    end

    def await_startup_error(generation)
      err = generation&.startup_error || @state_mutex.synchronize { @last_startup_error }
      return err if err

      reader = generation&.stdout_thread
      reader.join(0.2) if reader && !reader.equal?(Thread.current)
      generation&.startup_error || @state_mutex.synchronize { @last_startup_error }
    end

    def waiter_for(request_id)
      @pending_mutex.synchronize { @pending[request_id] }
    end

    def callbacks_for(method)
      @callbacks_mutex.synchronize do
        @notification_callbacks[method].dup + @notification_callbacks["*"].dup
      end
    end

    def safely_call_notification(callback, params)
      callback.call(params)
    rescue StandardError => e
      @config.logger.error("Unhandled notification callback error: #{e.class}: #{e.message}")
    end

    def read_stderr(generation)
      generation.stderr.each_line(chomp: true) do |raw_line|
        break if generation.stopping

        text = raw_line.strip
        next if text.empty?

        @stderr_mutex.synchronize do
          @stderr_lines << text
          @stderr_lines.shift if @stderr_lines.length > STDERR_LINE_LIMIT
        end
        @config.logger.debug("[CLI stderr] #{text}") if @config.debug
      end
    rescue IOError
      nil
    end

    def raise_rpc_error(method, response)
      error = response["error"] || {}
      message = error["message"] || "RPC request failed: #{method}"
      raise RPCError.new(message, code: error["code"], data: error["data"])
    end

    def fail_pending_requests(error)
      waiters = @pending_mutex.synchronize do
        @pending.values.tap { @pending.clear }
      end
      waiters.each { |waiter| waiter.reject(error) }
    end

    def terminate_process(generation)
      return unless generation.wait_thread&.alive?

      Process.kill("TERM", generation.wait_thread.pid)
      return if generation.wait_thread.join(PROCESS_STOP_TIMEOUT)

      Process.kill("KILL", generation.wait_thread.pid)
      generation.wait_thread.join(PROCESS_STOP_TIMEOUT)
    rescue Errno::ESRCH, Errno::ECHILD
      nil
    end

    def close_io(io)
      io&.close unless io&.closed?
    rescue IOError, SystemCallError
      nil
    end

    def format_stderr_tail
      tail = stderr_tail
      tail.empty? ? "" : ":\n#{tail}"
    end
  end
end
