library;

import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';
import 'package:leonard_router/src/route_arguments.dart';

enum _Tab { profile }

enum _CodedTab {
  profile;

  String toJson() => 'tab-$name';
}

enum _BrokenTab {
  profile;

  String toJson() => throw StateError('no code for $name');
}

class _Plain {
  const _Plain();
}

/// An object whose `toJson()` does what it is given.
class _Json {
  const _Json(this._body);

  final Object? Function() _body;

  Object? toJson() => _body();
}

/// An object whose `toJson()` holds a new object of its class each time.
class _Endless {
  Object? toJson() => <String, Object?>{'next': _Endless()};
}

class _ToJsonField {
  const _ToJsonField();

  final String toJson = 'not a method';
}

class _ToJsonWithArgument {
  const _ToJsonWithArgument();

  Object? toJson(String indent) => indent;
}

class _WatchedIterable extends Iterable<int> {
  bool wasRead = false;

  @override
  Iterator<int> get iterator {
    wasRead = true;
    return const <int>[1, 2].iterator;
  }
}

class _ThrowingList extends ListBase<int> {
  @override
  int get length => 2;

  @override
  set length(int value) => throw UnsupportedError('fixed');

  // The first item reads, so a list shown in part would be seen.
  @override
  int operator [](int index) => index == 0 ? 1 : throw StateError('unreadable');

  @override
  void operator []=(int index, int value) => throw UnsupportedError('fixed');
}

class _ThrowingSet extends SetBase<int> {
  @override
  Iterator<int> get iterator => throw StateError('unreadable');

  @override
  int get length => 1;

  @override
  bool contains(Object? element) => false;

  @override
  int? lookup(Object? element) => null;

  @override
  bool add(int value) => throw UnsupportedError('fixed');

  @override
  bool remove(Object? value) => throw UnsupportedError('fixed');

  @override
  Set<int> toSet() => <int>{};
}

class _ThrowingMap extends MapBase<String, int> {
  @override
  Iterable<String> get keys => const <String>['a', 'b'];

  // The first entry reads, so a map shown in part would be seen.
  @override
  int? operator [](Object? key) =>
      key == 'a' ? 1 : throw StateError('unreadable');

  @override
  void operator []=(String key, int value) => throw UnsupportedError('fixed');

  @override
  void clear() => throw UnsupportedError('fixed');

  @override
  int? remove(Object? key) => throw UnsupportedError('fixed');
}

