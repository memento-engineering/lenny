import 'package:leonard_agent/leonard_agent.dart' show TrajectoryRecord;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'conversation/context_meter.dart';
import 'conversation/conversation_state.dart' show ConversationState, RunStatus;
import 'conversation/conversation_view_model.dart';
import 'conversation/run_status_header.dart';
import 'conversation/transcript_list.dart';
import 'dtd_acp_model_provider.dart';
import 'manifest_probe.dart';
import 'observation/observation_panel.dart';
import 'observation/observation_panel_controller.dart' show ObservationLoader;
import 'panel_host.dart';
import 'panels/model_catalog.dart';
import 'panels/panel_provider_factory.dart' show buildPanelProvider;
import 'panels/prompt_panel_config_store.dart';
import 'panels/prompt_panel_controller.dart'
    show PromptPanelController, SessionFactory;
import 'panels/prompt_tab_mount.dart';
import 'panels/provider_config_store.dart';
import 'panels/timeline_panel_mount.dart';

/// The visible content of the extension: panel host + tabbed Scaffold.
///
/// Split out from `LeonardDevToolsExtension` so widget tests can pump
/// it without triggering `DevToolsExtension`'s browser-only
/// initialization.
///
/// The shell owns one [ProviderConfigStore] and one [ModelCatalog] — the
/// prompt-panel mount layer consumes both. Tests can pass an in-memory
/// store; production wires a [DtdProviderConfigStore]. The shell also
/// drives the Prompt tab off the live manifest probe owned by
/// [LeonardPanelHost], so extension toggles reflect the connected app.
///
/// The shell is `serviceManager`-free: `main.dart` builds [manifestProbe]
/// and [sessionFactory] as closures over `serviceManager.service`, so
/// pure-VM widget tests can pump the shell without the DevTools globals.
class LeonardShell extends StatefulWidget {
  LeonardShell({
    super.key,
    required this.manifestProbe,
    required this.sessionFactory,
    required this.observationLoader,
    this.probeRetrigger,
    ProviderConfigStore? store,
    ModelCatalog? catalog,
    PromptPanelConfigStore? promptConfigStore,
    DtdAcpPanelClient? acpPanelClient,
  }) : store = store ?? InMemoryProviderConfigStore(),
       catalog = catalog ?? ModelCatalog(),
       promptConfigStore =
           promptConfigStore ?? InMemoryPromptPanelConfigStore(),
       acpPanelClient = acpPanelClient ?? DtdAcpPanelClient.unavailable();

  /// Loads the active extension manifest for [LeonardPanelHost].
  /// Production wires a closure over `serviceManager.service` + the main
  /// isolate id (built on [probeManifest]); tests pass a stub.
  final ManifestProbe manifestProbe;

  /// Builds the in-panel [LeonardSession]. Production wires a closure
  /// over `serviceManager.service` + the main isolate id (via
  /// [LeonardSession.fromVmService]); tests pass a stub.
  final SessionFactory sessionFactory;

  /// Asks the connected app for its observation over its DevTools service.
  final ObservationLoader observationLoader;

  /// Optional listenable that, when it fires, triggers a fresh probe.
  /// Production wires `Listenable.merge([serviceManager.connectedState,
  /// serviceManager.isolateManager.mainIsolate])` so reconnects re-load
  /// the extension manifest.
  final Listenable? probeRetrigger;

  /// Per-provider config persistence.
  final ProviderConfigStore store;

  /// Shared model catalog.
  final ModelCatalog catalog;

  /// Persists and restores last-used prompt form state across reloads.
  final PromptPanelConfigStore promptConfigStore;

  /// Web-safe bridge to the host-side ACP service.
  final DtdAcpPanelClient acpPanelClient;

  @override
  State<LeonardShell> createState() => _LeonardShellState();
}

class _LeonardShellState extends State<LeonardShell> {
  final GlobalKey<LeonardPanelHostState> _hostKey =
      GlobalKey<LeonardPanelHostState>();

