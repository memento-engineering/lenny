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
/// A failure is shown in its place and costs nothing else. Which place that is
/// depends on how far the error reached:
///
/// - When one part of a component failed, that part is a member `error-<n>`
///   with a `message` and a `context` beside the others. Everything the
///   namespace has mounted stays, and the part is built again when what it
///   watches changes.
/// - When the whole component failed, the fragment is
///   `{"error": {"message": …, "context": …}}`, and the next read mounts the
///   component afresh, so a [State] in it starts over. That is so for an error
///   above the top [Node], for a [Node] with two children of one name, and for
///   an error that left the earlier reading standing, such as one of a
///   `didChangeDependencies`, for as long as that error comes back in the fresh
///   mount. The fragment of an earlier read is never returned in its place.
///
/// Every failure is logged with its stack trace, each time it happens. The
/// other namespaces keep what they have mounted.
///
/// No error of a perception leaves [read], and none reaches the zone.
final class ObservationTree {
  /// Mounts what each of [sources] gives, by namespace and in the order of the
  /// map.
  ///
  /// A source that throws is logged and has no document: every read shows its
  /// error in the place of its fragment, and it is not called again. [log] is
  /// given one message for each failure, and [now] gives the moment of each
  /// observation.
  ObservationTree({
    required Map<String, Component Function()> sources,
    required void Function(String message) log,
    DateTime Function() now = DateTime.now,
  }) : _log = log,
       _clock = ObservationClock(now) {
    sources.forEach((String namespace, Component Function() source) {
      _namespaces.add(namespace);
      try {
        _components[namespace] = source();
      } catch (error, stackTrace) {
        _logFailure(namespace, _describe(error, stackTrace));
        _sourceFailures[namespace] = _Failure.of(
          error,
          'building the perception of $namespace',
        );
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

  // Every namespace, in the order of the sources.
  final List<String> _namespaces = <String>[];

  // What each source gave, in the order of the sources.
  final Map<String, Component> _components = <String, Component>{};

  // The sources that threw and so have no component.
  final Map<String, _Failure> _sourceFailures = <String, _Failure>{};

  // The namespaces whose document kept its earlier reading, by a report since
  // the last read began.
  final Map<String, _Failure> _stale = <String, _Failure>{};

  // The namespaces with an error that no element held, from its report until a
  // fresh mount goes by without it.
  final Map<String, _Unheld> _unheld = <String, _Unheld>{};

  // The namespaces whose own data the last read returned.
  final Set<String> _shown = <String>{};

  bool _disposed = false;

  /// Makes one observation: the fragment of each namespace that shows
  /// something, in the order of the sources.
  ///
  /// A fragment is a map from the name of each child of the namespace's top
  /// [Node] to that child's value, in order. The name of the [Node] itself is
  /// not in it, and a top that is no [Node] reads as an empty map.
  ///
  /// A part that failed is a member `error-<n>` of the fragment. A namespace
  /// that failed whole has the fragment
  /// `{"error": {"message": …, "context": …}}`, which is equal from read to
  /// read while the same error lasts. So has one whose fragment JSON cannot
  /// hold, because it has a NaN or an infinity. That is no failure of the tree,
  /// so its component stays mounted.
  ///
  /// Left out is only a namespace that shows nothing. The maps are the
  /// caller's to change.
  ///
  /// Throws [StateError] after [dispose].
  Map<String, Map<String, Object?>> read() {
    if (_disposed) {
      throw StateError('ObservationTree.read() called after dispose().');
    }
    final Set<String> failedWhole = <String>{
      ..._stale.keys,
      ..._unheld.keys,
      for (final String namespace in _components.keys)
        if (_standInAtTop(_documents.painterOf(namespace).current) != null)
          namespace,
    };
    _stale.clear();
    _shown.clear();
    if (failedWhole.isNotEmpty) _documents.remount(failedWhole);
    _clock.tick();
    _binding.pump();

    return <String, Map<String, Object?>>{
      for (final String namespace in _namespaces)
        namespace: ?_fragmentOf(namespace),
    };
  }

  // What the last frame left to show for [namespace], or null for nothing.
  Map<String, Object?>? _fragmentOf(String namespace) {
    // Asked before the painter: it keeps its earlier reading after a failure
    // of this kind.
    final _Failure? failure =
        _sourceFailures[namespace] ?? _stale[namespace] ?? _lasting(namespace);
    if (failure != null) return failure.toFragment();

    final DataSnapshot? top = _documents.painterOf(namespace).current;
    if (top == null) return null;
    if (_standInAtTop(top) case final _Failure failure) {
      return failure.toFragment();
    }
    final Map<String, Object?> fragment = switch (top) {
      final NodeSnapshot node => node.toJson(),
      _ => <String, Object?>{},
    };
    try {
      // For its throw alone: a painter keeps a NaN, and JSON cannot hold it.
      jsonEncode(fragment);
    } catch (error, stackTrace) {
      _logFailure(namespace, _describe(error, stackTrace));
      return _Failure.of(error, _writing(namespace)).toFragment();
    }
    _shown.add(namespace);
    return fragment;
  }

  /// Projects what [namespace] has mounted into a diagnostics tree that starts
  /// at its first [Node].
  ///
  /// Each [Node] and [Sequence] is a [TreeNode], and each [Field] and
  /// [JsonData] is one property of the [TreeNode] around it. A [TreeNode.id]
  /// is that of the mounted element, so it is the same after the next read,
  /// and no two are the same in one tree.
  ///
  /// A part that failed is in it as the component it is, and not as its error.
  ///
  /// Null when the last [read] returned no data of [namespace], because it
  /// failed whole, JSON cannot hold its fragment or it shows nothing, and when
  /// it shows no [Node].
  TreeNode? project(String namespace) {
    if (!_shown.contains(namespace)) return null;
    return switch (_firstNode(_documentOf(namespace))) {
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
    _noteStale(details);
    final String? namespace = _namespaceOf(details);
    final String text = _describe(details, details.stack);
    if (namespace != null) {
      _logFailure(namespace, text);
    } else {
      _tryLog('observation tree: $text');
    }
  }

  // Keeps what [details] reports when it left a document at its earlier
  // reading. Does nothing for any other report.
  //
  // The first element of a report is where the error was caught. It is the
  // document itself when a paint was refused. It is an element beneath one, and
  // the context is not that of a build, when no element held the error: nothing
  // was put in its place then. An error of a dispose names an element that is
  // not mounted any more.
  void _noteStale(TreeErrorDetails details) {
    final String? first = details.elements.firstOrNull;
    if (first == null || details.context == 'building $first') return;
    final String id = first.substring(first.lastIndexOf('#') + 1);
    _visitDocuments((String namespace, Element document) {
      final String? place = _placeOf(id, document);
      if (place == null) return;
      final bool refusedPaint = place.isEmpty;
      final _Failure failure = _Failure.of(
        details.exception,
        refusedPaint ? _writing(namespace) : _withoutId('building $first'),
      );
      // The first is the cause of any that follow it.
      _stale.putIfAbsent(namespace, () => failure);
      if (refusedPaint) return;
      final _Unheld unheld = _unheld[namespace] ??= _Unheld(
        _failedParts(document),
      );
      unheld.failures[place] = failure;
    });
  }

  // How an error of [namespace] that no element held is shown after a fresh
  // mount in which it came back. Null when none did.
  //
  // In a mount such an error is held by an element above the place it came
  // from, as any error is, and a stand-in is put beneath that one. So the error
  // lasts while a stand-in that was not there before it is above its place.
  // Left as a failed part it would stay when its cause is over: the element
  // that holds it need not watch what the failed one did.
  _Failure? _lasting(String namespace) {
    final _Unheld? unheld = _unheld[namespace];
    if (unheld == null) return null;
    final List<_FailedPart> parts = _failedParts(_documentOf(namespace)!);
    unheld.before.forEach(parts.remove);
    _Failure? lasting;
    unheld.failures.removeWhere((String place, _Failure failure) {
      for (final _FailedPart part in parts) {
        if (!place.startsWith('${part.holder}/')) continue;
        // The first report says best where it came from.
        lasting ??= part.message == failure.message
            ? failure
            : _Failure(part.message, part.context);
        return false;
      }
      return true;
    });
    if (unheld.failures.isEmpty) _unheld.remove(namespace);
    return lasting;
  }

  // The types from [element] down to the element [id], without that of
  // [element]: another mount of the same component has the same ones. Empty for
  // [element] itself, and null when [id] is not in it.
  static String? _placeOf(String id, Element element, [String place = '']) {
    if (element.elementId == id) return place;
    String? found;
    element.visitChildren((Element child) {
      found ??= _placeOf(id, child, '$place/${child.component.runtimeType}');
    });
    return found;
  }

  // Every stand-in that is mounted beneath [document], in order.
  static List<_FailedPart> _failedParts(Element document) {
    final List<_FailedPart> parts = <_FailedPart>[];
    void visit(Element element, String place) {
      element.visitChildren((Element child) {
        switch (child.component) {
          case Node(
                :final String name,
                children: [
                  Field(name: 'message', value: final String message),
                  Field(name: 'context', value: final String context),
                ],
              )
              when _standInName.hasMatch(name):
            parts.add((
              holder: place,
              message: message,
              context: _withoutId(context),
            ));
          case final Component component:
            visit(child, '$place/${component.runtimeType}');
        }
      });
    }

    visit(document, '');
    return parts;
  }

  static String _writing(String namespace) =>
      'writing the fragment of $namespace';

  // [context] without the id of the element it ends in, which is another one
  // after each fresh mount.
  static String _withoutId(String context) {
    final int mark = context.lastIndexOf('#');
    return mark < 0 ? context : context.substring(0, mark);
  }

  static final RegExp _standInName = RegExp(r'^error-\d+$');

  // What the stand-in of the tree says that is all of a document whose top is
  // [top]. Null when [top] is data.
  static _Failure? _standInAtTop(DataSnapshot? top) {
    if (top is! NodeSnapshot || !_standInName.hasMatch(top.name)) return null;
    return switch (top.toJson()) {
      {'message': final String message, 'context': final String context} =>
        _Failure(message, _withoutId(context)),
      _ => null,
    };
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
    String? namespace;
    _visitDocuments((String candidate, Element document) {
      if (namespace == null && _holds(document, ids)) namespace = candidate;
    });
    return namespace;
  }

  // Whether [element], or one beneath it, has one of [ids].
  static bool _holds(Element element, Set<String> ids) {
    if (ids.contains(element.elementId)) return true;
    bool found = false;
    element.visitChildren((Element child) {
      found = found || _holds(child, ids);
    });
    return found;
  }

  // The element of the document of [namespace], or null when it has none.
  Element? _documentOf(String namespace) {
    Element? found;
    _visitDocuments((String candidate, Element document) {
      if (candidate == namespace) found = document;
    });
    return found;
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

  static Element? _firstNode(Element? element) {
    if (element == null || element.component is Node) return element;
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

/// What a reader is shown of a namespace that failed whole.
final class _Failure {
  const _Failure(this.message, this.context);

  /// The first line of the text of [error], or its type when that line is
  /// empty or [error] throws when it is asked for its text.
  factory _Failure.of(Object error, String context) {
    String message;
    try {
      message = const LineSplitter().convert('$error').firstOrNull ?? '';
    } catch (_) {
      message = '';
    }
    return _Failure(
      message.isEmpty ? '${error.runtimeType}' : message,
      context,
    );
  }

  final String message;
  final String context;

  /// A new map at each call: a fragment is the caller's to change.
  Map<String, Object?> toFragment() => <String, Object?>{
    'error': <String, Object?>{'message': message, 'context': context},
  };
}

/// A stand-in that is mounted: the place of the element that holds it, and what
/// it says, without the id of an element.
typedef _FailedPart = ({String holder, String message, String context});

/// The errors of one namespace that no element held.
final class _Unheld {
  _Unheld(this.before);

  /// The parts that had failed when the first of them was reported. They are
  /// none of its doing.
  final List<_FailedPart> before;

  /// The last error of each place it came from.
  final Map<String, _Failure> failures = <String, _Failure>{};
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
