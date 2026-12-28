library;

import 'dart:convert';
import 'dart:math';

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

/// What [ObservationTree.observe] answers one reader.
final class ObservationReply {
  ObservationReply._({
    required this.revision,
    required this.document,
    this.base,
    this.changes,
  });

  /// Names this observation. A reader sends it back as `since`.
  final String revision;

  /// The whole observation, as [ObservationTree.read] gives it. It is here also
  /// when only [changes] are sent.
  final Map<String, Map<String, Object?>> document;

  /// The revision [changes] start from, which is the one the reader named. Null
  /// when it named none, and when the tree does not hold that one.
  final String? base;

  /// The JSON Patch (RFC 6902) that turns the document of [base] into
  /// [document]. Empty when nothing changed, and null when [base] is null.
  final List<Map<String, Object?>>? changes;

  /// What a host sends: `revision`, `base` and `changes` when there is a
  /// [base], and `revision` and `document` otherwise.
  Map<String, Object?> toJson() => base == null
      ? <String, Object?>{'revision': revision, 'document': document}
      : <String, Object?>{
          'revision': revision,
          'base': base,
          'changes': changes,
        };
}

/// Keeps the perceptions of a host mounted in one tree, and reads each into
/// the fragment the host sends.
///
/// Each namespace has a [Document] of its own. Its source is called once, when
/// this is made, and the component it gave stays mounted until [dispose]: its
/// elements and every [State] in it last from one read to the next, and a read
/// builds only what changed and what watches [ObservationTime].
///
/// Nothing is built between two reads. A change marks what it concerns, and the
/// next read builds that once, however often it changed. So a failure that
/// starts after one read and is over by the next is never built: it is neither
/// shown nor logged, and every [State] in its namespace stays.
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
///
/// Each observation has a revision, `<word>-<n>`. The word is random and made
/// with the tree, so no tree takes the revision of another for its own, and
/// `n` counts up from 1. An observation in which nothing changed has the
/// revision of the one before. The tree holds eight revisions, and drops the
/// one that went unused for longest: one is used when it is made and when a
/// reader names it in [observe]. The tree knows no reader. Each reader says
/// which revision it holds.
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
    // Nobody reads a frame between two observations. Each pumps its own.
    _binding.framesEnabled = false;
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
  // the last read began, and those in which such an error came back.
  final Map<String, _Failure> _stale = <String, _Failure>{};

  // The errors of each namespace that no element held, from the report until a
  // read finds the place it came from without it.
  final Map<String, List<_Unheld>> _unheld = <String, List<_Unheld>>{};

  // What the elements that hold an error reported since the last read began, by
  // the id of the element.
  final Map<String, _Failure> _held = <String, _Failure>{};

  // The namespaces whose own data the last read returned.
  final Set<String> _shown = <String>{};

  // How many revisions the history holds.
  static const int _capacity = 8;

  // The first part of every revision of this tree.
  final String _word = _randomWord();

  // What each revision that is held showed, by namespace. A namespace that
  // showed nothing is not in it. The one that went unused for longest is first.
  final Map<String, Map<String, _Observed>> _history =
      <String, Map<String, _Observed>>{};

  // The newest revision, which the history always holds, and how many were
  // made. Null and 0 before the first.
  String? _newest;
  int _made = 0;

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
  /// This is the document of [observe], and makes a revision when that does.
  ///
  /// Throws [StateError] after [dispose].
  Map<String, Map<String, Object?>> read() => observe().document;

  /// Makes one observation as [read] does, for a reader that holds the revision
  /// [since], or none.
  ///
  /// When the tree holds [since], the reply has the changes from there. When it
  /// does not, the reply is whole. That is no error: the reader goes on from
  /// the revision of the reply.
  ///
  /// A namespace that comes, goes, fails or recovers is written whole in the
  /// changes, as a `remove`, an `add` or both. What a patch cannot carry, such
  /// as a new order of the members of a [Node], is no change.
  ///
  /// The maps and lists of a reply are the caller's to change.
  ///
  /// Throws [StateError] after [dispose].
  ObservationReply observe({String? since}) {
    if (_disposed) {
      throw StateError('An ObservationTree was read after dispose().');
    }
    // Before the read, so that the read cannot drop the one it starts from.
    final Map<String, _Observed>? base = _history.remove(since);
    if (since != null && base != null) _history[since] = base;

    final Map<String, _Observed> observed = <String, _Observed>{};
    final Map<String, Map<String, Object?>> document = _readInto(observed);
    final String revision = _record(observed);
    return ObservationReply._(
      revision: revision,
      document: document,
      base: base == null ? null : since,
      changes: base == null ? null : _patch(base, _history[revision]!),
    );
  }

  // Runs one frame and gives the fragment of each namespace that shows
  // something. Puts what each showed in [observed].
  Map<String, Map<String, Object?>> _readInto(Map<String, _Observed> observed) {
    final Set<String> failedWhole = <String>{
      ..._stale.keys,
      for (final String namespace in _components.keys)
        if (_standInAtTop(_documents.painterOf(namespace).current) != null)
          namespace,
    };
    _stale.clear();
    _held.clear();
    _shown.clear();
    if (failedWhole.isNotEmpty) _documents.remount(failedWhole);
    _clock.tick();
    _binding.pump();

    return <String, Map<String, Object?>>{
      for (final String namespace in _namespaces)
        namespace: ?_fragmentOf(namespace, observed),
    };
  }

  // The fragment of what the last frame left to show for [namespace], or null
  // for nothing. Puts what it was made from in [observed].
  Map<String, Object?>? _fragmentOf(
    String namespace,
    Map<String, _Observed> observed,
  ) {
    // Asked before the painter: it keeps its earlier reading after a failure
    // of this kind.
    final _Failure? failure =
        _sourceFailures[namespace] ?? _stale[namespace] ?? _lasting(namespace);
    if (failure != null) return (observed[namespace] = failure).toFragment();

    final DataSnapshot? top = _documents.painterOf(namespace).current;
    if (top == null) return null;
    if (_standInAtTop(top) case final _Failure failure) {
      return (observed[namespace] = failure).toFragment();
    }
    final _Reading reading = _Reading(top);
    final Map<String, Object?> fragment = reading.toFragment();
    try {
      // For its throw alone: a painter keeps a NaN, and JSON cannot hold it.
      jsonEncode(fragment);
    } catch (error, stackTrace) {
      _logFailure(namespace, _describe(error, stackTrace));
      final _Failure failure = _Failure.of(error, _writing(namespace));
      return (observed[namespace] = failure).toFragment();
    }
    _shown.add(namespace);
    observed[namespace] = reading;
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
    _history.clear();
    _newest = null;
    _binding.dispose();
    _clock.dispose();
  }

  // --- Revisions ---

  // The revision of an observation that showed [observed]: the newest one when
  // a patch from there has no operation, and a new one otherwise.
  String _record(Map<String, _Observed> observed) {
    if (_newest case final String newest
        when _patch(_history[newest]!, observed).isEmpty) {
      return newest;
    }
    final String revision = _newest = '$_word-${++_made}';
    _history[revision] = observed;
    if (_history.length > _capacity) _history.remove(_history.keys.first);
    return revision;
  }

  // The JSON Patch from the document of [before] to that of [after], by
  // namespace in the order of the sources.
  List<Map<String, Object?>> _patch(
    Map<String, _Observed> before,
    Map<String, _Observed> after,
  ) => <Map<String, Object?>>[
    for (final String namespace in _namespaces)
      ..._changesAt(
        // The tilde first: the other way round would escape that of a `~1`.
        '/${namespace.replaceAll('~', '~0').replaceAll('/', '~1')}',
        before[namespace],
        after[namespace],
      ),
  ];

  // The operations for one namespace, whose fragment stands at [root].
  static List<Map<String, Object?>> _changesAt(
    String root,
    _Observed? before,
    _Observed? after,
  ) {
    // Both show nothing, or the same failure.
    if (before == after) return const <Map<String, Object?>>[];
    if (before is _Reading && after is _Reading) {
      final bool wasNode = before.top is NodeSnapshot;
      final bool isNode = after.top is NodeSnapshot;
      // Both are the empty fragment, whatever they hold.
      if (!wasNode && !isNode) return const <Map<String, Object?>>[];
      if (wasNode && isNode) {
        final DocumentChanges changes = DocumentChanges.between(
          before.top,
          after.top,
        );
        // An entry with no parent is about the top itself.
        if (changes.entries.every((DataChange e) => e.parentId != null)) {
          return <Map<String, Object?>>[
            for (final Map<String, Object?> operation
                in const JsonPatchFormatter().encode(changes))
              operation.map(
                (String member, Object? value) => MapEntry<String, Object?>(
                  member,
                  member == 'path' || member == 'from'
                      ? _underRoot(root, value! as String)
                      : value,
                ),
              ),
          ];
        }
      }
    }
    return <Map<String, Object?>>[
      if (before != null) <String, Object?>{'op': 'remove', 'path': root},
      if (after != null)
        <String, Object?>{
          'op': 'add',
          'path': root,
          'value': after.toFragment(),
        },
    ];
  }

  // [pointer] with [root] in place of its first part, which is the name of the
  // top [Node]. That name can be empty.
  static String _underRoot(String root, String pointer) =>
      '$root${pointer.substring(pointer.indexOf('/', 1))}';

  static String _randomWord() {
    const String letters = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final Random random = Random.secure();
    return <String>[
      for (int i = 0; i < 8; i++) letters[random.nextInt(letters.length)],
    ].join();
  }

  // --- Failures ---

  // Takes every report of the tree. It never throws: what it threw would leave
  // the frame that is running.
  void _report(TreeErrorDetails details) {
    _note(details);
    final String? namespace = _namespaceOf(details);
    final String text = _describe(details, details.stack);
    if (namespace != null) {
      _logFailure(namespace, text);
    } else {
      _tryLog('observation tree: $text');
    }
  }

  // Keeps what [details] reports when it left a document at its earlier
  // reading, and what an element reports that holds an error. Does nothing for
  // any other report.
  //
  // The first element of a report is where the error was caught. It is the
  // document itself when a paint was refused. It is an element beneath one, and
  // the context is not that of a build, when no element held the error: nothing
  // was put in its place then. An error of a dispose names an element that is
  // not mounted any more.
  void _note(TreeErrorDetails details) {
    final String? first = details.elements.firstOrNull;
    if (first == null) return;
    final String id = first.substring(first.lastIndexOf('#') + 1);
    if (details.context == 'building $first') {
      _held[id] = _Failure.of(details.exception, _withoutId('building $first'));
      return;
    }
    _visitDocuments((String namespace, Element document) {
      final List<Element>? way = _wayTo(id, document);
      if (way == null) return;
      final bool refusedPaint = way.length == 1;
      final _Failure failure = _Failure.of(
        details.exception,
        refusedPaint ? _writing(namespace) : _withoutId('building $first'),
      );
      // The first is the cause of any that follow it.
      _stale.putIfAbsent(namespace, () => failure);
      if (refusedPaint) return;
      (_unheld[namespace] ??= <_Unheld>[])
        ..removeWhere((_Unheld unheld) => unheld.isAt(way.last, document))
        ..add(_Unheld(way, failure));
    });
  }

  // How an error of [namespace] that no element held is shown after a fresh
  // mount in which it came back. Null when none did.
  //
  // In a mount such an error is held by the nearest element above its place
  // that holds errors, as any error is, and a stand-in is put beneath that one.
  // Left as a failed part it would stay when its cause is over: the element
  // that holds it need not watch what the failed one did.
  //
  // A stand-in further up is that of another failure, and is left as the failed
  // part it is. It hides the place, so whether the error is over is not known
  // before that part is back.
  //
  // A stand-in that the nearest one holds is taken for the error, although it
  // may be that of another failure which began in the read in which the error
  // ended: one of the holder's own build, or of a second part beneath it.
  // Neither a stand-in nor its report says which part failed. The namespace is
  // then an error, and mounted afresh at every read, for as long as that other
  // failure lasts.
  _Failure? _lasting(String namespace) {
    final List<_Unheld>? unheld = _unheld[namespace];
    if (unheld == null) return null;
    final Element document = _documentOf(namespace)!;
    _Failure? lasting;
    unheld.removeWhere((_Unheld error) {
      // Not the end of the place: what fails beneath the part is not the part.
      final Iterable<Element> above = error
          .wayIn(document)
          .take(error.place.length);
      for (final (int depth, Element element) in above.indexed) {
        final _Failure? failure = _standInBeneath(element);
        if (failure == null) continue;
        if (depth >= error.holder) {
          // The first report says best where it came from.
          lasting ??= failure.message == error.failure.message
              ? error.failure
              : failure;
        }
        return false;
      }
      return true;
    });
    if (unheld.isEmpty) _unheld.remove(namespace);
    if (lasting case final _Failure failure) _stale[namespace] = failure;
    return lasting;
  }

  // The elements from [element] down to the one with [id], both included. Null
  // when neither [element] nor one beneath it has [id].
  static List<Element>? _wayTo(String id, Element element) {
    if (element.elementId == id) return <Element>[element];
    List<Element>? rest;
    element.visitChildren((Element child) => rest ??= _wayTo(id, child));
    if (rest case final List<Element> rest) return <Element>[element, ...rest];
    return null;
  }

  // What the stand-in says that [element] holds. Null when it holds none.
  _Failure? _standInBeneath(Element element) {
    _Failure? found;
    element.visitChildren((Element child) {
      if (child.component case Node(
        :final String name,
        children: [
          Field(name: 'message', value: final String message),
          Field(name: 'context', value: final String context),
        ],
      ) when _standInName.hasMatch(name)) {
        // Its report has the text as it was thrown. The stand-in may not.
        found =
            _held[element.elementId] ?? _Failure(message, _withoutId(context));
      }
    });
    return found;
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

/// What a namespace showed in one observation. One that showed nothing has
/// none.
@immutable
sealed class _Observed {
  const _Observed();

  /// The fragment that is sent for it. A new map at each call: a fragment is
  /// the caller's to change.
  Map<String, Object?> toFragment();
}

/// The data of a namespace that did not fail whole.
final class _Reading extends _Observed {
  const _Reading(this.top);

  final DataSnapshot top;

  @override
  Map<String, Object?> toFragment() => switch (top) {
    final NodeSnapshot node => node.toJson(),
    _ => <String, Object?>{},
  };
}

/// What a reader is shown of a namespace that failed whole.
final class _Failure extends _Observed {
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

  @override
  Map<String, Object?> toFragment() => <String, Object?>{
    'error': <String, Object?>{'message': message, 'context': context},
  };

  @override
  bool operator ==(Object other) =>
      other is _Failure && other.message == message && other.context == context;

  @override
  int get hashCode => Object.hash(message, context);
}

/// The step from an element to one of its children. It finds the same part again
/// in another mount of the same component, and tells it from others of its type.
final class _Step {
  const _Step._(this._type, this._keys, this._at);

  factory _Step(Element parent, Element child) {
    final Type type = child.component.runtimeType;
    final List<Element> alike = _childrenOf(parent, type);
    return _Step._(type, <Key?>[
      for (final Element element in alike) element.component.key,
    ], alike.indexWhere((Element element) => identical(element, child)));
  }

  final Type _type;

  // The key of each child of that type, in order, and which of them it is.
  final List<Key?> _keys;
  final int _at;

  /// The child of [parent] this leads to, or null when there is none.
  ///
  /// A part with a key is known by it, also after it moved among the children
  /// of its parent. Its key need not be equal in another mount, though: a
  /// [GlobalKey] or an [ObjectKey] that a [State] keeps is made anew with that
  /// [State]. So the children whose key only one of the two mounts has are
  /// paired in their order. A part with no key is known by its position among
  /// those with none.
  Element? from(Element parent) {
    final List<Element> alike = _childrenOf(parent, _type);
    final Key? key = _keys[_at];
    final Iterable<Key?> before = _keys.take(_at);
    final List<Element> same = <Element>[
      for (final Element child in alike)
        if (child.component.key == key) child,
    ];
    if (key == null || same.isNotEmpty) {
      return same.elementAtOrNull(
        before.where((Key? other) => other == key).length,
      );
    }
    final Set<Key?> now = <Key?>{
      for (final Element child in alike) child.component.key,
    };
    final List<Element> madeAnew = <Element>[
      for (final Element child in alike)
        if (child.component.key case final Key key when !_keys.contains(key))
          child,
    ];
    return madeAnew.elementAtOrNull(
      before
          .where((Key? other) => other != null && !now.contains(other))
          .length,
    );
  }

  static List<Element> _childrenOf(Element parent, Type type) {
    final List<Element> children = <Element>[];
    parent.visitChildren((Element child) {
      if (child.component.runtimeType == type) children.add(child);
    });
    return children;
  }
}

/// An error that no element held.
final class _Unheld {
  /// Keeps where [way] leads, from a document down to an element beneath it.
  _Unheld(List<Element> way, this.failure)
    : place = <_Step>[
        for (int i = 1; i < way.length; i++) _Step(way[i - 1], way[i]),
      ],
      holder = way.lastIndexWhere(
        (Element element) => element is BuildableElement,
        way.length - 2,
      );

  /// The steps from the document down to the element it came from.
  final List<_Step> place;

  /// How many of those steps lead to the nearest element above that one which
  /// is sure to hold an error in a mount. -1 when there is none.
  final int holder;

  /// What was reported.
  final _Failure failure;

  /// The elements that [place] leads through, from [document] on. It ends early
  /// when a step leads to none.
  List<Element> wayIn(Element document) {
    final List<Element> way = <Element>[document];
    for (final _Step step in place) {
      final Element? next = step.from(way.last);
      if (next == null) break;
      way.add(next);
    }
    return way;
  }

  /// Whether [place] leads to [element] in [document].
  bool isAt(Element element, Element document) {
    final List<Element> way = wayIn(document);
    return way.length > place.length && identical(way.last, element);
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
