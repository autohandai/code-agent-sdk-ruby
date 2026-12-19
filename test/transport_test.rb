# frozen_string_literal: true

require_relative "test_helper"

class TransportTest < SDKTestCase
  def test_explicit_provider_reaches_the_cli_process
    transport = AutohandSDK::Transport.new(
      cli_path: @cli_path, cwd: Dir.pwd, timeout: 2_000,
      provider: "autohandai", api_key: "fixture-key",
      env_vars: { "AUTOHAND_PROVIDER" => "openrouter" }
    )
    transport.start

    assert_equal("autohandai", transport.request("autohand.env").fetch("AUTOHAND_PROVIDER"))
  ensure
    transport&.stop
  end

  def test_request_returns_rpc_result
    transport = AutohandSDK::Transport.new(cli_path: @cli_path, cwd: Dir.pwd, timeout: 2_000)
    transport.start

    state = transport.request("autohand.getState")

    assert_equal("idle", state.fetch("status"))
    assert_equal("test-model", state.fetch("model"))
  ensure
    transport&.stop
  end

  def test_notification_subscription_receives_events
    transport = AutohandSDK::Transport.new(cli_path: @cli_path, cwd: Dir.pwd, timeout: 2_000)
    notifications = Queue.new
    transport.on_notification("autohand.messageEnd") { |params| notifications << params }
    transport.start

    transport.request("autohand.prompt", "message" => "hello")

    notification = notifications.pop

    assert_equal("Hello Ruby", notification.fetch("content"))
    assert_equal("autohand.messageEnd", notification.fetch("_method"))
  ensure
    transport&.stop
  end

  def test_subprocess_environment_scrubs_bundler_and_ruby_runtime_variables
    with_env(
      "BUNDLE_GEMFILE" => "/tmp/should-not-leak",
      "RUBYOPT" => "-rbundler/setup",
      "RUBYLIB" => "/tmp/should-not-leak",
      "GEM_HOME" => "/tmp/should-not-leak",
      "GEM_PATH" => "/tmp/should-not-leak"
    ) do
      transport = AutohandSDK::Transport.new(cli_path: @cli_path, cwd: Dir.pwd, timeout: 2_000)
      transport.start

      env = transport.request("autohand.env")

      assert_nil(env.fetch("BUNDLE_GEMFILE"))
      assert_nil(env.fetch("RUBYOPT"))
      assert_nil(env.fetch("RUBYLIB"))
      assert_nil(env.fetch("GEM_HOME"))
      assert_nil(env.fetch("GEM_PATH"))
    ensure
      transport&.stop
    end
  end

  def test_current_runtime_options_map_to_cli_flags
    transport = AutohandSDK::Transport.new(
      cli_path: @cli_path,
      cwd: Dir.pwd,
      timeout: 2_000,
      bare: true,
      idle_logout: false,
      fork: "session-1",
      display_language: "en-NZ",
      system_prompt_file: "SYSTEM.md",
      append_system_prompt_file: "EXTRA.md",
      mcp_config: "mcp.json",
      agents: "agents.json",
      plugin_dir: ".autohand/plugins",
      auto_commit: true,
      agents_md_enable: true,
      agents_md_create: true,
      agents_md_path: "AGENTS.md",
      agents_md_auto_update: true
    )
    transport.start

    argv = transport.request("autohand.argv")

    assert_includes(argv, "--bare")
    assert_includes(argv, "--no-idle-logout")
    assert_equal("session-1", argv.fetch(argv.index("--fork") + 1))
    assert_equal("en-NZ", argv.fetch(argv.index("--display-language") + 1))
    assert_equal("mcp.json", argv.fetch(argv.index("--mcp-config") + 1))
    assert_equal(".autohand/plugins", argv.fetch(argv.index("--plugin-dir") + 1))
    assert_includes(argv, "--auto-commit")
    assert_includes(argv, "--agents-md")
    assert_includes(argv, "--agents-md-create")
    assert_includes(argv, "--agents-md-auto-update")
    assert_equal("AGENTS.md", argv.fetch(argv.index("--agents-md-path") + 1))
  ensure
    transport&.stop
  end
end
