library;

import 'dart:convert';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:meta/meta.dart';

/// The moment of one observation, as an [ObservationClock] gives it.
///
/// A perception that shows a value which depends on the moment of the read
/// watches it with `context.watch<ObservationTime>()`, and is then built once
/// for each observation.
@immutable
final class ObservationTime {
  /// The observation [number], made at [moment].
  const ObservationTime({required this.number, required this.moment});

  /// Which observation this is. 0 while the tree mounts, 1 in the first read.
  final int number;

  /// When the observation began, by the clock of the host.
  final DateTime moment;

  @override
  bool operator ==(Object other) =>
      other is ObservationTime &&
      other.number == number &&
      other.moment == moment;

  @override
  int get hashCode => Object.hash(number, moment);

  @override
  String toString() => 'ObservationTime($number, $moment)';
}

/// Counts the observations of one [ObservationTree] and tells the components
/// that watch [ObservationTime] that another one began.
final class ObservationClock extends StateNotifier<ObservationTime> {
  /// Starts at observation 0 and takes each moment from [now].
  ObservationClock(DateTime Function() now)
    : _now = now,
      super(ObservationTime(number: 0, moment: now()));

  final DateTime Function() _now;

  /// Begins the next observation.
  void tick() =>
      state = ObservationTime(number: state.number + 1, moment: _now());
}

/// Hands each error the tree reports to one function. The default owner hands
/// it to the current zone, which is the zone of the app under test.
final class LeonardBuildOwner extends BuildOwner {
  /// Reports to [onReport].
  LeonardBuildOwner(void Function(TreeErrorDetails details) onReport)
    : _onReport = onReport;

  final void Function(TreeErrorDetails details) _onReport;

  @override
  void reportError(TreeErrorDetails details) => _onReport(details);
}

/// Keeps the perceptions of a host mounted in one tree, and reads each into
/// the fragment the host sends.
///
/// Each namespace has a [Document] of its own. Its source is called once, when
/// this is made, and the component it gave stays mounted until [dispose]: its
/// elements and every [State] in it last from one read to the next, and a read
/// builds only what changed and what watches [ObservationTime].
///
/// A failure costs one namespace. When anything in a namespace's component
/// throws, at whatever depth, or when its data cannot be shown, such as a
/// [Node] with two children of one name, the read leaves the whole namespace
/// out and the error is logged. Neither the stand-in the tree puts where a
/// build failed nor the fragment of an earlier read is ever returned for it.
/// The next read mounts the component of that namespace afresh, so a [State]
/// in it starts over, and a failure that lasts is logged at every read. The
/// other namespaces keep what they have mounted.
///
/// No error of a perception leaves [read], and none reaches the zone.
final class ObservationTree {
  /// Mounts what each of [sources] gives, by namespace and in the order of the
  /// map.
  ///
  /// A source that throws is logged and has no document: its namespace is in
  /// no read, and it is not called again. [log] is given one message for each
  /// failure, and [now] gives the moment of each observation.
  ObservationTree({
    required Map<String, Component Function()> sources,
    required void Function(String message) log,
    DateTime Function() now = DateTime.now,
  }) : _log = log,
       _clock = ObservationClock(now) {
    sources.forEach((String namespace, Component Function() source) {
      try {
        _components[namespace] = source();
      } catch (error, stackTrace) {
        _logFailure(namespace, _describe(error, stackTrace));
      }
    });
    // In its field before the mount: _report reads it during that call.
    _binding = TreeBinding(owner: LeonardBuildOwner(_report));
    _binding.attachRoot(
      StateNotifierProvider<ObservationClock, ObservationTime>.value(
        value: _clock,
        child: _Documents(this),
      ),
    );
  }

  final void Function(String message) _log;
  final ObservationClock _clock;
  late final TreeBinding _binding;

  // The state of the one _Documents, which hands itself in when it mounts.
  late final _DocumentsState _documents;

  // What each source gave, in the order of the sources.
  final Map<String, Component> _components = <String, Component>{};

  // The namespaces a report named since the last read began.
  final Set<String> _failed = <String>{};

  // The namespaces the last read returned.
  final Set<String> _shown = <String>{};

  bool _disposed = false;

  /// Makes one observation: the fragment of each namespace that shows
  /// something, in the order of the sources.
  ///
  /// A fragment is a map from the name of each child of the namespace's top
  /// [Node] to that child's value, in order. The name of the [Node] itself is
  /// not in it, and a top that is no [Node] reads as an empty map.
  ///
  /// Left out are a namespace that failed, one that shows nothing, and one
  /// whose fragment JSON cannot hold, because it has a NaN or an infinity. The
  /// first and the last are logged. The last is no failure of the tree: its
  /// component stays mounted.
  ///
  /// Throws [StateError] after [dispose].
  Map<String, Map<String, Object?>> read() {
    if (_disposed) {
      throw StateError('ObservationTree.read() called after dispose().');
    }
    final Set<String> failedBefore = _failed.toSet();
    _failed.clear();
    _shown.clear();
    if (failedBefore.isNotEmpty) _documents.remount(failedBefore);
    _clock.tick();
    _binding.pump();

    final Map<String, Map<String, Object?>> fragments =
        <String, Map<String, Object?>>{};
    for (final String namespace in _components.keys) {
      if (_failed.contains(namespace)) continue;
      final DataSnapshot? top = _documents.painterOf(namespace).current;
      if (top == null) continue;
      final Map<String, Object?> fragment = switch (top) {
        final NodeSnapshot node => node.toJson(),
        _ => <String, Object?>{},
      };
      try {
        // For its throw alone: a painter keeps a NaN, and JSON cannot hold it.
        jsonEncode(fragment);
      } catch (error, stackTrace) {
        _logFailure(namespace, _describe(error, stackTrace));
        continue;
      }
      fragments[namespace] = fragment;
      _shown.add(namespace);
    }
    return fragments;
  }