  /// Holds the controller's live trajectory stream once the prompt
  /// composer starts a session. The TranscriptList reads through the
  /// ViewModel which subscribes to this stream.
  final ValueNotifier<Stream<TrajectoryRecord>?> _trajectory =
      ValueNotifier<Stream<TrajectoryRecord>?>(null);

  final ValueNotifier<RunStatus?> _completionStatus = ValueNotifier<RunStatus?>(
    null,
  );

  final ValueNotifier<int> _sessionGeneration = ValueNotifier<int>(0);

  ConversationViewModel? _conversationVm;

  @override
  void initState() {
    super.initState();
    widget.probeRetrigger?.addListener(_onRetrigger);
    _trajectory.addListener(_onTrajectoryChanged);
    _completionStatus.addListener(_onCompletionStatusChanged);
    _sessionGeneration.addListener(_onSessionGenerationChanged);
  }

  @override
  void didUpdateWidget(covariant LeonardShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.probeRetrigger != widget.probeRetrigger) {
      oldWidget.probeRetrigger?.removeListener(_onRetrigger);
      widget.probeRetrigger?.addListener(_onRetrigger);
    }
  }

  @override
  void dispose() {
    widget.probeRetrigger?.removeListener(_onRetrigger);
    _trajectory.removeListener(_onTrajectoryChanged);
    _completionStatus.removeListener(_onCompletionStatusChanged);
    _sessionGeneration.removeListener(_onSessionGenerationChanged);
    _sessionGeneration.dispose();
    _completionStatus.dispose();
    _trajectory.dispose();
    _conversationVm?.dispose();
    super.dispose();
  }

  void _onRetrigger() {
    // ignore: unawaited_futures
    _hostKey.currentState?.refreshManifest();
  }

  void _onCompletionStatusChanged() {
    final status = _completionStatus.value;
    if (status != null) _conversationVm?.complete(status);
  }

  void _onSessionGenerationChanged() {
    _conversationVm?.updateSessionGeneration(_sessionGeneration.value);
  }

  void _onTrajectoryChanged() {
    final stream = _trajectory.value;
    if (stream == null) return;
    final session = _hostKey.currentState?.session;
    if (session == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _trajectory.value == stream) _onTrajectoryChanged();
      });
      return;
    }
    final vm = ConversationViewModel(
      turnEvents: session.turnEvents,
      trajectory: stream,
      sessionGeneration: _sessionGeneration.value,
    );
    setState(() {
      _conversationVm?.dispose();
      _conversationVm = vm;
    });
  }

  @override
  Widget build(BuildContext context) {
    return LeonardPanelHost(
      key: _hostKey,
      manifestProbe: widget.manifestProbe,
      sessionFactory: widget.sessionFactory,
      child: DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: const TabBar(
            isScrollable: true,
            tabs: <Tab>[
              Tab(text: 'Conversation'),
              Tab(text: 'Timeline'),
              Tab(text: 'Observation'),
            ],
          ),
          body: TabBarView(
            physics: const NeverScrollableScrollPhysics(),
            children: <Widget>[
              _conversationBody(),
              ValueListenableBuilder<Stream<TrajectoryRecord>?>(
                valueListenable: _trajectory,
                builder: (context, stream, _) =>
                    TimelinePanelMount(trajectoryStream: stream),
              ),
              ObservationPanel(loader: widget.observationLoader),
            ],
          ),
        ),
      ),
    );
  }

  Widget _conversationBody() => Column(
    children: [
      RunStatusHeader(vm: _conversationVm),
      _conversationVm != null
          ? ValueListenableBuilder<ConversationState>(
              valueListenable: _conversationVm!,
              builder: (_, state, __) => ContextMeter(usage: state.usage),
            )
          : const SizedBox.shrink(),
      Expanded(
        child: _conversationVm != null
            ? TranscriptList(viewModel: _conversationVm!)
            : const Center(
                child: Text(
                  'Start a session to see the transcript.',
                  key: Key('transcript.idle'),
                ),
              ),
      ),
      // Composer pinned to the bottom as a compact bar (NOT Expanded) so
      // the transcript above fills all remaining space — no dead gap.
      // Settings reveal on demand above the bar (see PromptPanel).
      _PromptTabBody(
        hostKey: _hostKey,
        store: widget.store,
        catalog: widget.catalog,
        promptConfigStore: widget.promptConfigStore,
        acpPanelClient: widget.acpPanelClient,
        trajectorySink: _trajectory,
        completionSink: _completionStatus,
        sessionGenerationSink: _sessionGeneration,
      ),
    ],
  );
}

