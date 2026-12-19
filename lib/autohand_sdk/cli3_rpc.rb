# frozen_string_literal: true

require_relative "cli3_types"

module AutohandSDK
  module CLI3RPC
    def set_browser_capabilities(protocol_version:, extension_version:, tools:)
      params = BrowserCapabilitiesParams.new(
        protocol_version: protocol_version,
        extension_version: extension_version,
        tools: tools
      )
      request(RPCClient::RPC_METHODS.fetch(:set_browser_capabilities), params.to_rpc)
    end

    def get_swarm_status
      request(RPCClient::RPC_METHODS.fetch(:swarm_status), {})
    end

    def start_swarm(title: nil, goal: nil)
      params = SwarmStartParams.new(title: title, goal: goal)
      request(RPCClient::RPC_METHODS.fetch(:swarm_start), params.to_rpc)
    end

    def swarm_action(action, **options)
      params = SwarmActionParams.new(action: action, **options)
      request(RPCClient::RPC_METHODS.fetch(:swarm_action), params.to_rpc)
    end

    def post_swarm_message(body, author: nil, kind: nil)
      params = SwarmPostParams.new(body: body, author: author, kind: kind)
      request(RPCClient::RPC_METHODS.fetch(:swarm_post), params.to_rpc)
    end

    def get_swarm_diff(name: nil)
      params = SwarmDiffParams.new(name: name)
      request(RPCClient::RPC_METHODS.fetch(:swarm_diff), params.to_rpc)
    end

    def merge_swarm_worker(name, test_command: nil, kill_after: nil, summary: nil)
      params = SwarmMergeParams.new(
        name: name,
        test_command: test_command,
        kill_after: kill_after,
        summary: summary
      )
      request(RPCClient::RPC_METHODS.fetch(:swarm_merge), params.to_rpc)
    end

    def shutdown_swarm
      request(RPCClient::RPC_METHODS.fetch(:swarm_shutdown), {})
    end

    def get_dream_status
      request(RPCClient::RPC_METHODS.fetch(:dream_status), {})
    end

    def dream_now
      request(RPCClient::RPC_METHODS.fetch(:dream_now), {})
    end

    def review_dreams(include_stale: nil, auto_expire: nil)
      params = DreamReviewParams.new(include_stale: include_stale, auto_expire: auto_expire)
      request(RPCClient::RPC_METHODS.fetch(:dream_review), params.to_rpc)
    end

    def keep_dream(id)
      params = DreamDecisionParams.new(id: id)
      request(RPCClient::RPC_METHODS.fetch(:dream_keep), params.to_rpc)
    end

    def dismiss_dream(id)
      params = DreamDecisionParams.new(id: id)
      request(RPCClient::RPC_METHODS.fetch(:dream_dismiss), params.to_rpc)
    end

    def prune_dreams
      request(RPCClient::RPC_METHODS.fetch(:dream_prune), {})
    end

    def configure_dream(enabled: nil, idle_timeout_minutes: nil)
      params = DreamConfigParams.new(enabled: enabled, idle_timeout_minutes: idle_timeout_minutes)
      request(RPCClient::RPC_METHODS.fetch(:dream_config), params.to_rpc)
    end
  end

  module CLI3ClientMethods
    def set_browser_capabilities(protocol_version:, extension_version:, tools:)
      ensure_started
      result = @rpc_client.set_browser_capabilities(
        protocol_version: protocol_version,
        extension_version: extension_version,
        tools: tools
      )
      BrowserCapabilitiesResult.from_rpc(result)
    end

    def typed_context_usage
      ContextUsageResult.from_rpc(get_context_usage)
    end

    def get_swarm_status
      ensure_started
      SwarmSnapshot.from_rpc(@rpc_client.get_swarm_status)
    end

    alias swarm_status get_swarm_status

    def start_swarm(title: nil, goal: nil)
      ensure_started
      SwarmSnapshot.from_rpc(@rpc_client.start_swarm(title: title, goal: goal))
    end

    alias swarm_start start_swarm

    def swarm_action(action, **options)
      ensure_started
      SwarmActionResult.from_rpc(@rpc_client.swarm_action(action, **options))
    end

    def post_swarm_message(body, author: nil, kind: nil)
      ensure_started
      SwarmBoardPost.from_rpc(@rpc_client.post_swarm_message(body, author: author, kind: kind))
    end

    alias swarm_post post_swarm_message

    def get_swarm_diff(name: nil)
      ensure_started
      raw = @rpc_client.get_swarm_diff(name: name)
      RPCValidation.array(raw, "swarm diff list").map { |entry| SwarmDiffResult.from_rpc(entry) }.freeze
    end

    alias swarm_diff get_swarm_diff

    def merge_swarm_worker(name, test_command: nil, kill_after: nil, summary: nil)
      ensure_started
      result = @rpc_client.merge_swarm_worker(
        name,
        test_command: test_command,
        kill_after: kill_after,
        summary: summary
      )
      SwarmMergeResult.from_rpc(result)
    end

    alias swarm_merge merge_swarm_worker

    def shutdown_swarm
      ensure_started
      SwarmShutdownResult.from_rpc(@rpc_client.shutdown_swarm)
    end

    alias swarm_shutdown shutdown_swarm

    def get_dream_status
      ensure_started
      DreamSnapshot.from_rpc(@rpc_client.get_dream_status)
    end

    alias dream_status get_dream_status

    def dream_now
      ensure_started
      DreamNowResult.from_rpc(@rpc_client.dream_now)
    end

    def review_dreams(include_stale: nil, auto_expire: nil)
      ensure_started
      result = @rpc_client.review_dreams(include_stale: include_stale, auto_expire: auto_expire)
      DreamReviewResult.from_rpc(result)
    end

    alias dream_review review_dreams

    def keep_dream(id)
      ensure_started
      DreamMutationResult.from_rpc(@rpc_client.keep_dream(id))
    end

    alias dream_keep keep_dream

    def dismiss_dream(id)
      ensure_started
      DreamMutationResult.from_rpc(@rpc_client.dismiss_dream(id))
    end

    alias dream_dismiss dismiss_dream

    def prune_dreams
      ensure_started
      DreamPruneResult.from_rpc(@rpc_client.prune_dreams)
    end

    alias dream_prune prune_dreams

    def configure_dream(enabled: nil, idle_timeout_minutes: nil)
      ensure_started
      result = @rpc_client.configure_dream(
        enabled: enabled,
        idle_timeout_minutes: idle_timeout_minutes
      )
      DreamSnapshot.from_rpc(result)
    end

    alias dream_config configure_dream
  end
end
