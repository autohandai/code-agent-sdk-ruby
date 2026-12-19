# frozen_string_literal: true

require "logger"

require_relative "errors"
require_relative "utils"

module AutohandSDK
  class Configuration
    BUILT_IN_PROVIDERS = %w[
      autohandai openrouter anthropic ollama llamacpp openai mlx llmgateway
      azure zai sakana vertexai xai cerebras nvidia deepseek bedrock
    ].freeze

    REASONING_EFFORTS = %w[none low medium high xhigh max].freeze
    OPENAI_AUTH_MODES = %w[api-key chatgpt].freeze
    XAI_AUTH_MODES = %w[api-key oauth].freeze
    BEDROCK_API_MODES = %w[converse openai-chat openai-responses].freeze
    BEDROCK_AUTH_MODES = %w[aws-credentials bedrock-api-key].freeze
    CLIENT_CONTEXTS = %w[cli vscode browser chrome slack api restricted blueprint].freeze
    SEARCH_ENGINES = %w[autohand browser-profile exa google brave duckduckgo parallel].freeze
    ENUM_VALIDATIONS = {
      reasoning_effort: REASONING_EFFORTS, openai_auth_mode: OPENAI_AUTH_MODES,
      xai_auth_mode: XAI_AUTH_MODES, bedrock_api_mode: BEDROCK_API_MODES,
      bedrock_auth_mode: BEDROCK_AUTH_MODES, client_context: CLIENT_CONTEXTS,
      search_engine: SEARCH_ENGINES
    }.freeze

    AUTOHAND_ENV_VARS = %w[
      AUTOHAND_PROVIDER AUTOHAND_RUN_SETTINGS AUTOHAND_DEBUG AUTOHAND_HOME
      AUTOHAND_API_URL AUTOHAND_AUTH_URL AUTOHAND_AUTH_API_URL AUTOHAND_ACCOUNT_ID
      AUTOHAND_API_KEY AUTOHAND_OFFLINE AUTOHAND_NO_IDLE_LOGOUT
      AUTOHAND_DISABLE_AUTO_REPORT AUTOHAND_CONFIG AUTOHAND_AI_API_KEY
      AUTOHAND_AI_BASE_URL AUTOHAND_AI_PLAN AUTOHAND_FEATURE_AUTOHAND_INFERENCE
      AUTOHAND_INFERENCE_ENABLED AUTOHAND_MODEL AUTOHAND_CLIENT_NAME
      AUTOHAND_CLIENT_VERSION AUTOHAND_CODE AUTOHAND_LOCALE AUTOHAND_NO_BANNER
      AUTOHAND_NON_INTERACTIVE AUTOHAND_PERMISSION_CALLBACK_TIMEOUT
      AUTOHAND_PERMISSION_CALLBACK_URL AUTOHAND_SECRET AUTOHAND_SHARE_URL
      AUTOHAND_SKIP_PING AUTOHAND_SKIP_UPDATE_CHECK AUTOHAND_SKIP_UPDATE_PROMPT
      AUTOHAND_STREAM_TOOL_OUTPUT AUTOHAND_TERMINAL_REGIONS
      AUTOHAND_THINKING_LEVEL AUTOHAND_TMUX_LAUNCHED AUTOHAND_YES
    ].freeze

    ATTRIBUTES = %i[
      cwd cli_path debug timeout startup_check auto_mode unrestricted restricted plan auto_skill model temperature
      reasoning_effort openai_auth_mode xai_auth_mode bedrock_api_mode bedrock_auth_mode
      max_iterations max_runtime max_cost max_requests max_duration sys_prompt append_sys_prompt yolo yolo_timeout
      allowed_tools disallowed_tools search_engine profile set config_overrides add_dir extra_args skills skill_files
      skill_sources install_missing_skills permission_mode permission_allow_list permission_deny_list plan_mode
      persist_session session_id resume continue_session session_path auto_save_interval context_compact max_tokens
      compression_threshold summarization_threshold copy_skill_files provider api_key base_url autohand_ai_plan
      env_vars bare daemon no_daemon offline ephemeral worktree client_context idle_logout dream browser fork
      sdk_session_reference sdk_resume_last sdk_settings_version run_settings display_language system_prompt_file
      append_system_prompt_file mcp_config agents plugin_dir features auto_commit agents_md_enable agents_md_create
      agents_md_path agents_md_auto_update
    ].freeze

    attr_accessor(*ATTRIBUTES)
    attr_writer :logger

    def self.valid_provider?(provider)
      value = provider.to_s
      return true if BUILT_IN_PROVIDERS.include?(value) || value == "blueprint-local"
      return value.bytesize > 7 if value.start_with?("custom:")
      return value.bytesize > 10 if value.start_with?("extension:")

      false
    end

    # rubocop:disable-next Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
    def self.detect_provider_from_model(model)
      downcased = model.to_s.downcase
      return "autohandai" if %w[fantail moa].include?(downcased) || downcased.start_with?("autohandai/")
      return "openrouter" if downcased.start_with?("openrouter/", "or/")
      return "bedrock" if downcased.start_with?("bedrock/") || downcased.include?("bedrock")
      return "sakana" if downcased.start_with?("sakana/") || downcased.include?("sakana")
      return "zai" if downcased.include?("glm") || downcased.include?("z-ai") || downcased.start_with?("zai/")
      return "anthropic" if downcased.include?("claude") || downcased.include?("anthropic")
      return "azure" if downcased.start_with?("azure/")
      return "openai" if %w[gpt- o1- o3- o4- openai].any? { |pat| downcased.include?(pat) }
      return "ollama" if downcased.start_with?("ollama/") || downcased.include?(":")
      return "mlx" if downcased.start_with?("mlx/")
      return "llamacpp" if downcased.start_with?("llamacpp/", "llama-cpp/")
      return "llmgateway" if downcased.include?("llmgateway") || downcased.start_with?("gateway/")
      return "xai" if downcased.include?("grok") || downcased.include?("xai")
      return "cerebras" if downcased.include?("cerebras")
      return "deepseek" if downcased.include?("deepseek")
      return "vertexai" if downcased.include?("vertex") || downcased.include?("gemini")
      return "nvidia" if downcased.include?("nvidia") || downcased.include?("nemotron")

      nil
    end

    def initialize(**options)
      raw_options = options
      normalized = merge_nested_options(Utils.normalize_hash(options))

      apply_core_options(normalized)
      apply_provider_options(normalized)
      apply_current_cli_options(normalized)
      apply_cli3_runtime_options(normalized)
      @env_vars = raw_env_vars(raw_options, normalized).transform_keys(&:to_s).transform_values(&:to_s)
      @logger = normalized[:logger]

      apply_skill_options(normalized)
      validate!
    end

    def self.from(config = nil, **)
      case config
      when nil
        new(**)
      when Configuration
        config.merge(**)
      when Hash
        new(**config, **)
      else
        raise ConfigurationError, "expected Configuration, Hash, or nil; got #{config.class}"
      end
    end

    def merge(**options)
      self.class.new(**to_h, **Utils.normalize_hash(options))
    end

    def to_h
      hash = ATTRIBUTES.to_h do |attribute|
        [attribute, public_send(attribute)]
      end
      hash[:logger] = @logger if @logger
      hash
    end

    def logger
      @logger ||= Logger.new($stderr)
    end

    def logger_configured?
      !@logger.nil?
    end

    private

    def apply_core_options(options)
      @cwd = options.fetch(:cwd, Dir.pwd)
      @cli_path = options[:cli_path]
      @debug = options.fetch(:debug, false)
      @timeout = options.fetch(:timeout, 300_000)
      @startup_check = options.fetch(:startup_check, true)
      @auto_mode = options[:auto_mode]
      @unrestricted = options[:unrestricted]
      @auto_skill = options[:auto_skill]
      @model = options[:model]
      @temperature = options[:temperature]
      @max_iterations = options[:max_iterations]
      @max_runtime = options[:max_runtime]
      # Deprecated: CLI-3 prefers max_iterations, max_runtime, max_tokens, or max_duration.
      @max_cost = options[:max_cost]
      @sys_prompt = options[:sys_prompt] || options[:system_prompt]
      @append_sys_prompt = options[:append_sys_prompt] || options[:append_system_prompt]
      @yolo = options[:yolo]
      @yolo_timeout = options[:yolo_timeout]
      @add_dir = Array(options[:add_dir] || options[:additional_directories])
      @extra_args = Array(options[:extra_args])
      apply_session_and_context_options(options)
    end

    def apply_session_and_context_options(options)
      @permission_mode = options[:permission_mode]
      @permission_allow_list = Array(options[:permission_allow_list])
      @permission_deny_list = Array(options[:permission_deny_list])
      @plan_mode = options[:plan_mode]
      @persist_session = options[:persist_session]
      @session_id = options[:session_id]
      @resume = options[:resume]
      @continue_session = options[:continue_session] || options[:continue]
      @session_path = options[:session_path]
      @auto_save_interval = options[:auto_save_interval]
      @context_compact = options[:context_compact]
      @max_tokens = options[:max_tokens]
      @compression_threshold = options[:compression_threshold] || options[:compact_threshold]
      @summarization_threshold = options[:summarization_threshold]
      @copy_skill_files = options.fetch(:copy_skill_files, true)
    end

    def apply_provider_options(options)
      @provider = options[:provider]&.to_s
      @api_key = options[:api_key]
      @base_url = options[:base_url]
      @autohand_ai_plan = options[:autohand_ai_plan]
      @reasoning_effort = options[:reasoning_effort]&.to_s
      @openai_auth_mode = options[:openai_auth_mode]&.to_s
      @xai_auth_mode = options[:xai_auth_mode]&.to_s
      @bedrock_api_mode = options[:bedrock_api_mode]&.to_s
      @bedrock_auth_mode = options[:bedrock_auth_mode]&.to_s
    end

    def raw_env_vars(raw_options, normalized_options)
      raw_options[:env_vars] ||
        raw_options["env_vars"] ||
        raw_options[:envVars] ||
        raw_options["envVars"] ||
        raw_options[:env] ||
        raw_options["env"] ||
        normalized_options[:env_vars] ||
        normalized_options[:env] ||
        {}
    end

    def apply_current_cli_options(options)
      @bare = options[:bare]
      @idle_logout = options[:idle_logout]
      @fork = options[:fork]
      @display_language = options[:display_language]
      @system_prompt_file = options[:system_prompt_file]
      @append_system_prompt_file = options[:append_system_prompt_file]
      @mcp_config = options[:mcp_config]
      @agents = options[:agents]
      @plugin_dir = options[:plugin_dir]
      @features = options[:features]
      @auto_commit = options[:auto_commit]
      @agents_md_enable = options[:agents_md_enable]
      @agents_md_create = options[:agents_md_create]
      @agents_md_path = options[:agents_md_path]
      @agents_md_auto_update = options[:agents_md_auto_update]
    end

    def apply_cli3_runtime_options(options)
      @restricted = options[:restricted]
      @plan = options[:plan]
      @daemon = options[:daemon]
      @no_daemon = options[:no_daemon]
      @offline = options[:offline]
      @ephemeral = options[:ephemeral]
      @worktree = options[:worktree]
      @client_context = options[:client_context]&.to_s
      @dream = options[:dream]
      @browser = options[:browser]
      @allowed_tools = Array(options[:allowed_tools])
      @disallowed_tools = Array(options[:disallowed_tools])
      @max_requests = options[:max_requests]
      @max_duration = options[:max_duration]
      @search_engine = options[:search_engine]&.to_s
      @profile = options[:profile]&.to_s
      @set = Array(options[:set])
      @config_overrides = Array(options[:config_overrides])
      @sdk_session_reference = options[:sdk_session_reference]
      @sdk_resume_last = options[:sdk_resume_last]
      @sdk_settings_version = options[:sdk_settings_version]
      @run_settings = options[:run_settings]
    end

    def merge_nested_options(options)
      merged = options.dup
      merge_section!(merged, :session)
      merge_section!(merged, :context)
      merge_permission_section!(merged)
      merged
    end

    def merge_section!(options, key)
      section = options[key]
      return options unless section.is_a?(Hash)

      options.merge!(section) { |_nested_key, outer, _inner| outer }
    end

    def merge_permission_section!(options)
      permissions = options[:permissions]
      return options unless permissions.is_a?(Hash)

      options[:permission_mode] ||= permissions[:mode]
      options[:permission_allow_list] ||= permissions[:allow_list]
      options[:permission_deny_list] ||= permissions[:deny_list]
      options
    end

    def apply_skill_options(options)
      raw_skills = options[:skill_refs] || options[:skills]

      if raw_skills.is_a?(Hash)
        @auto_skill = raw_skills[:auto_skill] unless raw_skills[:auto_skill].nil?
        @skill_sources = Array(raw_skills[:sources])
        @install_missing_skills = raw_skills[:install_missing] unless raw_skills[:install_missing].nil?
        @skills = Array(raw_skills[:skills])
      else
        @skill_sources = Array(options[:skill_sources])
        @install_missing_skills = options[:install_missing_skills]
        @skills = Array(raw_skills)
      end

      @skill_files = Array(options[:skill_files])
    end

    def validate!
      raise ConfigurationError, "timeout must be positive" unless timeout.to_i.positive?

      if temperature && !(0.0..2.0).cover?(temperature.to_f)
        raise ConfigurationError, "temperature must be between 0.0 and 2.0"
      end

      ENUM_VALIDATIONS.each do |attr, allowed|
        value = public_send(attr)
        next if value.nil? || allowed.include?(value)

        raise ConfigurationError, "#{attr} must be one of: #{allowed.join(", ")}"
      end

      validate_provider!
    end

    def validate_provider!
      return unless provider

      unless self.class.valid_provider?(provider)
        raise ConfigurationError, "unsupported provider identifier: #{provider}"
      end

      if provider == "autohandai" && autohand_ai_plan.to_s != "local" && api_key.to_s.empty?
        raise ConfigurationError, "Autohand AI provider requires api_key"
      end

      if provider == "xai" && xai_auth_mode == "api-key" && api_key.to_s.empty?
        raise ConfigurationError, "xAI provider with api-key auth mode requires api_key"
      end

      return unless provider == "bedrock" && bedrock_auth_mode == "bedrock-api-key" && api_key.to_s.empty?

      raise ConfigurationError, "Bedrock provider with bedrock-api-key auth mode requires api_key"
    end
  end
end