  /// Projects what [namespace] has mounted into a diagnostics tree that starts
  /// at its first [Node].
  ///
  /// Each [Node] and [Sequence] is a [TreeNode], and each [Field] and
  /// [JsonData] is one property of the [TreeNode] around it. A [TreeNode.id]
  /// is that of the mounted element, so it is the same after the next read,
  /// and no two are the same in one tree.
  ///
  /// Null when the last [read] left [namespace] out, for whatever reason, and
  /// when it shows no [Node].
  TreeNode? project(String namespace) {
    if (!_shown.contains(namespace)) return null;
    Element? node;
    _visitDocuments((String found, Element document) {
      if (found == namespace) node = _firstNode(document);
    });
    return switch (node) {
      final Element node => _treeNode(node, 'Node'),
      null => null,
    };
  }

  /// Takes the tree down, which disposes every [State] in it. A second call
  /// does nothing.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _shown.clear();
    _binding.dispose();
    _clock.dispose();
  }

  // --- Failures ---

  // Takes every report of the tree. It never throws: what it threw would leave
  // the frame that is running.
  void _report(TreeErrorDetails details) {
    final String? namespace = _namespaceOf(details);
    if (namespace != null) _failed.add(namespace);
    final String text = _describe(details, details.stack);
    if (namespace != null) {
      _logFailure(namespace, text);
    } else {
      _tryLog('observation tree: $text');
    }
  }

  void _logFailure(String namespace, String text) =>
      _tryLog('perception of $namespace failed: $text');

  void _tryLog(String message) {
    try {
      _log(message);
    } catch (_) {
      // A log that fails must not cost an observation.
    }
  }

  // The text of [error] with its stack trace. The text of a report holds the
  // trace already. An exception that throws when it is asked for its text is
  // named by its type.
  static String _describe(Object error, StackTrace? stackTrace) {
    try {
      return error is TreeErrorDetails ? '$error' : '$error\n$stackTrace';
    } catch (_) {
      final Object named = error is TreeErrorDetails ? error.exception : error;
      return '${named.runtimeType}\n$stackTrace';
    }
  }

  // The namespace whose document, or an element beneath it, [details] names.
  // Null when it names none that is mounted.
  String? _namespaceOf(TreeErrorDetails details) {
    final Set<String> ids = <String>{
      for (final String element in details.elements)
        element.substring(element.lastIndexOf('#') + 1),
    };
    if (ids.isEmpty) return null;
    bool holdsOne(Element element) {
      if (ids.contains(element.elementId)) return true;
      bool found = false;
      element.visitChildren((Element child) {
        found = found || holdsOne(child);
      });
      return found;
    }

    String? namespace;
    _visitDocuments((String candidate, Element document) {
      if (namespace == null && holdsOne(document)) namespace = candidate;
    });
    return namespace;
  }

  // Calls [visitor] with the element of each namespace's document, in order.
  void _visitDocuments(
    void Function(String namespace, Element document) visitor,
  ) {
    void visit(Element element) {
      final Component component = element.component;
      if (component is Document) {
        if (component.key case ValueKey<(String, int)>(:final value)) {
          visitor(value.$1, element);
          return;
        }
      }
      element.visitChildren(visit);
    }

    final Element? root = _binding.rootElement;
    if (root != null) visit(root);
  }

  // --- The diagnostics projection ---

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

/// The documents of a tree, one for each namespace.
final class _Documents extends StatefulComponent {
  const _Documents(this.tree);

  final ObservationTree tree;

  @override
  State<_Documents> createState() => _DocumentsState();
}

final class _DocumentsState extends State<_Documents> {
  // In the order of the sources. One that is replaced keeps its place.
  final Map<String, _Mounted> _mounted = <String, _Mounted>{};

  @override
  void initState() {
    super.initState();
    component.tree._documents = this;
    component.tree._components.forEach((String namespace, Component source) {
      _mounted[namespace] = _Mounted(namespace, 1, source);
    });
  }

  ChangePainter painterOf(String namespace) => _mounted[namespace]!.painter;

  /// Gives each of [namespaces] a fresh document in the next frame. The others
  /// keep the instance they have, so nothing of theirs is built.
  void remount(Set<String> namespaces) => setState(() {
    for (final String namespace in namespaces) {
      _mounted[namespace] = _Mounted(
        namespace,
        _mounted[namespace]!.count + 1,
        component.tree._components[namespace]!,
      );
    }
  });

  @override
  Component build(BuildContext context) => Fragment(
    children: <Component>[
      for (final _Mounted mounted in _mounted.values) mounted.document,
    ],
  );
}

/// The document a namespace has now, the [count]th since the tree was made,
/// and what paints it.
final class _Mounted {
  factory _Mounted(String namespace, int count, Component source) {
    final ChangePainter painter = ChangePainter();
    return _Mounted._(
      count,
      painter,
      Document(
        key: ValueKey<(String, int)>((namespace, count)),
        painter: painter,
        child: _Perception(source),
      ),
    );
  }

  _Mounted._(this.count, this.painter, this.document);

  final int count;
  final ChangePainter painter;
  final Document document;
}

/// Stands between a document and what an extension gave, to hold an error. A
/// [Document] and a [Node] hold none, so an error of the top component's hooks
/// would rise past the document and cost every namespace its place.
final class _Perception extends StatelessComponent {
  const _Perception(this.source);

  final Component source;

  @override
  Component build(BuildContext context) => source;
}
