import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'observation_path.dart';

/// Shows an observation as a tree, and beside it what is selected.
///
/// A map and a list are branches, and anything else is a leaf that shows its
/// value. A node is known by its path, so the selection and the open branches
/// last when [document] is replaced. A place in a list is a position: when the
/// selected item leaves, the one that took its place is selected. A path that
/// leads nowhere any more is forgotten.
class ObservationTreeView extends StatefulWidget {
  /// Shows [document], with the namespaces as the children of the root.
  const ObservationTreeView({super.key, required this.document});

  /// The fragment of each namespace, as the host sent it.
  final Map<String, Object?> document;

  @override
  State<ObservationTreeView> createState() => _ObservationTreeViewState();
}

/// One line of the tree.
typedef _Node = ({String path, String name, Object? value, int depth});

class _ObservationTreeViewState extends State<ObservationTreeView> {
  String? _selected;
  final Set<String> _open = <String>{kDocumentPath};

  @override
  void didUpdateWidget(ObservationTreeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    bool leadsNowhere(String path) => valueAt(widget.document, path) == null;
    if (_selected case final String path when leadsNowhere(path)) {
      _selected = null;
    }
    _open.removeWhere(leadsNowhere);
  }

  void _toggle(String path) => setState(() {
    if (!_open.remove(path)) _open.add(path);
  });

  // Adds [node] to [nodes], and what is open beneath it.
  void _addVisible(_Node node, List<_Node> nodes) {
    nodes.add(node);
    if (!_open.contains(node.path)) return;
    for (final (String name, Object? value) in childrenOf(node.value)) {
      _addVisible((
        path: childPath(node.path, name),
        name: name,
        value: value,
        depth: node.depth + 1,
      ), nodes);
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<_Node> nodes = <_Node>[];
    _addVisible((
      path: kDocumentPath,
      name: 'document',
      value: widget.document,
      depth: 0,
    ), nodes);
    return Material(
      child: Row(
        children: <Widget>[
          Expanded(
            child: ListView.builder(
              itemCount: nodes.length,
              itemBuilder: (BuildContext context, int index) {
                final _Node node = nodes[index];
                return _Row(
                  key: Key('observation.node.${node.path}'),
                  node: node,
                  isOpen: _open.contains(node.path),
                  isSelected: node.path == _selected,
                  onToggle: () => _toggle(node.path),
                  onSelect: () => setState(() => _selected = node.path),
                );
              },
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: switch (_selected) {
              null => const Center(
                child: Text(
                  'Select a node to see its value.',
                  key: Key('observation.details.empty'),
                ),
              ),
              final String path => _Details(
                path: path,
                value: valueAt(widget.document, path)?.value,
              ),
            },
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.node,
    required this.isOpen,
    required this.isSelected,
    required this.onToggle,
    required this.onSelect,
  });

  final _Node node;
  final bool isOpen;
  final bool isSelected;
  final VoidCallback onToggle;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final ObservationError? error = errorAt(node.path, node.value);
    final Color errorColor = Theme.of(context).colorScheme.error;
    return ListTile(
      selected: isSelected,
      contentPadding: EdgeInsets.only(left: 12.0 + node.depth * 20, right: 12),
      leading: isBranch(node.value)
          ? IconButton(
              key: Key('observation.toggle.${node.path}'),
              icon: Icon(isOpen ? Icons.expand_more : Icons.chevron_right),
              onPressed: onToggle,
            )
          : const SizedBox(width: 48, child: Icon(Icons.circle, size: 8)),
      title: Row(
        children: <Widget>[
          if (error != null) ...<Widget>[
            Icon(Icons.error_outline, color: errorColor, size: 16),
            const SizedBox(width: 6),
          ],
          Expanded(child: Text(node.name, overflow: TextOverflow.ellipsis)),
        ],
      ),
      subtitle: error != null
          ? Text(_textOf(error), style: TextStyle(color: errorColor))
          : Text(
              isBranch(node.value) ? _countOf(node.value) : _json(node.value),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
      onTap: onSelect,
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({required this.path, required this.value});

  final String path;
  final Object? value;

  @override
  Widget build(BuildContext context) {
    final ObservationError? error = errorAt(path, value);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        SelectableText(path, key: const Key('observation.details.path')),
        const SizedBox(height: 8),
        SelectableText(
          switch (value) {
            _ when error != null => _textOf(error),
            _ when isBranch(value) => _countOf(value),
            // As it is, so that the lines of a stack trace stay lines.
            final String text => text,
            _ => _json(value),
          },
          key: const Key('observation.details.value'),
          style: error == null
              ? null
              : TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ],
    );
  }
}

String _textOf(ObservationError error) => '${error.message}\n${error.context}';

/// [value] on one line, so that the text `1`, the number 1 and null differ.
String _json(Object? value) => jsonEncode(value);

String _countOf(Object? branch) => switch (branch) {
  Map(length: 1) => '1 member',
  Map(:final int length) => '$length members',
  List(length: 1) => '1 item',
  List(:final int length) => '$length items',
  _ => '',
};
