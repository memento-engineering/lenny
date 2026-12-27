library;

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';

/// Reads a perception [Component] into plain data: an observation fragment
/// with [read], or a diagnostics tree with [project].
///
/// Each call mounts the component, builds it synchronously, takes the result
/// and takes the tree down again. Nothing stays mounted after a call, also
/// when the call throws, so one reader serves any number of components one
/// after the other.
///
/// Both methods throw what the build throws. Two errors come from the data
/// itself:
///
/// * [ArgumentError] when the tree holds a value JSON cannot hold, such as a
///   [DateTime], a [Set] or a map with a key that is not a string, and when a
///   [Field] is given a list or a map, which belongs in a [JsonData].
/// * [StateError] when a [Node] has two children of one name.
final class PerceptionReader {
  // One binding for the reader's whole life, so element ids never repeat.
  final TreeBinding _binding = TreeBinding(owner: _ThrowingBuildOwner());

  /// Reads [component] into the fragment a host sends: a map from the name of
  /// each child of its [Node] to that child's value, in order.
  ///
  /// The name of the [Node] itself is not in the map. A component that shows
  /// no [Node] at its top reads as an empty map.
  Map<String, Object?> read(Component component) => _mounted(
    component,
    (ChangePainter painter) => switch (painter.current) {
      final NodeSnapshot node => node.toJson(),
      _ => <String, Object?>{},
    },
  );

  /// Projects [component] into a diagnostics tree that starts at its first
  /// [Node].
  ///
  /// Each [Node] and [Sequence] is a [TreeNode], and each [Field] and
  /// [JsonData] is one property of the [TreeNode] around it. No two nodes this
  /// reader projects share a [TreeNode.id].
  ///
  /// Throws [ArgumentError] when [component] shows no [Node].
  TreeNode project(Component component) => _mounted(component, (_) {
    final Element? node = _firstNode(_binding.rootElement!);
    if (node == null) {
      throw ArgumentError.value(component, 'component', 'must show a Node');
    }
    return _treeNode(node, 'Node');
  });

  /// Releases the reader. It cannot read afterwards.
  void dispose() => _binding.dispose();

  T _mounted<T>(Component component, T Function(ChangePainter painter) take) {
    final ChangePainter painter = ChangePainter();
    try {
      _binding.attachRoot(Document(painter: painter, child: component));
      return take(painter);
    } finally {
      // A root that cannot mount leaves nothing attached and this does
      // nothing; after any other error the tree is still mounted.
      _binding.detachRoot();
    }
  }

  static Element? _firstNode(Element element) {
    if (element.component is Node) return element;
    Element? found;
    element.visitChildren((Element child) => found ??= _firstNode(child));
    return found;
  }

  static TreeNode _treeNode(Element element, String componentType) {
    final List<DiagnosticsProperty> properties = <DiagnosticsProperty>[];
    final List<TreeNode> children = <TreeNode>[];

    void visit(Element child) {
      switch (child.component) {
        case Node():
          children.add(_treeNode(child, 'Node'));
        case Sequence():
          children.add(_treeNode(child, 'Sequence'));
        case Field(:final String name, :final Object? value):
          properties.add(_property(name, value));
        case JsonData(:final String name, :final Object? value):
          properties.add(_property(name, value));
        default:
          child.visitChildren(visit);
      }
    }

    element.visitChildren(visit);
    return TreeNode(
      componentType: componentType,
      id: element.elementId,
      key: element.component.key?.toString(),
      properties: properties,
      children: children,
    );
  }

  static DiagnosticsProperty _property(String name, Object? value) {
    const DiagnosticsLevel level = DiagnosticsLevel.info;
    return switch (value) {
      final String value => DiagnosticsProperty.string(
        name: name,
        level: level,
        value: value,
      ),
      final int value => DiagnosticsProperty.int(
        name: name,
        level: level,
        value: value,
      ),
      final double value => DiagnosticsProperty.double(
        name: name,
        level: level,
        value: value,
      ),
      final bool value => DiagnosticsProperty.flag(
        name: name,
        level: level,
        value: value,
      ),
      final Enum value => DiagnosticsProperty.enumValue(
        name: name,
        level: level,
        value: value.name,
        enumType: value.runtimeType.toString(),
      ),
      _ => DiagnosticsProperty.object(
        name: name,
        level: level,
        properties: <DiagnosticsProperty>[
          DiagnosticsProperty.string(
            name: 'value',
            level: level,
            value: value.toString(),
          ),
        ],
      ),
    };
  }
}

/// Throws each error the tree reports, so the first one leaves the call that
/// was running. The default owner hands it to the current zone, which is the
/// zone of the app under test.
final class _ThrowingBuildOwner extends BuildOwner {
  @override
  void reportError(TreeErrorDetails details) {
    Error.throwWithStackTrace(
      details.exception,
      details.stack ?? StackTrace.current,
    );
  }
}