/// Renders the Prompt tab off the host's `ValueListenable<ManifestProbeResult>`.
///
/// On `Loaded`, builds the real [PromptTabMount] wired to the shell's
/// shared [ProviderConfigStore] + [ModelCatalog]; on `Loading` /
/// `BindingMissing` / `Failed`, surfaces the corresponding status.
class _PromptTabBody extends StatelessWidget {
  const _PromptTabBody({
    required this.hostKey,
    required this.store,
    required this.catalog,
    required this.promptConfigStore,
    required this.acpPanelClient,
    required this.trajectorySink,
    required this.completionSink,
    required this.sessionGenerationSink,
  });

  final GlobalKey<LeonardPanelHostState> hostKey;
  final ProviderConfigStore store;
  final ModelCatalog catalog;
  final PromptPanelConfigStore promptConfigStore;
  final DtdAcpPanelClient acpPanelClient;

  /// Write-side seam — the prompt tab assigns the controller's live
  /// trajectory stream here when a session starts; the Timeline tab
  /// reads through this notifier.
  final ValueNotifier<Stream<TrajectoryRecord>?> trajectorySink;

  final ValueNotifier<RunStatus?> completionSink;

  /// Resident generation shared by the event watcher and status snapshot.
  final ValueNotifier<int> sessionGenerationSink;

  @override
  Widget build(BuildContext context) {
    // The host is an ancestor of this widget (we are inside its `child`),
    // so its State exists by the time this builds.
    final hostState = hostKey.currentState;
    if (hostState == null) {
      // Defensive: should not happen in normal mount order.
      return const SizedBox.shrink();
    }
    return ValueListenableBuilder<ManifestProbeResult>(
      valueListenable: hostState.manifest,
      builder: (context, result, _) {
        return switch (result) {
          ManifestProbeLoading() => const Center(
            child: CircularProgressIndicator(
              key: Key('prompt.manifestLoading'),
            ),
          ),
          ManifestProbeBindingMissing() => const _BindingMissingBanner(
            message:
                'Binding not detected. Add LeonardBinding.ensureInitialized() to your app\'s main().',
          ),
          ManifestProbeFailed(:final message) => _BindingMissingBanner(
            message: 'Binding not detected: $message',
          ),
          ManifestProbeLoaded(:final extensions) => PromptTabMount(
            extensions: extensions,
            store: store,
            catalog: catalog,
            promptConfigStore: promptConfigStore,
            acpPanelClient: acpPanelClient,
            controllerFactory: () => PromptPanelController(
              factory: hostState.ensureSession,
              onStop: hostState.endSession,
              providerFactory: (providerConfig, modelId, sessionId) =>
                  buildPanelProvider(
                    providerConfig,
                    modelId,
                    sessionId,
                    acpPanelClient: acpPanelClient,
                  ),
            ),
            trajectorySink: trajectorySink,
            completionSink: completionSink,
            sessionGenerationSink: sessionGenerationSink,
          ),
        };
      },
    );
  }
}

class _BindingMissingBanner extends StatelessWidget {
  const _BindingMissingBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Text(message, key: const Key('prompt.bindingNotDetected')),
    );
  }
}
