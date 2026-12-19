# frozen_string_literal: true

require "json"
require "time"

require_relative "rpc_types"

# CLI-3 Swarm, Dream, BrowserCapabilities, SessionAwareness, and notification contracts.
# rubocop:disable-next Metrics/ModuleLength
module AutohandSDK
  module EventKeyAccess
    def [](key)
      sym = key.to_sym
      return type if sym == :type
      return method if sym == :method

      members.include?(sym) ? public_send(sym) : nil
    end

    def key?(key)
      sym = key.to_sym
      sym == :type || sym == :method || members.include?(sym)
    end
  end

  module CLI3Validation
    module_function

    def non_blank_string(value, context)
      str = RPCValidation.string(value, context)
      raise ArgumentError, "#{context} must not be blank" if str.strip.empty?

      str
    end

    def optional_finite_number(value, context)
      value.nil? ? nil : RPCValidation.finite_number(value, context)
    end

    def optional_non_negative_finite_number(value, context)
      value.nil? ? nil : RPCValidation.non_negative_finite_number(value, context)
    end

    def optional_enum(value, allowed, context)
      value.nil? ? nil : RPCValidation.enum(value, allowed, context)
    end

    def string_array(value, context)
      RPCValidation.array(value, context).map { |item| RPCValidation.string(item, "#{context}[]") }.freeze
    end

    def optional_string_array(value, context)
      value.nil? ? nil : string_array(value, context)
    end
  end

  TURN_OUTCOMES = %w[completed failed interrupted needs_review].freeze
  SUBAGENT_STOP_REASONS = %w[iteration_limit].freeze

  SWARM_MEMBER_STATES = %w[waiting working stopped killed].freeze
  SWARM_WORKSPACE_MODES = %w[inherit share branch zit].freeze
  SWARM_WORKER_EVENT_KINDS = %w[tool edit thinking status].freeze
  SWARM_POST_KINDS = %w[brief post system status].freeze
  SWARM_ACTION_NAMES = %w[status models add model kill title plan shutdown].freeze
  SWARM_MERGE_BACKENDS = %w[worktree zit].freeze

  SwarmWorkerEvent = Data.define(:id, :timestamp, :kind, :text) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "swarm worker event")
      new(
        id: RPCValidation.string(obj.fetch("id"), "id"),
        timestamp: RPCValidation.string(obj.fetch("timestamp"), "timestamp"),
        kind: RPCValidation.enum(obj.fetch("kind"), SWARM_WORKER_EVENT_KINDS, "kind"),
        text: RPCValidation.string(obj.fetch("text"), "text")
      )
    end
  end

  SwarmMemberSnapshot = Data.define(
    :name, :added_by, :provider, :model, :state, :workspace_mode, :workspace_path,
    :run_id, :turns_completed, :tokens_used, :cost_usd, :pending_mentions,
    :live_events, :budget_exceeded, :zit_workspace_id, :last_activity, :last_error,
    :created_at, :updated_at
  ) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "swarm member snapshot")
      events = RPCValidation.array(obj.fetch("liveEvents", []), "liveEvents")
      new(
        name: RPCValidation.string(obj.fetch("name"), "name"),
        added_by: RPCValidation.string(obj.fetch("addedBy"), "addedBy"),
        provider: RPCValidation.string(obj.fetch("provider"), "provider"),
        model: RPCValidation.string(obj.fetch("model"), "model"),
        state: RPCValidation.enum(obj.fetch("state"), SWARM_MEMBER_STATES, "state"),
        workspace_mode: RPCValidation.enum(obj.fetch("workspaceMode"), SWARM_WORKSPACE_MODES, "workspaceMode"),
        workspace_path: RPCValidation.string(obj.fetch("workspacePath"), "workspacePath"),
        run_id: RPCValidation.string(obj.fetch("runId"), "runId"),
        turns_completed: RPCValidation.integer(obj.fetch("turnsCompleted"), "turnsCompleted"),
        tokens_used: RPCValidation.integer(obj.fetch("tokensUsed"), "tokensUsed"),
        cost_usd: RPCValidation.finite_number(obj.fetch("costUsd"), "costUsd"),
        pending_mentions: RPCValidation.integer(obj.fetch("pendingMentions"), "pendingMentions"),
        live_events: events.map { |entry| SwarmWorkerEvent.from_rpc(entry) }.freeze,
        budget_exceeded: RPCValidation.optional_boolean(obj["budgetExceeded"], "budgetExceeded"),
        zit_workspace_id: RPCValidation.optional_string(obj["zitWorkspaceId"], "zitWorkspaceId"),
        last_activity: RPCValidation.optional_string(obj["lastActivity"], "lastActivity"),
        last_error: RPCValidation.optional_string(obj["lastError"], "lastError"),
        created_at: RPCValidation.string(obj.fetch("createdAt"), "createdAt"),
        updated_at: RPCValidation.string(obj.fetch("updatedAt"), "updatedAt")
      )
    end
  end

  SwarmBoardPost = Data.define(:id, :seq, :author, :mentions, :body, :timestamp, :kind) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "swarm board post")
      new(
        id: RPCValidation.string(obj.fetch("id"), "id"),
        seq: RPCValidation.integer(obj.fetch("seq"), "seq"),
        author: RPCValidation.string(obj.fetch("author"), "author"),
        mentions: CLI3Validation.string_array(obj.fetch("mentions"), "mentions"),
        body: RPCValidation.string(obj.fetch("body"), "body"),
        timestamp: RPCValidation.string(obj.fetch("timestamp"), "timestamp"),
        kind: RPCValidation.enum(obj.fetch("kind"), SWARM_POST_KINDS, "kind")
      )
    end
  end

  SwarmPlanGoal = Data.define(:title, :line) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "swarm plan goal")
      new(
        title: RPCValidation.string(obj.fetch("title"), "title"),
        line: RPCValidation.string(obj.fetch("line"), "line")
      )
    end

    def to_rpc
      { "title" => title.to_s, "line" => line.to_s }
    end
  end

  SwarmPlanThread = Data.define(:id, :title, :goal, :tasks) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "swarm plan thread")
      new(
        id: RPCValidation.string(obj.fetch("id"), "id"),
        title: RPCValidation.string(obj.fetch("title"), "title"),
        goal: RPCValidation.string(obj.fetch("goal"), "goal"),
        tasks: CLI3Validation.string_array(obj.fetch("tasks"), "tasks")
      )
    end

    def to_rpc
      { "id" => id.to_s, "title" => title.to_s, "goal" => goal.to_s, "tasks" => Array(tasks).map(&:to_s) }
    end
  end

  SwarmPlan = Data.define(:goal, :tasks, :threads) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "swarm plan")
      raw_tasks = RPCValidation.object(obj.fetch("tasks"), "tasks")
      normalized_tasks = raw_tasks.to_h do |k, v|
        [RPCValidation.string(k.to_s, "tasks key"), RPCValidation.string(v, "tasks value")]
      end.freeze
      threads = RPCValidation.array(obj.fetch("threads"), "threads").map do |entry|
        SwarmPlanThread.from_rpc(entry)
      end.freeze
      new(goal: SwarmPlanGoal.from_rpc(obj.fetch("goal")), tasks: normalized_tasks, threads: threads)
    end

    def to_rpc
      {
        "goal" => goal.respond_to?(:to_rpc) ? goal.to_rpc : goal,
        "tasks" => tasks.to_h.transform_keys(&:to_s).transform_values(&:to_s),
        "threads" => Array(threads).map { |item| item.respond_to?(:to_rpc) ? item.to_rpc : item }
      }
    end
  end

  SwarmBudgetConfig = Data.define(
    :max_tokens, :max_cost_usd, :per_worker_max_tokens, :per_worker_max_cost_usd
  ) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "swarm budget config")
      new(
        max_tokens: RPCValidation.optional_integer(obj["maxTokens"], "maxTokens"),
        max_cost_usd: CLI3Validation.optional_finite_number(obj["maxCostUsd"], "maxCostUsd"),
        per_worker_max_tokens: RPCValidation.optional_integer(obj["perWorkerMaxTokens"], "perWorkerMaxTokens"),
        per_worker_max_cost_usd: CLI3Validation.optional_finite_number(
          obj["perWorkerMaxCostUsd"], "perWorkerMaxCostUsd"
        )
      )
    end
  end

  # rubocop:disable-next Lint/DataDefineOverride
  SwarmSnapshot = Data.define(
    :active, :id, :title, :coordinator_provider, :coordinator_model,
    :members, :board, :plan, :total_tokens_used, :total_cost_usd,
    :budget, :budget_exceeded, :default_zit, :updated_at
  ) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "swarm snapshot")
      plan_raw = obj["plan"]
      budget_raw = obj["budget"]
      new(
        active: RPCValidation.boolean(obj.fetch("active"), "active"),
        id: RPCValidation.string(obj.fetch("id"), "id"),
        title: RPCValidation.string(obj.fetch("title"), "title"),
        coordinator_provider: RPCValidation.string(obj.fetch("coordinatorProvider"), "coordinatorProvider"),
        coordinator_model: RPCValidation.string(obj.fetch("coordinatorModel"), "coordinatorModel"),
        members: RPCValidation.array(obj.fetch("members"), "members").map do |entry|
          SwarmMemberSnapshot.from_rpc(entry)
        end.freeze,
        board: RPCValidation.array(obj.fetch("board"), "board").map do |entry|
          SwarmBoardPost.from_rpc(entry)
        end.freeze,
        plan: plan_raw.nil? ? nil : SwarmPlan.from_rpc(plan_raw),
        total_tokens_used: RPCValidation.integer(obj.fetch("totalTokensUsed"), "totalTokensUsed"),
        total_cost_usd: RPCValidation.finite_number(obj.fetch("totalCostUsd"), "totalCostUsd"),
        budget: budget_raw.nil? ? nil : SwarmBudgetConfig.from_rpc(budget_raw),
        budget_exceeded: RPCValidation.optional_boolean(obj["budgetExceeded"], "budgetExceeded"),
        default_zit: RPCValidation.optional_boolean(obj["defaultZit"], "defaultZit"),
        updated_at: RPCValidation.finite_number(obj.fetch("updatedAt"), "updatedAt")
      )
    end

    alias_method :active?, :active
  end

  SwarmStartParams = Data.define(:title, :goal) do
    def initialize(title: nil, goal: nil) = super

    def to_rpc
      {
        "title" => RPCValidation.optional_string(title, "title"),
        "goal" => RPCValidation.optional_string(goal, "goal")
      }.compact
    end
  end

  SwarmActionParams = Data.define(
    :action, :name, :brief, :model, :n, :tasks, :fork, :workspace, :all, :title, :plan, :caller
  ) do
    # rubocop:disable-next Metrics/ParameterLists, Naming/MethodParameterName
    def initialize(
      action:, name: nil, brief: nil, model: nil, n: nil, tasks: nil,
      fork: nil, workspace: nil, all: nil, title: nil, plan: nil, caller: nil
    )
      super
    end

    def to_rpc
      serialized_plan = if plan.nil?
                          nil
                        elsif plan.respond_to?(:to_rpc)
                          plan.to_rpc
                        else
                          RPCValidation.object(plan, "plan")
                        end
      {
        "action" => RPCValidation.enum(action.to_s, SWARM_ACTION_NAMES, "action"),
        "name" => RPCValidation.optional_string(name, "name"),
        "brief" => RPCValidation.optional_string(brief, "brief"),
        "model" => RPCValidation.optional_string(model, "model"),
        "n" => n.nil? ? nil : RPCValidation.integer(n, "n"),
        "tasks" => tasks.nil? ? nil : CLI3Validation.string_array(tasks, "tasks"),
        "fork" => RPCValidation.optional_string(fork, "fork"),
        "workspace" => workspace.nil? ? nil : RPCValidation.enum(workspace.to_s, SWARM_WORKSPACE_MODES, "workspace"),
        "all" => RPCValidation.optional_boolean(all, "all"),
        "title" => RPCValidation.optional_string(title, "title"),
        "plan" => serialized_plan,
        "caller" => RPCValidation.optional_string(caller, "caller")
      }.compact
    end
  end

  SwarmActionResult = Data.define(:ok, :action, :summary, :data) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "swarm action result")
      new(
        ok: RPCValidation.boolean(obj.fetch("ok"), "ok"),
        action: RPCValidation.enum(obj.fetch("action"), SWARM_ACTION_NAMES, "action"),
        summary: RPCValidation.string(obj.fetch("summary"), "summary"),
        data: RPCValidation.optional_object(obj["data"], "data")&.freeze
      )
    end

    alias_method :ok?, :ok
  end

  SwarmPostParams = Data.define(:body, :author, :kind) do
    def initialize(body:, author: nil, kind: nil) = super

    def to_rpc
      {
        "body" => CLI3Validation.non_blank_string(body, "body"),
        "author" => RPCValidation.optional_string(author, "author"),
        "kind" => kind.nil? ? nil : RPCValidation.enum(kind.to_s, SWARM_POST_KINDS, "kind")
      }.compact
    end
  end

  SwarmDiffParams = Data.define(:name) do
    def initialize(name: nil) = super

    def to_rpc
      { "name" => RPCValidation.optional_string(name, "name") }.compact
    end
  end

  SwarmDiffResult = Data.define(:worker, :workspace_mode, :workspace_path, :stat, :diff, :has_changes) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "swarm diff result")
      new(
        worker: RPCValidation.string(obj.fetch("worker"), "worker"),
        workspace_mode: RPCValidation.enum(obj.fetch("workspaceMode"), SWARM_WORKSPACE_MODES, "workspaceMode"),
        workspace_path: RPCValidation.string(obj.fetch("workspacePath"), "workspacePath"),
        stat: RPCValidation.string(obj.fetch("stat"), "stat"),
        diff: RPCValidation.string(obj.fetch("diff"), "diff"),
        has_changes: RPCValidation.boolean(obj.fetch("hasChanges"), "hasChanges")
      )
    end

    alias_method :has_changes?, :has_changes
  end

  SwarmMergeParams = Data.define(:name, :test_command, :kill_after, :summary) do
    def initialize(name:, test_command: nil, kill_after: nil, summary: nil) = super

    def to_rpc
      {
        "name" => CLI3Validation.non_blank_string(name, "name"),
        "testCommand" => RPCValidation.optional_string(test_command, "test_command"),
        "killAfter" => RPCValidation.optional_boolean(kill_after, "kill_after"),
        "summary" => RPCValidation.optional_string(summary, "summary")
      }.compact
    end
  end

  SwarmMergeResult = Data.define(:ok, :worker, :merged, :backend, :change_id, :conflicts, :test_output, :summary) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "swarm merge result")
      new(
        ok: RPCValidation.boolean(obj.fetch("ok"), "ok"),
        worker: RPCValidation.string(obj.fetch("worker"), "worker"),
        merged: RPCValidation.boolean(obj.fetch("merged"), "merged"),
        backend: RPCValidation.enum(obj.fetch("backend"), SWARM_MERGE_BACKENDS, "backend"),
        change_id: RPCValidation.optional_string(obj["changeId"], "changeId"),
        conflicts: CLI3Validation.optional_string_array(obj["conflicts"], "conflicts"),
        test_output: RPCValidation.optional_string(obj["testOutput"], "testOutput"),
        summary: RPCValidation.string(obj.fetch("summary"), "summary")
      )
    end

    alias_method :ok?, :ok
    alias_method :merged?, :merged
  end

  SwarmShutdownResult = Data.define(:success) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "swarm shutdown result")
      new(success: RPCValidation.boolean(obj.fetch("success"), "success"))
    end

    alias_method :success?, :success
  end

  DREAM_STATES = %w[disabled armed gathering reflecting saving cooldown].freeze
  DREAM_FOCUSES = %w[last-change repository].freeze
  DREAM_LENS_IDS = %w[change user-learning health instructions].freeze
  DREAM_CONFIDENCES = %w[high medium].freeze

  DreamEvidenceAnchor = Data.define(:file, :line, :commit_sha) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "dream evidence anchor")
      new(
        file: RPCValidation.string(obj.fetch("file"), "file"),
        line: RPCValidation.optional_integer(obj["line"], "line"),
        commit_sha: RPCValidation.optional_string(obj["commitSha"], "commitSha")
      )
    end
  end

  DreamCycleSummary = Data.define(
    :started_at, :finished_at, :interrupted, :saved_count, :saved_ids, :focus, :error
  ) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "dream cycle summary")
      new(
        started_at: RPCValidation.string(obj.fetch("startedAt"), "startedAt"),
        finished_at: RPCValidation.string(obj.fetch("finishedAt"), "finishedAt"),
        interrupted: RPCValidation.boolean(obj.fetch("interrupted"), "interrupted"),
        saved_count: RPCValidation.integer(obj.fetch("savedCount"), "savedCount"),
        saved_ids: CLI3Validation.string_array(obj.fetch("savedIds"), "savedIds"),
        focus: RPCValidation.enum(obj.fetch("focus"), DREAM_FOCUSES, "focus"),
        error: RPCValidation.optional_string(obj["error"], "error")
      )
    end

    alias_method :interrupted?, :interrupted
  end

  DreamLiveInsight = Data.define(:content, :confidence, :anchors) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "dream live insight")
      raw_anchors = obj["anchors"]
      new(
        content: RPCValidation.string(obj.fetch("content"), "content"),
        confidence: CLI3Validation.optional_enum(obj["confidence"], DREAM_CONFIDENCES, "confidence"),
        anchors: if raw_anchors.nil?
                   nil
                 else
                   RPCValidation.array(raw_anchors, "anchors").map { |item| DreamEvidenceAnchor.from_rpc(item) }.freeze
                 end
      )
    end
  end

  DreamSnapshot = Data.define(
    :state, :enabled, :idle_timeout_ms, :is_dreaming, :last_activity_at, :last_dream,
    :total_saved_in_session, :dreams_today, :max_dreams_per_day, :unreviewed_count,
    :active_lenses, :activity_log, :live_insights
  ) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "dream snapshot")
      last_raw = obj["lastDream"]
      insights_raw = obj["liveInsights"]
      lenses = RPCValidation.array(obj.fetch("activeLenses"), "activeLenses").map do |lens|
        RPCValidation.enum(lens, DREAM_LENS_IDS, "activeLenses[]")
      end.freeze
      new(
        state: RPCValidation.enum(obj.fetch("state"), DREAM_STATES, "state"),
        enabled: RPCValidation.boolean(obj.fetch("enabled"), "enabled"),
        idle_timeout_ms: RPCValidation.integer(obj.fetch("idleTimeoutMs"), "idleTimeoutMs"),
        is_dreaming: RPCValidation.boolean(obj.fetch("isDreaming"), "isDreaming"),
        last_activity_at: RPCValidation.finite_number(obj.fetch("lastActivityAt"), "lastActivityAt"),
        last_dream: last_raw.nil? ? nil : DreamCycleSummary.from_rpc(last_raw),
        total_saved_in_session: RPCValidation.integer(obj.fetch("totalSavedInSession"), "totalSavedInSession"),
        dreams_today: RPCValidation.integer(obj.fetch("dreamsToday"), "dreamsToday"),
        max_dreams_per_day: RPCValidation.integer(obj.fetch("maxDreamsPerDay"), "maxDreamsPerDay"),
        unreviewed_count: RPCValidation.integer(obj.fetch("unreviewedCount"), "unreviewedCount"),
        active_lenses: lenses,
        activity_log: CLI3Validation.optional_string_array(obj["activityLog"], "activityLog"),
        live_insights: if insights_raw.nil?
                         nil
                       else
                         RPCValidation.array(insights_raw, "liveInsights").map do |item|
                           DreamLiveInsight.from_rpc(item)
                         end.freeze
                       end
      )
    end

    alias_method :enabled?, :enabled
    alias_method :dreaming?, :is_dreaming
  end

  DreamNowResult = Data.define(:summary, :snapshot) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "dream now result")
      summary_raw = obj["summary"]
      new(
        summary: summary_raw.nil? ? nil : DreamCycleSummary.from_rpc(summary_raw),
        snapshot: DreamSnapshot.from_rpc(obj.fetch("snapshot"))
      )
    end
  end

  DreamReviewParams = Data.define(:include_stale, :auto_expire) do
    def initialize(include_stale: nil, auto_expire: nil) = super

    def to_rpc
      {
        "includeStale" => RPCValidation.optional_boolean(include_stale, "include_stale"),
        "autoExpire" => RPCValidation.optional_boolean(auto_expire, "auto_expire")
      }.compact
    end
  end

  DreamReviewEntry = Data.define(
    :id, :content, :tags, :anchors, :commit_sha, :confidence, :stale, :stale_reason, :created_at, :updated_at
  ) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "dream review entry")
      anchors = RPCValidation.array(obj.fetch("anchors"), "anchors").map do |item|
        DreamEvidenceAnchor.from_rpc(item)
      end.freeze
      new(
        id: RPCValidation.string(obj.fetch("id"), "id"),
        content: RPCValidation.string(obj.fetch("content"), "content"),
        tags: CLI3Validation.string_array(obj.fetch("tags"), "tags"),
        anchors: anchors,
        commit_sha: RPCValidation.optional_string(obj["commitSha"], "commitSha"),
        confidence: CLI3Validation.optional_enum(obj["confidence"], DREAM_CONFIDENCES, "confidence"),
        stale: RPCValidation.boolean(obj.fetch("stale"), "stale"),
        stale_reason: RPCValidation.optional_string(obj["staleReason"], "staleReason"),
        created_at: RPCValidation.string(obj.fetch("createdAt"), "createdAt"),
        updated_at: RPCValidation.string(obj.fetch("updatedAt"), "updatedAt")
      )
    end

    alias_method :stale?, :stale
  end

  DreamReviewResult = Data.define(:entries, :snapshot) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "dream review result")
      entries = RPCValidation.array(obj.fetch("entries"), "entries").map do |entry|
        DreamReviewEntry.from_rpc(entry)
      end.freeze
      new(entries: entries, snapshot: DreamSnapshot.from_rpc(obj.fetch("snapshot")))
    end
  end

  DreamDecisionParams = Data.define(:id) do
    def to_rpc
      { "id" => CLI3Validation.non_blank_string(id, "id") }
    end
  end

  DreamMutationResult = Data.define(:success, :id, :snapshot) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "dream mutation result")
      new(
        success: RPCValidation.boolean(obj.fetch("success"), "success"),
        id: RPCValidation.string(obj.fetch("id"), "id"),
        snapshot: DreamSnapshot.from_rpc(obj.fetch("snapshot"))
      )
    end

    alias_method :success?, :success
  end

  DreamPruneResult = Data.define(:expired_count, :expired_ids, :snapshot) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "dream prune result")
      new(
        expired_count: RPCValidation.integer(obj.fetch("expiredCount"), "expiredCount"),
        expired_ids: CLI3Validation.string_array(obj.fetch("expiredIds"), "expiredIds"),
        snapshot: DreamSnapshot.from_rpc(obj.fetch("snapshot"))
      )
    end
  end

  DreamConfigParams = Data.define(:enabled, :idle_timeout_minutes) do
    def initialize(enabled: nil, idle_timeout_minutes: nil) = super

    def to_rpc
      {
        "enabled" => RPCValidation.optional_boolean(enabled, "enabled"),
        "idleTimeoutMinutes" => CLI3Validation.optional_finite_number(
          idle_timeout_minutes, "idle_timeout_minutes"
        )
      }.compact
    end
  end

  BrowserCapabilitiesParams = Data.define(:protocol_version, :extension_version, :tools) do
    def to_rpc
      version = RPCValidation.integer(protocol_version, "protocol_version")
      raise ArgumentError, "protocol_version must be positive" unless version.positive?

      {
        "protocolVersion" => version,
        "extensionVersion" => CLI3Validation.non_blank_string(extension_version, "extension_version"),
        "tools" => CLI3Validation.string_array(tools, "tools")
      }
    end
  end

  BrowserCapabilitiesResult = Data.define(:enabled, :protocol_version, :tools) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "browser capabilities result")
      version = RPCValidation.integer(obj.fetch("protocolVersion"), "protocolVersion")
      raise ArgumentError, "protocolVersion must be 1 or 2" unless [1, 2].include?(version)

      new(
        enabled: RPCValidation.boolean(obj.fetch("enabled"), "enabled"),
        protocol_version: version,
        tools: CLI3Validation.string_array(obj.fetch("tools"), "tools")
      )
    end

    alias_method :enabled?, :enabled
  end

  AuthenticatedUser = Data.define(:id, :email, :name, :avatar_url) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "authenticated user")
      new(
        id: RPCValidation.string(obj.fetch("id"), "id"),
        email: RPCValidation.string(obj.fetch("email"), "email"),
        name: RPCValidation.optional_string(obj["name"], "name"),
        avatar_url: RPCValidation.optional_string(obj["avatarUrl"], "avatarUrl")
      )
    end
  end

  ContextUsageResult = Data.define(
    :system_prompt, :tools, :messages, :mcp_tools, :memory_files, :total,
    :context_window, :usage_percent, :is_warning, :is_critical
  ) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "context usage result")
      new(
        system_prompt: RPCValidation.integer(obj.fetch("systemPrompt"), "systemPrompt"),
        tools: RPCValidation.integer(obj.fetch("tools"), "tools"),
        messages: RPCValidation.integer(obj.fetch("messages"), "messages"),
        mcp_tools: RPCValidation.integer(obj.fetch("mcpTools"), "mcpTools"),
        memory_files: RPCValidation.integer(obj.fetch("memoryFiles"), "memoryFiles"),
        total: RPCValidation.integer(obj.fetch("total"), "total"),
        context_window: RPCValidation.optional_integer(obj["contextWindow"], "contextWindow"),
        usage_percent: CLI3Validation.optional_finite_number(obj["usagePercent"], "usagePercent"),
        is_warning: RPCValidation.optional_boolean(obj["isWarning"], "isWarning"),
        is_critical: RPCValidation.optional_boolean(obj["isCritical"], "isCritical")
      )
    end

    alias_method :warning?, :is_warning
    alias_method :critical?, :is_critical
  end

  ACTIVE_AGENT_MODES = %w[interactive command rpc acp teammate].freeze
  ACTIVE_AGENT_STALE_THRESHOLD_MS = 15_000
  ACTIVE_AGENT_HEARTBEAT_MS = 5_000

  ActiveAgentHeadRef = Data.define(:branch, :sha) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "active agent headRef")
      new(
        branch: RPCValidation.optional_string(obj["branch"], "branch"),
        sha: RPCValidation.string(obj.fetch("sha"), "sha")
      )
    end
  end

  ActiveAgentActivity = Data.define(:status, :current_tool, :description, :claims, :head_ref) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "active agent activity")
      head_raw = obj["headRef"]
      new(
        status: RPCValidation.optional_string(obj["status"], "status"),
        current_tool: RPCValidation.optional_string(obj["currentTool"], "currentTool"),
        description: RPCValidation.optional_string(obj["description"], "description"),
        claims: CLI3Validation.optional_string_array(obj["claims"], "claims"),
        head_ref: head_raw.nil? ? nil : ActiveAgentHeadRef.from_rpc(head_raw)
      )
    end
  end

  ActiveAgentRecord = Data.define(
    :session_id, :instance_id, :pid, :mode, :workspace, :model,
    :started_at, :updated_at, :activity, :tokens_usage_status,
    :session_tokens_used, :communication
  ) do
    def self.from_rpc(value)
      obj = RPCValidation.object(value, "active agent record")
      act_raw = obj["activity"]
      comm_raw = obj["communication"]
      new(
        session_id: RPCValidation.string(obj.fetch("sessionId"), "sessionId"),
        instance_id: RPCValidation.optional_string(obj["instanceId"], "instanceId"),
        pid: RPCValidation.optional_integer(obj["pid"], "pid"),
        mode: CLI3Validation.optional_enum(obj["mode"], ACTIVE_AGENT_MODES, "mode"),
        workspace: RPCValidation.optional_string(obj["workspace"], "workspace"),
        model: RPCValidation.optional_string(obj["model"], "model"),
        started_at: obj["startedAt"],
        updated_at: obj["updatedAt"],
        activity: act_raw.nil? ? nil : ActiveAgentActivity.from_rpc(act_raw),
        tokens_usage_status: CLI3Validation.optional_enum(
          obj["tokensUsageStatus"], TOKEN_USAGE_STATUSES, "tokensUsageStatus"
        ),
        session_tokens_used: CLI3Validation.optional_finite_number(obj["sessionTokensUsed"], "sessionTokensUsed"),
        communication: comm_raw.nil? ? nil : RPCValidation.object(comm_raw, "communication").freeze
      )
    end
  end

  module ActiveAgentRegistry
    module_function

    def read(home_dir: nil, include_stale: false, stale_after_ms: ACTIVE_AGENT_STALE_THRESHOLD_MS, now_ms: nil)
      base_dir = home_dir || ENV["AUTOHAND_HOME"] || File.join(Dir.home, ".autohand")
      registry_dir = File.join(base_dir, "active-agents")
      return [] unless Dir.exist?(registry_dir)

      current_ms = now_ms || (Time.now.to_f * 1_000.0)
      Dir.glob(File.join(registry_dir, "*.json")).filter_map do |entry_path|
        record = ActiveAgentRecord.from_rpc(JSON.parse(File.read(entry_path)))
        next if !include_stale && stale?(record.updated_at, current_ms, stale_after_ms)

        record
      rescue StandardError
        nil
      end
    end

    def stale?(updated_at, current_ms, stale_after_ms)
      ts_ms = case updated_at
              when Numeric then updated_at.to_f
              when String then Time.iso8601(updated_at).to_f * 1_000.0
              end
      ts_ms ? (current_ms - ts_ms) > stale_after_ms : false
    rescue ArgumentError
      false
    end
  end

  HOOK_PROGRAM_STATUS_STATES = %w[idle done error clear working blocked].freeze
  HOOK_PROGRAM_STATUS_KINDS = %w[permission question auth].freeze

  HookProgramStatusEvent = Data.define(
    :state, :id, :app, :title, :message, :progress, :kind, :timestamp
  ) do
    include EventKeyAccess

    def self.from_rpc(value)
      obj = RPCValidation.object(value, "program-status hook event")
      new(
        state: RPCValidation.enum(obj.fetch("state"), HOOK_PROGRAM_STATUS_STATES, "state"),
        id: RPCValidation.optional_string(obj["id"], "id"),
        app: RPCValidation.optional_string(obj["app"], "app"),
        title: RPCValidation.optional_string(obj["title"], "title"),
        message: RPCValidation.optional_string(obj["message"], "message"),
        progress: CLI3Validation.optional_finite_number(obj["progress"], "progress"),
        kind: CLI3Validation.optional_enum(obj["kind"], HOOK_PROGRAM_STATUS_KINDS, "kind"),
        timestamp: RPCValidation.string(obj.fetch("timestamp"), "timestamp")
      )
    end

    def type = "hook_program_status"
    def method = "autohand.hook.programStatus"
  end

  SUBAGENT_ACTIVITY_MEMBERS = %i[
    subagent_id subagent_name subagent_type parent_id source status workspace activity message timestamp
  ].freeze

  module SubagentActivityHookBuilder
    def parse_subagent_activity(value, label)
      obj = RPCValidation.object(value, label)
      {
        subagent_id: RPCValidation.string(obj.fetch("subagentId"), "subagentId"),
        subagent_name: RPCValidation.string(obj.fetch("subagentName"), "subagentName"),
        subagent_type: RPCValidation.string(obj.fetch("subagentType"), "subagentType"),
        parent_id: RPCValidation.optional_string(obj["parentId"], "parentId"),
        source: RPCValidation.optional_string(obj["source"], "source"),
        status: RPCValidation.optional_string(obj["status"], "status"),
        workspace: RPCValidation.optional_string(obj["workspace"], "workspace"),
        activity: RPCValidation.optional_string(obj["activity"], "activity"),
        message: RPCValidation.optional_string(obj["message"], "message"),
        timestamp: RPCValidation.string(obj.fetch("timestamp"), "timestamp")
      }
    end
  end

  HookSubagentStartEvent = Data.define(*SUBAGENT_ACTIVITY_MEMBERS) do
    include EventKeyAccess
    extend SubagentActivityHookBuilder

    def self.from_rpc(value) = new(**parse_subagent_activity(value, "subagent-start hook event"))
    def type = "hook_subagent_start"
    def method = "autohand.hook.subagentStart"
  end

  HookSubagentProgressEvent = Data.define(*SUBAGENT_ACTIVITY_MEMBERS) do
    include EventKeyAccess
    extend SubagentActivityHookBuilder

    def self.from_rpc(value) = new(**parse_subagent_activity(value, "subagent-progress hook event"))
    def type = "hook_subagent_progress"
    def method = "autohand.hook.subagentProgress"
  end

  HookSubagentMessageEvent = Data.define(*SUBAGENT_ACTIVITY_MEMBERS) do
    include EventKeyAccess
    extend SubagentActivityHookBuilder

    def self.from_rpc(value) = new(**parse_subagent_activity(value, "subagent-message hook event"))
    def type = "hook_subagent_message"
    def method = "autohand.hook.subagentMessage"
  end

  HookSubagentCancelRequestedEvent = Data.define(*SUBAGENT_ACTIVITY_MEMBERS) do
    include EventKeyAccess
    extend SubagentActivityHookBuilder

    def self.from_rpc(value) = new(**parse_subagent_activity(value, "subagent-cancel hook event"))
    def type = "hook_subagent_cancel_requested"
    def method = "autohand.hook.subagentCancelRequested"
  end

  HOOK_COMPUTER_USE_STATUSES = %w[running done unverified failed cancelled finished].freeze
  COMPUTER_USE_MEMBERS = %i[
    run_id status action tool tool_call_id success error duration tool_calls_count timestamp
  ].freeze

  module ComputerUseHookBuilder
    def parse_computer_use(value, label)
      obj = RPCValidation.object(value, label)
      {
        run_id: RPCValidation.string(obj.fetch("runId"), "runId"),
        status: CLI3Validation.optional_enum(obj["status"], HOOK_COMPUTER_USE_STATUSES, "status"),
        action: RPCValidation.optional_string(obj["action"], "action"),
        tool: RPCValidation.optional_string(obj["tool"], "tool"),
        tool_call_id: RPCValidation.optional_string(obj["toolCallId"], "toolCallId"),
        success: RPCValidation.optional_boolean(obj["success"], "success"),
        error: RPCValidation.optional_string(obj["error"], "error"),
        duration: CLI3Validation.optional_finite_number(obj["duration"], "duration"),
        tool_calls_count: RPCValidation.optional_integer(obj["toolCallsCount"], "toolCallsCount"),
        timestamp: RPCValidation.string(obj.fetch("timestamp"), "timestamp")
      }
    end
  end

  HookComputerUseStartEvent = Data.define(*COMPUTER_USE_MEMBERS) do
    include EventKeyAccess
    extend ComputerUseHookBuilder

    def self.from_rpc(value) = new(**parse_computer_use(value, "computer-use-start hook event"))
    def type = "hook_computer_use_start"
    def method = "autohand.hook.computerUseStart"
  end

  HookComputerUseProgressEvent = Data.define(*COMPUTER_USE_MEMBERS) do
    include EventKeyAccess
    extend ComputerUseHookBuilder

    def self.from_rpc(value) = new(**parse_computer_use(value, "computer-use-progress hook event"))
    def type = "hook_computer_use_progress"
    def method = "autohand.hook.computerUseProgress"
  end

  HookComputerUseErrorEvent = Data.define(*COMPUTER_USE_MEMBERS) do
    include EventKeyAccess
    extend ComputerUseHookBuilder

    def self.from_rpc(value) = new(**parse_computer_use(value, "computer-use-error hook event"))
    def type = "hook_computer_use_error"
    def method = "autohand.hook.computerUseError"
  end

  HookComputerUseStopEvent = Data.define(*COMPUTER_USE_MEMBERS) do
    include EventKeyAccess
    extend ComputerUseHookBuilder

    def self.from_rpc(value) = new(**parse_computer_use(value, "computer-use-stop hook event"))
    def type = "hook_computer_use_stop"
    def method = "autohand.hook.computerUseStop"
  end

  HOOK_REVIEW_EVENTS = %w[review:start review:end review:paused review:failed review:completed].freeze
  REVIEW_HOOK_MEMBERS = %i[
    session_id event kind audience format surface status target base head focus duration success error timestamp
  ].freeze

  module ReviewHookBuilder
    def parse_review_hook(value, expected_event, label)
      obj = RPCValidation.object(value, label)
      event_name = RPCValidation.enum(obj.fetch("event"), [expected_event], "event")
      {
        session_id: RPCValidation.optional_string(obj["sessionId"], "sessionId"),
        event: event_name,
        kind: RPCValidation.optional_string(obj["kind"], "kind"),
        audience: RPCValidation.optional_string(obj["audience"], "audience"),
        format: RPCValidation.optional_string(obj["format"], "format"),
        surface: RPCValidation.optional_string(obj["surface"], "surface"),
        status: RPCValidation.optional_string(obj["status"], "status"),
        target: RPCValidation.optional_string(obj["target"], "target"),
        base: RPCValidation.optional_string(obj["base"], "base"),
        head: RPCValidation.optional_string(obj["head"], "head"),
        focus: RPCValidation.optional_string(obj["focus"], "focus"),
        duration: CLI3Validation.optional_finite_number(obj["duration"], "duration"),
        success: RPCValidation.optional_boolean(obj["success"], "success"),
        error: RPCValidation.optional_string(obj["error"], "error"),
        timestamp: RPCValidation.string(obj.fetch("timestamp"), "timestamp")
      }
    end
  end

  HookReviewStartEvent = Data.define(*REVIEW_HOOK_MEMBERS) do
    include EventKeyAccess
    extend ReviewHookBuilder

    def self.from_rpc(value) = new(**parse_review_hook(value, "review:start", "review-start hook event"))
    def type = "hook_review_start"
    def method = "autohand.hook.reviewStart"
  end

  HookReviewEndEvent = Data.define(*REVIEW_HOOK_MEMBERS) do
    include EventKeyAccess
    extend ReviewHookBuilder

    def self.from_rpc(value) = new(**parse_review_hook(value, "review:end", "review-end hook event"))
    def type = "hook_review_end"
    def method = "autohand.hook.reviewEnd"
  end

  HookReviewPausedEvent = Data.define(*REVIEW_HOOK_MEMBERS) do
    include EventKeyAccess
    extend ReviewHookBuilder

    def self.from_rpc(value) = new(**parse_review_hook(value, "review:paused", "review-paused hook event"))
    def type = "hook_review_paused"
    def method = "autohand.hook.reviewPaused"
  end

  HookReviewFailedEvent = Data.define(*REVIEW_HOOK_MEMBERS) do
    include EventKeyAccess
    extend ReviewHookBuilder

    def self.from_rpc(value) = new(**parse_review_hook(value, "review:failed", "review-failed hook event"))
    def type = "hook_review_failed"
    def method = "autohand.hook.reviewFailed"
  end

  HookReviewCompletedEvent = Data.define(*REVIEW_HOOK_MEMBERS) do
    include EventKeyAccess
    extend ReviewHookBuilder

    def self.from_rpc(value) = new(**parse_review_hook(value, "review:completed", "review-completed hook event"))
    def type = "hook_review_completed"
    def method = "autohand.hook.reviewCompleted"
  end

  HookRateLimitEvent = Data.define(
    :error, :code, :retry_after_ms, :http_status, :model, :provider, :timestamp
  ) do
    include EventKeyAccess

    def self.from_rpc(value)
      obj = RPCValidation.object(value, "rate-limit hook event")
      new(
        error: RPCValidation.string(obj.fetch("error"), "error"),
        code: RPCValidation.optional_string(obj["code"], "code"),
        retry_after_ms: CLI3Validation.optional_non_negative_finite_number(obj["retryAfterMs"], "retryAfterMs"),
        http_status: RPCValidation.optional_integer(obj["httpStatus"], "httpStatus"),
        model: RPCValidation.optional_string(obj["model"], "model"),
        provider: RPCValidation.optional_string(obj["provider"], "provider"),
        timestamp: RPCValidation.string(obj.fetch("timestamp"), "timestamp")
      )
    end

    def type = "hook_rate_limit"
    def method = "autohand.hook.rateLimit"
  end

  UpdateAvailableEvent = Data.define(
    :current_version, :latest_version, :channel, :release_url, :update_command
  ) do
    include EventKeyAccess

    def self.from_rpc(value)
      obj = RPCValidation.object(value, "updateAvailable event")
      new(
        current_version: RPCValidation.string(obj.fetch("currentVersion"), "currentVersion"),
        latest_version: RPCValidation.string(obj.fetch("latestVersion"), "latestVersion"),
        channel: RPCValidation.string(obj.fetch("channel"), "channel"),
        release_url: RPCValidation.optional_string(obj["releaseUrl"], "releaseUrl"),
        update_command: RPCValidation.string(obj.fetch("updateCommand"), "updateCommand")
      )
    end

    def type = "update_available"
    def method = "autohand.updateAvailable"
  end

  SwarmUpdateEvent = Data.define(:snapshot, :timestamp) do
    include EventKeyAccess

    def self.from_rpc(value)
      obj = RPCValidation.object(value, "swarmUpdate event")
      new(
        snapshot: SwarmSnapshot.from_rpc(obj.fetch("snapshot")),
        timestamp: RPCValidation.string(obj.fetch("timestamp"), "timestamp")
      )
    end

    def type = "swarm_update"
    def method = "autohand.swarmUpdate"
  end

  DreamUpdateEvent = Data.define(:snapshot, :timestamp) do
    include EventKeyAccess

    def self.from_rpc(value)
      obj = RPCValidation.object(value, "dreamUpdate event")
      new(
        snapshot: DreamSnapshot.from_rpc(obj.fetch("snapshot")),
        timestamp: RPCValidation.string(obj.fetch("timestamp"), "timestamp")
      )
    end

    def type = "dream_update"
    def method = "autohand.dreamUpdate"
  end

  ScheduleTriggeredEvent = Data.define(:prompt, :schedule_id, :timestamp) do
    include EventKeyAccess

    def self.from_rpc(value)
      obj = RPCValidation.object(value, "schedule.triggered event")
      new(
        prompt: RPCValidation.optional_string(obj["prompt"], "prompt"),
        schedule_id: RPCValidation.optional_string(obj["scheduleId"], "scheduleId"),
        timestamp: RPCValidation.string(obj.fetch("timestamp"), "timestamp")
      )
    end

    def type = "schedule_triggered"
    def method = "autohand.schedule.triggered"
  end

  SkillAttachmentEvent = Data.define(:receipt, :timestamp) do
    include EventKeyAccess

    def self.from_rpc(value)
      obj = RPCValidation.object(value, "skillAttachment event")
      raise KeyError, "receipt is required" unless obj.key?("receipt")

      new(
        receipt: obj["receipt"],
        timestamp: RPCValidation.string(obj.fetch("timestamp"), "timestamp")
      )
    end

    def type = "skill_attachment"
    def method = "autohand.skillAttachment"
  end

  PeerUpdateEvent = Data.define(:event, :timestamp) do
    include EventKeyAccess

    def self.from_rpc(value)
      obj = RPCValidation.object(value, "peerUpdate event")
      new(
        event: RPCValidation.object(obj.fetch("event"), "event").freeze,
        timestamp: RPCValidation.string(obj.fetch("timestamp"), "timestamp")
      )
    end

    def type = "peer_update"
    def method = "autohand.peerUpdate"
  end

  ResourceUpdateEvent = Data.define(:event, :timestamp) do
    include EventKeyAccess

    def self.from_rpc(value)
      obj = RPCValidation.object(value, "resourceUpdate event")
      new(
        event: RPCValidation.object(obj.fetch("event"), "event").freeze,
        timestamp: RPCValidation.string(obj.fetch("timestamp"), "timestamp")
      )
    end

    def type = "resource_update"
    def method = "autohand.resourceUpdate"
  end

  PingEvent = Data.define(:timestamp) do
    include EventKeyAccess

    def self.from_rpc(value)
      obj = value.nil? ? {} : RPCValidation.object(value, "ping event")
      new(timestamp: RPCValidation.optional_string(obj["timestamp"], "timestamp"))
    end

    def type = "ping"
    def method = "autohand.ping"
  end
end
