# Configuration

## Process provider selection

Set `provider:` to the canonical provider name (for example, `autohandai`).
The SDK forwards it as `AUTOHAND_PROVIDER` after other environment overrides.
With [CLI provider startup support](https://github.com/autohandai/code-cli/commit/240f071013316ebed4fcffb5af68f98cf2f8b2ff), this selects the provider ahead of global and workspace settings.
When no provider is configured or inferred by the SDK, normal CLI environment
and saved configuration selection apply. Older CLIs may ignore the override;
use a CLI containing the linked change.

Autohand AI inference credentials use `AUTOHAND_AI_API_KEY`,
`AUTOHAND_AI_BASE_URL`, and `AUTOHAND_AI_PLAN`. Account authentication is
separate, and configured feature gates still apply. The CLI retains saved
provider settings and credentials when other settings are saved during the run.

Configuration accepts Ruby-style snake case and common JSON-style camel case keys.

```ruby
AutohandSDK::Client.new(
  cwd: ".",
  cli_path: "/path/to/autohand",
  debug: true,
  timeout: 300_000,
  model: "openrouter/auto",
  permission_mode: "interactive",
  append_sys_prompt: "Prefer small commits."
)
```

## CLI and execution

| Option | Description |
| --- | --- |
| `cwd` | Working directory for the CLI subprocess. |
| `cli_path` | Explicit CLI executable path. |
| `debug` | Enables SDK debug logging. |
| `timeout` | RPC request timeout in milliseconds. |
| `extra_args` | Additional CLI args appended at startup. |
| `env_vars` | Environment variables forwarded to the subprocess. |
| `auto_commit` | Pass `--auto-commit` for automatic commits. |
| `daemon` / `no_daemon` | Pass `--no-daemon` when `daemon: false` or `no_daemon: true`. |
| `offline` | Pass `--offline` to disable startup network calls. |
| `ephemeral` | Pass `--ephemeral` to omit run from session history and auto-memory. |
| `worktree` | Pass `--worktree`, `--worktree <name>`, or `--no-worktree`. |
| `client_context` | Pass `--client-context <ctx>` (`chrome` normalizes to `browser`). |
| `restricted` / `plan` | Pass `--restricted` or `--plan` at startup. |
| `allowed_tools` / `disallowed_tools` | Pass comma-separated tool patterns. |
| `max_requests` / `max_duration` | Stop run after request count or wall-time seconds. |
| `search_engine` / `profile` | Pass `--search-engine` or `--profile`. |
| `set` / `config_overrides` | Repeatable `--set <key=value>` run-only overrides. |
| `dream` / `browser` | Pass `--dream on` / `--no-dream` and `--browser` / `--no-browser`. |
| `sdk_session_reference` / `sdk_resume_last` | Hidden SDK session resolution flags. |
| `run_settings` / `sdk_settings_version` | Emit `--sdk-settings-version 1` and `AUTOHAND_RUN_SETTINGS`. |
| `agents_md_enable` | Pass `--agents-md` or `--no-agents-md`. |
| `agents_md_create` | Create AGENTS.md when missing. |
| `agents_md_path` | Use an explicit AGENTS.md path. |
| `agents_md_auto_update` | Allow CLI-managed AGENTS.md updates. |

CLI discovery order:

1. Explicit `cli_path`.
2. A platform binary bundled inside `cli/`.
3. `~/.autohand/bin/autohand`, installed by `bundle exec autohand-sdk install-cli`.
4. `autohand` on `PATH`.
5. The platform binary name on `PATH`, such as `autohand-macos-arm64`.

Use the bundled executable helpers to inspect or install the CLI:

```bash
bundle exec autohand-sdk cli-path
bundle exec autohand-sdk install-cli
bundle exec autohand-sdk doctor
```

Bundler and Ruby runtime variables such as `BUNDLE_GEMFILE`, `RUBYOPT`, `RUBYLIB`, `GEM_HOME`, and `GEM_PATH` are scrubbed before the CLI subprocess starts. This keeps Rails and Bundler apps from accidentally forcing Ruby-specific boot settings into the Autohand CLI process. Use `env_vars` for values you intentionally want to pass.

## Autohand AI provider

```ruby
AutohandSDK::Client.new(
  provider: "autohandai",
  api_key: ENV.fetch("AUTOHAND_AI_API_KEY"),
  autohand_ai_plan: "cloud"
)
```

The SDK maps `api_key`, optional `base_url`, and `autohand_ai_plan` to the
CLI's `AUTOHAND_AI_*` subprocess environment variables. Credentials are not
placed on the process command line.

## Agent behavior

| Option | Description |
| --- | --- |
| `model` | Model identifier passed to `--model`. |
| `temperature` | Sampling temperature, `0.0..2.0`. |
| `auto_mode` | Enables CLI auto-mode. |
| `unrestricted` | Starts CLI unrestricted mode. |
| `max_iterations` | Max auto-mode iterations. |
| `max_runtime` | Max runtime limit. |
| `max_cost` | Max cost limit. |
| `sys_prompt` | Replaces the default system prompt. |
| `append_sys_prompt` | Appends to the default system prompt. |

## Skills

```ruby
AutohandSDK::Client.new(
  skills: ["ruby", "./skills/security/SKILL.md"],
  auto_skill: true,
  install_missing_skills: true
)
```

Skill file paths are copied into `~/.autohand/skills/<name>/SKILL.md` by default. Set `copy_skill_files: false` to disable that behavior.

## Sessions and context

```ruby
AutohandSDK::Client.new(
  persist_session: true,
  session_id: "session_123",
  resume: true,
  context_compact: true,
  max_tokens: 200_000
)
```

Nested sections are also accepted:

```ruby
AutohandSDK::Client.new(
  session: { persist_session: true, resume: true },
  context: { context_compact: true, summarization_threshold: 0.8 }
)
```