void main() {
  group('data', () {
    test('scalars, and a list and a map of them, come back unchanged', () {
      const List<Object?> scalars = <Object?>[null, true, 3, 1.5, 'a'];
      for (final Object? scalar in scalars) {
        expect(routeArgumentsAsData(scalar), scalar);
      }
      expect(routeArgumentsAsData(scalars), scalars);

      const Map<String, Object?> map = <String, Object?>{
        'null': null,
        'bool': true,
        'int': 3,
        'double': 1.5,
        'string': 'a',
      };
      final Object? converted = routeArgumentsAsData(map);
      expect(converted, map);
      expect((converted! as Map<String, Object?>).keys, map.keys);
    });

    test('an enum with no toJson() comes back as the enum', () {
      expect(routeArgumentsAsData(_Tab.profile), same(_Tab.profile));
    });

    test('a set becomes a list', () {
      final Object? converted = routeArgumentsAsData(<Object?>{1, 'a'});
      expect(converted, isA<List<Object?>>());
      expect(converted, <Object?>[1, 'a']);
    });
  });

  group('a value that is not data becomes its type name', () {
    test('an object with no toJson()', () {
      expect(routeArgumentsAsData(const _Plain()), '<_Plain>');
      expect(routeArgumentsAsData(DateTime(2026)), '<DateTime>');
    });

    test('a number that is not finite', () {
      expect(routeArgumentsAsData(double.nan), '<double>');
      expect(routeArgumentsAsData(double.infinity), '<double>');
    });

    test('a map with a key that is not a string', () {
      final Map<Object, Object?> map = <Object, Object?>{'a': 1, 2: 'b'};
      expect(routeArgumentsAsData(map), '<${map.runtimeType}>');
      final Map<int, String> intKeyed = <int, String>{1: 'a'};
      expect(routeArgumentsAsData(intKeyed), '<${intKeyed.runtimeType}>');
    });

    test('an iterable that is neither a list nor a set, without a read', () {
      final _WatchedIterable iterable = _WatchedIterable();
      expect(routeArgumentsAsData(iterable), '<_WatchedIterable>');
      expect(iterable.wasRead, isFalse);
    });

    test('an object whose toJson cannot be called with no argument', () {
      expect(routeArgumentsAsData(const _ToJsonField()), '<_ToJsonField>');
      expect(
        routeArgumentsAsData(const _ToJsonWithArgument()),
        '<_ToJsonWithArgument>',
      );
    });
  });

  group('a value that throws while it is read costs only itself', () {
    test('a toJson() that throws', () {
      expect(
        routeArgumentsAsData(<Object?>[
          _Json(() => throw StateError('no data')),
          'sibling',
        ]),
        <Object?>['<_Json>', 'sibling'],
      );
    });

    test('a toJson() that throws a NoSuchMethodError', () {
      expect(
        routeArgumentsAsData(<Object?>[
          _Json(() => (const _Plain() as dynamic).missing()),
          'sibling',
        ]),
        <Object?>['<_Json>', 'sibling'],
      );
    });

    test('a list, a set and a map that throw', () {
      expect(
        routeArgumentsAsData(<String, Object?>{
          'list': _ThrowingList(),
          'set': _ThrowingSet(),
          'map': _ThrowingMap(),
          'plain': 1,
        }),
        <String, Object?>{
          'list': '<_ThrowingList>',
          'set': '<_ThrowingSet>',
          'map': '<_ThrowingMap>',
          'plain': 1,
        },
      );
    });
  });

  group('toJson()', () {
    test('an enum with one becomes what it returned', () {
      expect(routeArgumentsAsData(_CodedTab.profile), 'tab-profile');
    });

    test('an enum whose toJson() throws becomes its type name', () {
      expect(routeArgumentsAsData(_BrokenTab.profile), '<_BrokenTab>');
    });

    test('a returned value is not asked for its own', () {
      expect(routeArgumentsAsData(_Json(() => _Endless())), '<_Endless>');
      expect(
        routeArgumentsAsData(_Json(() => _CodedTab.profile)),
        '<_CodedTab>',
      );
    });

    test('the items of a returned list are asked for theirs', () {
      expect(
        routeArgumentsAsData(_Json(() => <Object?>[_CodedTab.profile])),
        <Object?>['tab-profile'],
      );
    });

    test('at most sixteen calls stand inside one another', () {
      Object? expected = '<_Endless>';
      for (int i = 0; i < 16; i++) {
        expected = <String, Object?>{'next': expected};
      }
      expect(routeArgumentsAsData(_Endless()), expected);
    });

    test('a list that an item changes is shown as it stood', () {
      final List<Object?> list = <Object?>[];
      list
        ..add(
          _Json(() {
            list.add('late');
            return 'first';
          }),
        )
        ..add('second');

      expect(routeArgumentsAsData(list), <Object?>['first', 'second']);
      expect(list, hasLength(3));
    });
  });

  group('identity', () {
    test(
      'a list that contains itself has its type name at the inner place',
      () {
        final List<Object?> list = <Object?>['before'];
        list
          ..add(list)
          ..add('after');

        expect(routeArgumentsAsData(list), <Object?>[
          'before',
          '<${list.runtimeType}>',
          'after',
        ]);
      },
    );

    test('a value held twice is shown twice', () {
      final Map<String, Object?> held = <String, Object?>{'id': 1};
      expect(routeArgumentsAsData(<Object?>[held, held]), <Object?>[
        <String, Object?>{'id': 1},
        <String, Object?>{'id': 1},
      ]);
    });
  });
}
