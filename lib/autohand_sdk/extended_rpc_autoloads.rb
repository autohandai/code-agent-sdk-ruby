# frozen_string_literal: true

module AutohandSDK
  RPC_TYPE_AUTOLOADS = %i[
    PermissionAcknowledgementParams PermissionAcknowledgementResult
    DirectoryAccessResponseParams DirectoryAccessResponseResult
    DirectoryAccessAcknowledgementParams DirectoryAccessAcknowledgementResult
    CHANGE_DECISION_ACTIONS ChangesDecisionParams ChangesDecisionError ChangesDecisionResult
    SESSION_HISTORY_STATUSES SessionHistoryParams SessionHistoryEntry SessionHistoryResult
    SessionDetailsParams SESSION_MESSAGE_ROLES SessionMessageToolCall SessionMessage
    SessionDetailsSuccess SessionDetailsFailure SessionDetailsResult SessionAttachParams SessionAttachResult
    YoloSetParams YoloSetResult MCPInputSchema VscodeMCPTool MCPSetVscodeToolsParams MCPSetVscodeToolsResult
    MCPInvokeResponseParams MCPInvokeResponseResult LearnRecommendParams LEARN_AUDIT_STATUSES LearnAuditEntry
    LearnRecommendation LearnRecommendResult LearnUpdateParams LEARN_UPDATE_STATUSES LearnUpdateEntry
    LearnUpdateResult LEARN_GENERATE_SCOPES LearnGenerateParams LearnGenerateResult ToolsRegistryParams
    TOOL_REGISTRY_SOURCES TOOL_REGISTRY_SCOPES ToolRegistryEntry ToolRegistryDiagnostic ToolsRegistryResult
    ContextCompactParams ContextCompactResult UnknownNotificationEvent
    AutomodeIterationEvent AutomodeCompleteEvent AutomodeErrorEvent
    HookPreToolEvent HookPostToolEvent HookPrePromptEvent TOKEN_USAGE_STATUSES HookPostResponseEvent
    HOOK_FILE_CHANGE_TYPES HookFileModifiedEvent HookSessionErrorEvent HOOK_STOP_OUTCOMES HookStopEvent
    HOOK_SESSION_TYPES HookSessionStartEvent HOOK_SESSION_END_REASONS HookSessionEndEvent
    HOOK_SUBAGENT_STOP_REASONS HookSubagentStopEvent HookPermissionRequestEvent HookNotificationEvent
    HookContextCompactedEvent HookContextOverflowEvent HookContextWarningEvent HookContextCriticalEvent
    MCPInvokeRequestEvent MCPToolsChangedEntry MCPToolsChangedEvent LEARN_PROGRESS_STATUSES LearnProgressEvent
  ].freeze

  CLI3_TYPE_AUTOLOADS = %i[
    TURN_OUTCOMES SUBAGENT_STOP_REASONS
    SWARM_MEMBER_STATES SWARM_WORKSPACE_MODES SWARM_WORKER_EVENT_KINDS SWARM_POST_KINDS
    SWARM_ACTION_NAMES SWARM_MERGE_BACKENDS
    SwarmWorkerEvent SwarmMemberSnapshot SwarmBoardPost SwarmPlanGoal SwarmPlanThread SwarmPlan
    SwarmBudgetConfig SwarmSnapshot SwarmStartParams SwarmActionParams SwarmActionResult
    SwarmPostParams SwarmDiffParams SwarmDiffResult SwarmMergeParams SwarmMergeResult SwarmShutdownResult
    DREAM_STATES DREAM_FOCUSES DREAM_LENS_IDS DREAM_CONFIDENCES
    DreamEvidenceAnchor DreamCycleSummary DreamLiveInsight DreamSnapshot DreamNowResult
    DreamReviewParams DreamReviewEntry DreamReviewResult DreamDecisionParams DreamMutationResult
    DreamPruneResult DreamConfigParams
    BrowserCapabilitiesParams BrowserCapabilitiesResult AuthenticatedUser ContextUsageResult
    ACTIVE_AGENT_MODES ACTIVE_AGENT_STALE_THRESHOLD_MS ACTIVE_AGENT_HEARTBEAT_MS
    ActiveAgentHeadRef ActiveAgentActivity ActiveAgentRecord ActiveAgentRegistry
    HOOK_PROGRAM_STATUS_STATES HOOK_PROGRAM_STATUS_KINDS HookProgramStatusEvent
    HookSubagentStartEvent HookSubagentProgressEvent HookSubagentMessageEvent HookSubagentCancelRequestedEvent
    HOOK_COMPUTER_USE_STATUSES HookComputerUseStartEvent HookComputerUseProgressEvent
    HookComputerUseErrorEvent HookComputerUseStopEvent
    HOOK_REVIEW_EVENTS HookReviewStartEvent HookReviewEndEvent HookReviewPausedEvent
    HookReviewFailedEvent HookReviewCompletedEvent HookRateLimitEvent
    UpdateAvailableEvent SwarmUpdateEvent DreamUpdateEvent ScheduleTriggeredEvent
    SkillAttachmentEvent PeerUpdateEvent ResourceUpdateEvent PingEvent
  ].freeze

  RPC_TYPE_AUTOLOADS.each { |constant| autoload constant, "autohand_sdk/rpc_types" }
  CLI3_TYPE_AUTOLOADS.each { |constant| autoload constant, "autohand_sdk/cli3_types" }
end
