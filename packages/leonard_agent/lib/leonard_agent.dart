/// Web-compatible harness library. MUST NOT import dart:io.
library;

export 'src/errors.dart'
    show
        BindingNotInitializedError,
        ObservationEnvelopeError,
        ProtocolVersionError;
export 'src/loop_driver/default_loop_host.dart' show DefaultLoopHost;
export 'src/loop_driver/loop_driver.dart' show LoopDriver;
export 'src/loop_driver/loop_host.dart' show LoopHost;
export 'src/loop_driver/run_usage.dart'
    show
        MeteredModelProvider,
        ModelCallOutcome,
        ModelCallRecord,
        RunUsageLedger;
export 'src/loop_driver/provider_transport.dart'
    show
        ProviderTransportFailure,
        describeThrowable,
        isProviderTransportError,
        kIoTransportExceptionNames,
        kMaxDetailLength,
        scrubCredentials;
export 'src/loop_driver/session_surface.dart' show SessionSurface;
export 'src/loop_driver/extension_failure_tracker.dart'
    show ExtensionFailureTracker;
export 'src/loop_driver/extension_tools.dart'
    show
        buildExtensionTools,
        manifestToolDescriptors,
        unknownExtensionNamespaces;
export 'src/loop_driver/validation_retry.dart'
    show
        InvalidActionExhausted,
        SchemaExhausted,
        ValidationLoopResult,
        decideAndValidate;
export 'src/loop_driver/types.dart'
    show
        HarnessError,
        HarnessErrorWire,
        SessionTermination,
        TurnFailure,
        TurnTimeoutError,
        VmServiceConnectionLost;
export 'src/observation/diff_models.dart'
    show
        ChangedValue,
        CoreDiff,
        NodeChange,
        ObservationDiff,
        ExtensionDiff,
        ExtensionDiffAdded,
        ExtensionDiffOpaque,
        ExtensionDiffRemoved,
        ExtensionDiffStructured,
        RouteLayerChange;
export 'src/observation/observation_differ.dart' show ObservationDiffer;
export 'src/multi_host/multi_host_session.dart'
    show HostAttachment, MultiHostSession;
export 'src/multi_host/multi_host_errors.dart'
    show MultiHostNamespaceCollision, MultiHostUnknownNamespace;
export 'src/multi_host/observation_merge.dart' show mergeObservations;
export 'src/observation/models.dart'
    show
        CoreFragment,
        Observation,
        ExtensionBusy,
        ExtensionFragment,
        RouteLayer,
        RuntimeError,
        SemanticsNode,
        StabilityMetadata;
export 'src/prompt/conversation_builder.dart' show ConversationBuilder;
export 'src/prompt/default_agents_md.dart'
    show kDefaultAgentsMd, kDefaultAgentsMdHash, fnv1a32Hex;
export 'src/prompt/observation_renderer.dart'
    show JsonObservationRenderer, ObservationRenderer;
export 'src/provider/provider.dart';
export 'src/session.dart' show LeonardSession;
export 'src/session_bringup.dart' show BringUpResult, bringUpSession;
export 'src/session/observation_puller.dart' show StabilityPolicy;
export 'src/session/turn_event.dart'
    show
        TurnActionDecided,
        TurnComplete,
        TurnEvent,
        TurnThinking,
        TurnUsage,
        TurnValidation;
export 'src/validation/action_validator.dart'
    show ActionValidator, ValidatorAction;
export 'src/validation/result.dart'
    show ValidationOk, ValidationReject, ValidationResult;
export 'src/types.dart'
    show
        LeonardConfig,
        HandshakeResult,
        ExtensionAutoDisabled,
        ExtensionManifestEntry,
        SessionEnded,
        SessionProgressEvent,
        SessionStarted,
        TurnBegan;
export 'src/trajectory/reader.dart' show TrajectoryReader;
export 'src/trajectory/records.dart'
    show
        ExtensionDisabledEvent,
        ExtensionManifestRecord,
        SessionFooter,
        SessionHeader,
        SessionOutcome,
        TrajectoryRecord,
        TurnRecord,
        UnknownTrajectoryRecord;
export 'src/trajectory/sink.dart' show TrajectorySink;
export 'src/trajectory/writer.dart' show TrajectoryWriter;
export 'src/vm_service_client.dart' show VmServiceClient;
