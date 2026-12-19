# frozen_string_literal: true

require_relative "test_helper"
require "json"

# rubocop:disable-next Metrics/ClassLength
class CLI3ParityTest < SDKTestCase
  def test_built_in_dynamic_providers_reasoning_and_error_codes
    expected = %w[
      autohandai openrouter anthropic ollama llamacpp openai mlx llmgateway
      azure zai sakana vertexai xai cerebras nvidia deepseek bedrock
    ]

    assert_equal(expected.sort, AutohandSDK::Configuration::BUILT_IN_PROVIDERS.sort)
    assert(AutohandSDK::Configuration.valid_provider?("anthropic"))
    assert(AutohandSDK::Configuration.valid_provider?("sakana"))
    assert(AutohandSDK::Configuration.valid_provider?("bedrock"))
    assert(AutohandSDK::Configuration.valid_provider?("blueprint-local"))
    assert(AutohandSDK::Configuration.valid_provider?("custom:my-vllm"))
    assert(AutohandSDK::Configuration.valid_provider?("extension:corp-llm"))
    refute(AutohandSDK::Configuration.valid_provider?("custom:"))
    refute(AutohandSDK::Configuration.valid_provider?("extension:"))
    refute(AutohandSDK::Configuration.valid_provider?("invalid-provider"))

    assert_equal("sakana", AutohandSDK::Configuration.detect_provider_from_model("sakana/evo-1"))
    assert_equal("bedrock", AutohandSDK::Configuration.detect_provider_from_model("bedrock/anthropic.claude"))
    assert_equal("anthropic", AutohandSDK::Configuration.detect_provider_from_model("claude-sonnet-4-6"))

    %w[none low medium high xhigh max].each do |effort|
      cfg = AutohandSDK::Configuration.new(reasoning_effort: effort)

      assert_equal(effort, cfg.reasoning_effort)
    end

    assert_raises(AutohandSDK::ConfigurationError) do
      AutohandSDK::Configuration.new(reasoning_effort: "extreme")
    end

    assert_equal("oauth", AutohandSDK::Configuration.new(provider: "xai", xai_auth_mode: "oauth").xai_auth_mode)
    assert_raises(AutohandSDK::ConfigurationError) do
      AutohandSDK::Configuration.new(provider: "xai", xai_auth_mode: "api-key")
    end

    assert_equal(-32_010, AutohandSDK::JSON_RPC_ERROR_CODES.fetch(:initialization_failed))
    assert_equal(-32_011, AutohandSDK::JSON_RPC_ERROR_CODES.fetch(:authentication_required))
    assert_equal(-32_016, AutohandSDK::JSON_RPC_ERROR_CODES.fetch(:output_invalid))
    assert_equal(17, AutohandSDK::JSON_RPC_ERROR_CODES.length)
  end

  def test_validates_auth_api_modes_client_context_and_search_engine
    valid_cfg = AutohandSDK::Configuration.new(
      openai_auth_mode: "chatgpt",
      xai_auth_mode: "oauth",
      bedrock_api_mode: "openai-responses",
      bedrock_auth_mode: "aws-credentials",
      client_context: "blueprint",
      search_engine: "parallel"
    )

    assert_equal("chatgpt", valid_cfg.openai_auth_mode)
    assert_equal("openai-responses", valid_cfg.bedrock_api_mode)
    assert_equal("blueprint", valid_cfg.client_context)
    assert_equal("parallel", valid_cfg.search_engine)

    invalid_cases = [
      { openai_auth_mode: "bogus" },
      { xai_auth_mode: "bogus" },
      { bedrock_api_mode: "bogus" },
      { bedrock_auth_mode: "bogus" },
      { client_context: "bogus" },
      { search_engine: "bogus" }
    ]

    invalid_cases.each do |opts|
      assert_raises(AutohandSDK::ConfigurationError) { AutohandSDK::Configuration.new(**opts) }
    end

    assert_raises(AutohandSDK::ConfigurationError) do
      AutohandSDK::Configuration.new(provider: "bedrock", bedrock_auth_mode: "bedrock-api-key")
    end
  end

  def test_cli3_startup_flags_and_run_settings_envelope
    transport = AutohandSDK::Transport.new(
      cli_path: @cli_path,
      cwd: Dir.pwd,
      timeout: 2_000,
      provider: "extension:corp-llm",
      auto_commit: true,
      daemon: false,
      offline: true,
      ephemeral: true,
      worktree: "feat-branch",
      client_context: "chrome",
      restricted: true,
      plan: true,
      allowed_tools: ["read_file", "run_command(git:*)"],
      disallowed_tools: ["delete_file"],
      max_requests: 25,
      max_duration: 120,
      search_engine: "exa",
      profile: "ci",
      set: ["model.temperature=0.2"],
      config_overrides: ["dream.enabled=false"],
      dream: true,
      browser: false,
      sdk_session_reference: "sess-ref-9",
      sdk_resume_last: true,
      run_settings: { features: { usageV2: true } }
    )
    transport.start
    argv = transport.request("autohand.argv")

    assert_includes(argv, "--auto-commit")
    refute_includes(argv, "-c")
    assert_includes(argv, "--no-daemon")
    assert_includes(argv, "--offline")
    assert_includes(argv, "--ephemeral")
    assert_equal("feat-branch", argv.fetch(argv.index("--worktree") + 1))
    assert_equal("browser", argv.fetch(argv.index("--client-context") + 1))
    assert_includes(argv, "--restricted")
    assert_includes(argv, "--plan")
    assert_equal("read_file,run_command(git:*)", argv.fetch(argv.index("--allowed-tools") + 1))
    assert_equal("delete_file", argv.fetch(argv.index("--disallowed-tools") + 1))
    assert_equal("25", argv.fetch(argv.index("--max-requests") + 1))
    assert_equal("120", argv.fetch(argv.index("--max-duration") + 1))
    assert_equal("exa", argv.fetch(argv.index("--search-engine") + 1))
    assert_equal("ci", argv.fetch(argv.index("--profile") + 1))
    set_values = argv.each_index.select { |idx| argv[idx] == "--set" }.map { |idx| argv[idx + 1] }

    assert_equal(["model.temperature=0.2", "dream.enabled=false"], set_values)
    assert_equal("on", argv.fetch(argv.index("--dream") + 1))
    assert_includes(argv, "--no-browser")
    assert_equal("sess-ref-9", argv.fetch(argv.index("--sdk-session-reference") + 1))
    assert_includes(argv, "--sdk-resume-last")
    assert_equal("1", argv.fetch(argv.index("--sdk-settings-version") + 1))
    env = transport.request("autohand.env")

    assert_equal("extension:corp-llm", env.fetch("AUTOHAND_PROVIDER"))
  ensure
    transport&.stop
  end

  def test_provider_auth_and_reasoning_options_populate_run_settings
    xai_transport = AutohandSDK::Transport.new(
      cli_path: @cli_path,
      provider: "xai",
      model: "grok-4",
      xai_auth_mode: "oauth",
      reasoning_effort: "xhigh"
    )
    bedrock_transport = AutohandSDK::Transport.new(
      cli_path: @cli_path,
      provider: "bedrock",
      bedrock_api_mode: "converse",
      bedrock_auth_mode: "aws-credentials"
    )
    ext_transport = AutohandSDK::Transport.new(
      cli_path: @cli_path,
      provider: "extension:corp-llm",
      api_key: "ext-secret",
      base_url: "https://llm.corp.internal/v1"
    )

    assert_equal(
      { "xai" => { "reasoningEffort" => "xhigh", "authMode" => "oauth", "model" => "grok-4" } },
      xai_transport.send(:effective_run_settings)
    )
    assert_equal(
      { "bedrock" => { "apiMode" => "converse", "authMode" => "aws-credentials" } },
      bedrock_transport.send(:effective_run_settings)
    )
    assert_equal(
      {
        "extensionProviders" => {
          "extension:corp-llm" => { "apiKey" => "ext-secret", "baseUrl" => "https://llm.corp.internal/v1" }
        }
      },
      ext_transport.send(:effective_run_settings)
    )
    assert_includes(xai_transport.send(:build_args), "--sdk-settings-version")
  end

  def test_null_id_startup_error_surfaces_code_and_data
    Dir.mktmpdir("autohand-null-id-cli") do |dir|
      cli = File.join(dir, "autohand")
      File.write(cli, <<~RUBY)
        #!#{RbConfig.ruby}
        # frozen_string_literal: true
        require "json"
        $stdout.sync = true
        puts JSON.generate(
          jsonrpc: "2.0",
          id: nil,
          error: {
            code: -32011,
            message: "Authentication required for provider",
            data: { provider: "autohandai" }
          }
        )
        exit 1
      RUBY
      FileUtils.chmod(0o755, cli)

      sdk = AutohandSDK::Client.new(cli_path: cli, timeout: 2_000)
      error = assert_raises(AutohandSDK::StartupRPCError) { sdk.start }

      assert_kind_of(AutohandSDK::TransportError, error)
      assert_equal(-32_011, error.code)
      assert_equal({ "provider" => "autohandai" }, error.data)
      assert_match(/Authentication required for provider/, error.message)

      sdk_no_probe = AutohandSDK::Client.new(cli_path: cli, startup_check: false, timeout: 2_000)
      error_no_probe = assert_raises(AutohandSDK::StartupRPCError) { start_and_probe_state(sdk_no_probe) }

      assert_equal(-32_011, error_no_probe.code)

      fast_sh = File.join(dir, "fast-autohand.sh")
      File.write(fast_sh, <<~SH)
        #!/bin/sh
        printf '%s\\n' '{"jsonrpc":"2.0","id":null,"error":{"code":-32011,"message":"Fast shell auth failure","data":{"fast":true}}}'
        exit 1
      SH
      FileUtils.chmod(0o755, fast_sh)

      5.times { assert_fast_shell_startup_error(fast_sh) }
    ensure
      sdk&.close
      sdk_no_probe&.close
    end
  end

  def test_event_queue_ring_buffer_wraparound_and_instant_wake
    queue = AutohandSDK::EventQueue.new(limit: 4)
    10.times { |idx| queue.push(idx) }

    assert_equal(4, queue.size)
    assert_equal(6, queue.pop)
    queue.push(10)

    assert_equal([7, 8, 9, 10], queue.drain)

    woke_at = nil
    started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    waiter = Thread.new do
      res = queue.pop(timeout: 2.0, wake_on_signal: true)
      woke_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      res
    end
    Thread.pass until waiter.status == "sleep"
    queue.wake

    assert_nil(waiter.value)
    assert_operator(woke_at - started_at, :<, 0.2)
  end

  def test_swarm_and_large_frame_rpcs
    with_cli3_server do |cli_path|
      agent = AutohandSDK::Agent.create(cli_path: cli_path, timeout: 4_000)
      user = AutohandSDK::AuthenticatedUser.from_rpc(agent.get_state.fetch("authenticatedUser"))

      assert_equal("dev@autohand.ai", user.email)
      assert_equal(4_850, agent.typed_context_usage.total)

      caps = agent.set_browser_capabilities(
        protocol_version: 2, extension_version: "1.4.0", tools: %w[browser.screenshot]
      )

      assert_predicate(caps, :enabled?)
      assert_equal("worker-1", agent.get_swarm_status.members.first.name)
      assert_equal("Custom Swarm", agent.start_swarm(title: "Custom Swarm", goal: "Ship").title)
      assert_predicate(agent.swarm_action("add", name: "verifier", brief: "Verify"), :ok?)
      assert_equal(2, agent.post_swarm_message("All green", author: "worker-1", kind: "status").seq)

      diffs = agent.get_swarm_diff(name: "worker-1")

      assert_equal(90_001, diffs.first.diff.bytesize)
      assert_predicate(agent.merge_swarm_worker("worker-1", kill_after: true), :merged?)
      assert_predicate(agent.shutdown_swarm, :success?)
      assert_raises(ArgumentError) { agent.post_swarm_message("   ") }
      assert_raises(ArgumentError) { agent.merge_swarm_worker("   ") }
    ensure
      agent&.close
    end
  end

  def test_dream_rpcs
    with_cli3_server do |cli_path|
      agent = AutohandSDK::Agent.create(cli_path: cli_path, timeout: 4_000)

      assert_equal("armed", agent.get_dream_status.state)
      assert_equal(2, agent.dream_now.summary.saved_count)
      assert_predicate(agent.review_dreams(include_stale: true).entries.first, :stale?)
      assert_equal("d1", agent.keep_dream("d1").id)
      assert_equal("d2", agent.dismiss_dream("d2").id)
      assert_equal(["d-old"], agent.prune_dreams.expired_ids)
      refute_predicate(agent.configure_dream(enabled: false, idle_timeout_minutes: 15), :enabled?)
      assert_raises(ArgumentError) { agent.keep_dream("   ") }
    ensure
      agent&.close
    end
  end

  def test_cli3_top_level_and_hook_notifications
    notifications = build_cli3_notifications
    with_cli3_server(notifications: notifications) do |cli_path|
      sdk = AutohandSDK::Client.new(cli_path: cli_path, timeout: 4_000)
      sdk.start
      sdk.set_context_compaction(true)
      events = sdk.events.take(notifications.length)
      expected_classes = [
        AutohandSDK::UpdateAvailableEvent, AutohandSDK::SwarmUpdateEvent,
        AutohandSDK::DreamUpdateEvent, AutohandSDK::ScheduleTriggeredEvent,
        AutohandSDK::SkillAttachmentEvent, AutohandSDK::PeerUpdateEvent,
        AutohandSDK::ResourceUpdateEvent, AutohandSDK::PingEvent,
        AutohandSDK::HookProgramStatusEvent, AutohandSDK::HookSubagentStartEvent,
        AutohandSDK::HookSubagentProgressEvent, AutohandSDK::HookSubagentMessageEvent,
        AutohandSDK::HookSubagentCancelRequestedEvent, AutohandSDK::HookComputerUseStartEvent,
        AutohandSDK::HookComputerUseProgressEvent, AutohandSDK::HookComputerUseErrorEvent,
        AutohandSDK::HookComputerUseStopEvent, AutohandSDK::HookReviewStartEvent,
        AutohandSDK::HookReviewEndEvent, AutohandSDK::HookReviewPausedEvent,
        AutohandSDK::HookReviewFailedEvent, AutohandSDK::HookReviewCompletedEvent,
        AutohandSDK::HookRateLimitEvent, AutohandSDK::HookStopEvent,
        AutohandSDK::HookSubagentStopEvent, AutohandSDK::UnknownNotificationEvent
      ]

      expected_classes.each_with_index { |klass, idx| assert_instance_of(klass, events[idx]) }

      assert_equal("0.9.15", events[0].latest_version)
      assert_equal("ping", events[7]["type"])
      assert_equal("needs_review", events[23].outcome)
      assert_equal("iteration_limit", events[24].reason)
      assert_equal("autohand.hook.rateLimit", events[25].method)
      assert_equal("script-1", events[26].fetch("parent_tool_id"))
      assert(events[27].fetch("interrupted"))
      assert_equal("rate_limit", events[28].fetch("error_type"))
    ensure
      sdk&.close
    end
  end

  def test_active_agent_registry_reader
    Dir.mktmpdir("autohand-active-agents") do |home_dir|
      reg_dir = File.join(home_dir, "active-agents")
      FileUtils.mkdir_p(reg_dir)
      now_ms = 1_766_188_800_000.0

      File.write(
        File.join(reg_dir, "sess-1.inst-1.json"),
        JSON.generate(
          sessionId: "sess-1",
          instanceId: "inst-1",
          mode: "teammate",
          updatedAt: now_ms - 4_000,
          tokensUsageStatus: "actual",
          sessionTokensUsed: 8_192,
          communication: { transport: "unix", socketPath: "/tmp/peer.sock" },
          activity: {
            status: "editing",
            claims: ["lib/autohand_sdk/transport.rb"],
            headRef: { branch: "main", sha: "abc1234" }
          }
        )
      )
      File.write(
        File.join(reg_dir, "sess-stale.json"),
        JSON.generate(sessionId: "sess-stale", mode: "acp", updatedAt: now_ms - 20_000)
      )

      fresh = AutohandSDK::ActiveAgentRegistry.read(home_dir: home_dir, now_ms: now_ms)

      assert_equal(1, fresh.length)
      assert_equal("teammate", fresh.first.mode)
      assert_equal(8_192, fresh.first.session_tokens_used)
      assert_equal(["lib/autohand_sdk/transport.rb"], fresh.first.activity.claims)
      assert_equal("abc1234", fresh.first.activity.head_ref.sha)

      all_records = AutohandSDK::ActiveAgentRegistry.read(
        home_dir: home_dir, include_stale: true, now_ms: now_ms
      )

      assert_equal(2, all_records.length)
    end
  end

  private

  def start_and_probe_state(sdk)
    sdk.start
    sdk.get_state
  end

  def assert_fast_shell_startup_error(fast_sh)
    fast_sdk = AutohandSDK::Client.new(cli_path: fast_sh, timeout: 2_000)
    fast_err = assert_raises(AutohandSDK::StartupRPCError) { fast_sdk.start }

    assert_equal(-32_011, fast_err.code)
    assert_equal({ "fast" => true }, fast_err.data)

    fast_no_probe = AutohandSDK::Client.new(cli_path: fast_sh, startup_check: false, timeout: 2_000)
    fast_np_err = assert_raises(AutohandSDK::StartupRPCError) { start_and_probe_state(fast_no_probe) }

    assert_equal(-32_011, fast_np_err.code)
    assert_equal({ "fast" => true }, fast_np_err.data)
  ensure
    fast_sdk&.close
    fast_no_probe&.close
  end

  def sample_swarm_snapshot
    {
      active: true,
      id: "swarm-1",
      title: "CLI-3 Swarm",
      coordinatorProvider: "anthropic",
      coordinatorModel: "claude-sonnet-4-6",
      members: [{
        name: "worker-1",
        addedBy: "coordinator",
        provider: "anthropic",
        model: "claude-sonnet-4-6",
        state: "working",
        workspaceMode: "share",
        workspacePath: "/tmp/ws-1",
        runId: "run-1",
        turnsCompleted: 2,
        tokensUsed: 4_500,
        costUsd: 0.12,
        pendingMentions: 0,
        liveEvents: [{ id: "ev-1", timestamp: "t1", kind: "edit", text: "Updated transport.rb" }],
        createdAt: "t0",
        updatedAt: "t1"
      }],
      board: [{
        id: "post-1", seq: 1, author: "coordinator", mentions: ["worker-1"],
        body: "@worker-1 ship", timestamp: "t0", kind: "brief"
      }],
      plan: {
        goal: { title: "Parity", line: "Ship CLI-3 parity" },
        tasks: { "t1" => "Swarm RPCs" },
        threads: [{ id: "th1", title: "Ruby", goal: "SDK", tasks: ["t1"] }]
      },
      totalTokensUsed: 4_500,
      totalCostUsd: 0.12,
      budget: { maxTokens: 100_000, maxCostUsd: 5.0 },
      updatedAt: 1_766_188_800_000
    }
  end

  def sample_dream_snapshot
    {
      state: "armed",
      enabled: true,
      idleTimeoutMs: 300_000,
      isDreaming: false,
      lastActivityAt: 1_766_188_800_000,
      lastDream: {
        startedAt: "t0", finishedAt: "t1", interrupted: false,
        savedCount: 2, savedIds: %w[d1 d2], focus: "last-change"
      },
      totalSavedInSession: 2,
      dreamsToday: 1,
      maxDreamsPerDay: 10,
      unreviewedCount: 2,
      activeLenses: %w[change health],
      liveInsights: [{
        content: "Ring-buffered EventQueue",
        confidence: "high",
        anchors: [{ file: "lib/autohand_sdk/event_queue.rb", line: 10 }]
      }]
    }
  end

  def build_cli3_notifications
    sub = { subagentId: "s1", subagentName: "worker", subagentType: "coder", timestamp: "t1" }
    [
      { method: "autohand.updateAvailable", params: {
        currentVersion: "0.9.12", latestVersion: "0.9.15", channel: "stable", updateCommand: "autohand update"
      } },
      { method: "autohand.swarmUpdate", params: { snapshot: sample_swarm_snapshot, timestamp: "t1" } },
      { method: "autohand.dreamUpdate", params: { snapshot: sample_dream_snapshot, timestamp: "t1" } },
      { method: "autohand.schedule.triggered", params: { prompt: "Check", scheduleId: "sched-1", timestamp: "t1" } },
      { method: "autohand.skillAttachment", params: { receipt: { skill: "ruby" }, timestamp: "t1" } },
      { method: "autohand.peerUpdate", params: { event: { peer: "p1" }, timestamp: "t1" } },
      { method: "autohand.resourceUpdate", params: { event: { uri: "file:///a.rb" }, timestamp: "t1" } },
      { method: "autohand.ping", params: { timestamp: "t1" } },
      { method: "autohand.hook.programStatus", params: { state: "working", kind: "permission", timestamp: "t1" } },
      { method: "autohand.hook.subagentStart", params: sub },
      { method: "autohand.hook.subagentProgress", params: sub.merge(activity: "testing") },
      { method: "autohand.hook.subagentMessage", params: sub.merge(message: "done") },
      { method: "autohand.hook.subagentCancelRequested", params: sub },
      { method: "autohand.hook.computerUseStart", params: { runId: "cu1", status: "running", timestamp: "t1" } },
      { method: "autohand.hook.computerUseProgress", params: { runId: "cu1", tool: "cua", timestamp: "t1" } },
      { method: "autohand.hook.computerUseError", params: { runId: "cu1", error: "locked", timestamp: "t1" } },
      { method: "autohand.hook.computerUseStop", params: { runId: "cu1", success: true, timestamp: "t1" } },
      { method: "autohand.hook.reviewStart", params: { event: "review:start", timestamp: "t1" } },
      { method: "autohand.hook.reviewEnd", params: { event: "review:end", timestamp: "t1" } },
      { method: "autohand.hook.reviewPaused", params: { event: "review:paused", timestamp: "t1" } },
      { method: "autohand.hook.reviewFailed", params: { event: "review:failed", timestamp: "t1" } },
      { method: "autohand.hook.reviewCompleted", params: { event: "review:completed", timestamp: "t1" } },
      { method: "autohand.hook.rateLimit", params: { error: "429", httpStatus: 429, timestamp: "t1" } },
      { method: "autohand.hook.stop", params: {
        tokensUsed: 100, toolCallsCount: 1, duration: 50, outcome: "needs_review", timestamp: "t1"
      } },
      { method: "autohand.hook.subagentStop", params: sub.merge(
        success: false, duration: 90, status: "stopped", reason: "iteration_limit"
      ) },
      { method: "autohand.hook.rateLimit", params: { error: "429", retryAfterMs: -1, timestamp: "t1" } },
      { method: "autohand.toolStart", params: { toolName: "read", parentToolId: "script-1" } },
      { method: "autohand.toolEnd", params: { toolName: "read", parentToolId: "script-1", interrupted: true } },
      { method: "autohand.error", params: { message: "Quota", errorType: "rate_limit" } }
    ]
  end

  def with_cli3_server(notifications: [])
    Dir.mktmpdir("autohand-cli3-server") do |dir|
      payload_path = File.join(dir, "payload.json")
      File.write(
        payload_path,
        JSON.generate(
          swarm: sample_swarm_snapshot,
          dream: sample_dream_snapshot,
          notifications: notifications
        )
      )
      cli_path = File.join(dir, "autohand")
      File.write(cli_path, cli3_server_script(payload_path))
      FileUtils.chmod(0o755, cli_path)
      yield cli_path
    end
  end

  def cli3_server_script(payload_path)
    <<~RUBY
      #!#{RbConfig.ruby}
      # frozen_string_literal: true
      require "json"
      $stdout.sync = true
      DATA = JSON.parse(File.read(#{payload_path.inspect}))
      STDIN.each_line do |line|
        req = JSON.parse(line)
        id = req.fetch("id")
        method = req.fetch("method")
        params = req["params"] || {}
        case method
        when "autohand.getState"
          puts JSON.generate(
            jsonrpc: "2.0",
            id: id,
            result: {
              status: "idle",
              sessionId: "sess-cli3",
              model: "claude-sonnet-4-6",
              workspace: ".",
              contextPercent: 12.5,
              messageCount: 3,
              authenticatedUser: {
                id: "user-1",
                email: "dev@autohand.ai",
                name: "Dev",
                avatarUrl: "https://autohand.ai/avatar.png"
              }
            }
          )
        when "autohand.setContextCompact"
          DATA.fetch("notifications").each do |note|
            puts JSON.generate({ "jsonrpc" => "2.0" }.merge(note))
          end
          puts JSON.generate(jsonrpc: "2.0", id: id, result: { enabled: params.fetch("enabled") })
        when "autohand.getContextUsage"
          puts JSON.generate(
            jsonrpc: "2.0", id: id,
            result: {
              systemPrompt: 1200, tools: 800, messages: 2400, mcpTools: 300,
              memoryFiles: 150, total: 4850, contextWindow: 200_000,
              usagePercent: 2.425, isWarning: false, isCritical: false
            }
          )
        when "autohand.browserCapabilities.set"
          puts JSON.generate(
            jsonrpc: "2.0", id: id,
            result: { enabled: true, protocolVersion: 2, tools: params.fetch("tools", []) }
          )
        when "autohand.swarm.status", "autohand.swarm.start"
          snap = DATA.fetch("swarm").dup
          snap["title"] = params["title"] if params["title"]
          puts JSON.generate(jsonrpc: "2.0", id: id, result: snap)
        when "autohand.swarm.action"
          puts JSON.generate(
            jsonrpc: "2.0", id: id,
            result: { ok: true, action: params.fetch("action"), summary: "ok", data: { received: params } }
          )
        when "autohand.swarm.post"
          puts JSON.generate(
            jsonrpc: "2.0", id: id,
            result: {
              id: "post-2", seq: 2, author: params.fetch("author", "host"),
              mentions: ["worker-1"], body: params.fetch("body"),
              timestamp: "t2", kind: params.fetch("kind", "post")
            }
          )
        when "autohand.swarm.diff"
          puts JSON.generate(
            jsonrpc: "2.0", id: id,
            result: [{
              worker: params.fetch("name", "worker-1"),
              workspaceMode: "share",
              workspacePath: "/tmp/ws-1",
              stat: "1 file changed",
              diff: "+" + ("x" * 90_000),
              hasChanges: true
            }]
          )
        when "autohand.swarm.merge"
          puts JSON.generate(
            jsonrpc: "2.0", id: id,
            result: {
              ok: true, worker: params.fetch("name"), merged: true,
              backend: "worktree", changeId: "chg-1", summary: params.fetch("summary", "ok")
            }
          )
        when "autohand.swarm.shutdown"
          puts JSON.generate(jsonrpc: "2.0", id: id, result: { success: true })
        when "autohand.dream.status", "autohand.dream.config"
          snap = DATA.fetch("dream").dup
          snap["enabled"] = params["enabled"] if params.key?("enabled")
          puts JSON.generate(jsonrpc: "2.0", id: id, result: snap)
        when "autohand.dream.now"
          puts JSON.generate(
            jsonrpc: "2.0", id: id,
            result: { summary: DATA.dig("dream", "lastDream"), snapshot: DATA.fetch("dream") }
          )
        when "autohand.dream.review"
          puts JSON.generate(
            jsonrpc: "2.0", id: id,
            result: {
              entries: [{
                id: "d1", content: "Ring buffer", tags: ["perf"],
                anchors: [{ file: "event_queue.rb", line: 10 }],
                confidence: "high", stale: params.fetch("includeStale", false),
                createdAt: "t0", updatedAt: "t1"
              }],
              snapshot: DATA.fetch("dream")
            }
          )
        when "autohand.dream.keep", "autohand.dream.dismiss"
          puts JSON.generate(
            jsonrpc: "2.0", id: id,
            result: { success: true, id: params.fetch("id"), snapshot: DATA.fetch("dream") }
          )
        when "autohand.dream.prune"
          puts JSON.generate(
            jsonrpc: "2.0", id: id,
            result: { expiredCount: 1, expiredIds: ["d-old"], snapshot: DATA.fetch("dream") }
          )
        end
      end
    RUBY
  end
end
