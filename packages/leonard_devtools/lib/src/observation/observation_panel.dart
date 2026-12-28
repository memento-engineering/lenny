// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'observation_panel_controller.dart';
import 'observation_tree_view.dart';

/// Shows the observation the agent reads, and asks for it anew at the press of
/// a button.
///
/// It reads once when it opens and once for each press. A refresh keeps the
/// tree on screen while it loads, and also when it fails: the error then stands
/// beside the tree.
class ObservationPanel extends StatefulWidget {
  /// Reads through [loader], or through [controller] when one is given.
  const ObservationPanel({super.key, required this.loader, this.controller});

  /// Asks the connected app for its observation.
  final ObservationLoader loader;

  /// Holds what is shown. The panel makes one of its own when this is null, and
  /// disposes only that one.
  final ObservationPanelController? controller;

  @override
  State<ObservationPanel> createState() => _ObservationPanelState();
}

class _ObservationPanelState extends State<ObservationPanel> {
  // Made when none was given, and disposed with this.
  ObservationPanelController? _own;
  late final ObservationPanelController _controller;

  @override
  void initState() {
    super.initState();
    _controller =
        widget.controller ??
        (_own = ObservationPanelController(loader: widget.loader));
    _controller.refresh();
  }

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<ObservationPanelState>(
        valueListenable: _controller,
        builder: (BuildContext context, ObservationPanelState state, _) {
          final Map<String, Object?>? document = state.document;
          return Column(
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: switch (state.error) {
                      final String error when document != null => _ErrorBeside(
                        error,
                      ),
                      _ => const SizedBox.shrink(),
                    },
                  ),
                  IconButton(
                    key: const Key('observation.refresh'),
                    onPressed: _controller.refresh,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              // Always there, so that the tree does not move when a refresh
              // starts and ends.
              SizedBox(
                height: 2,
                child: state.isLoading && document != null
                    ? const LinearProgressIndicator(
                        key: Key('observation.refreshing'),
                      )
                    : null,
              ),
              Expanded(
                child: document != null
                    // One place and one key, whatever the refresh does: the
                    // selection and the open branches live in its State.
                    ? ObservationTreeView(
                        key: const Key('observation.tree'),
                        document: document,
                      )
                    : _WithoutDocument(state),
              ),
            ],
          );
        },
      );
}

/// The [error] of a refresh, in the row above a tree that stayed.
class _ErrorBeside extends StatelessWidget {
  const _ErrorBeside(this.error);

  final String error;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    // The whole of a long one. Two lines fit beside the button, so the tree
    // stays where it is.
    child: Tooltip(
      message: error,
      child: Text(
        error,
        key: const Key('observation.error'),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    ),
  );
}

/// What stands in the place of the tree before there is one: the spinner while
/// a load runs, and otherwise the error of the last one.
class _WithoutDocument extends StatelessWidget {
  const _WithoutDocument(this.state);

  final ObservationPanelState state;

  @override
  Widget build(BuildContext context) {
    if (state.isLoading) {
      return const Center(
        key: Key('observation.loading'),
        child: CircularProgressIndicator(),
      );
    }
    return switch (state.error) {
      null => const SizedBox.shrink(),
      final String error => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Text(error, key: const Key('observation.error')),
        ),
      ),
    };
  }
}
