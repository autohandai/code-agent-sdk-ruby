# frozen_string_literal: true

module AutohandSDK
  JSON_RPC_ERROR_CODES = {
    parse_error: -32_700,
    invalid_request: -32_600,
    method_not_found: -32_601,
    invalid_params: -32_602,
    internal_error: -32_603,
    execution_error: -32_000,
    permission_denied: -32_001,
    timeout: -32_002,
    agent_busy: -32_003,
    aborted: -32_004,
    initialization_failed: -32_010,
    authentication_required: -32_011,
    answer_contract_invalid: -32_012,
    output_limit_exceeded: -32_013,
    profile_violation: -32_014,
    inference_destination_blocked: -32_015,
    output_invalid: -32_016
  }.freeze

  class Error < StandardError; end

  class ConfigurationError < Error; end

  class CLIInstallError < Error; end

  class TransportError < Error; end

  class TransportNotStartedError < TransportError; end

  class RequestTimeoutError < TransportError; end

  class StartupRPCError < TransportError
    attr_reader :code, :data

    def initialize(message, code: nil, data: nil)
      super(message)
      @code = code
      @data = data
    end
  end

  class RPCError < Error
    attr_reader :code, :data

    def initialize(message, code: nil, data: nil)
      super(message)
      @code = code
      @data = data
    end
  end

  class StructuredOutputError < Error
    attr_reader :raw_response

    def initialize(message, raw_response)
      @raw_response = raw_response
      super("#{message}\n\nRaw response preview:\n#{preview(raw_response)}")
    end

    private

    def preview(text)
      trimmed = text.to_s.strip
      return "<empty>" if trimmed.empty?
      return trimmed if trimmed.length <= 1_200

      "#{trimmed[0, 1_200]}\n..."
    end
  end
end
