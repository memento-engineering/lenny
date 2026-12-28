import 'package:leonard_native/leonard_native.dart';
import 'package:test/test.dart';

/// A node with every member of the record. Its lists and maps are new objects
/// at every call, so two nodes share none of them.
NativeNode _node({
  int id = 1,
  String role = 'textfield',
  String? label = 'Email',
  String? value = 'a@b.c',
  List<int>? rect,
  List<String>? state,
  List<String>? actions,
  Map<String, Object?>? scroll,
  String? a11yId = 'email',
  String? xpath,
  String? resourceId,
  String? platformType,
  int? depth,
  int? parentId,
}) => NativeNode(
  id: id,
  role: role,
  label: label,
  value: value,
  rect: rect ?? <int>[1, 2, 3, 4],
  state: state ?? <String>['focused'],
  actions: actions ?? <String>['tap', 'longPress'],
  scroll:
      scroll ??
      <String, Object?>{
        'position': 10,
        'range': <String, Object?>{
          'min': 0,
          'stops': <int>[10, 20],
        },
      },
  a11yId: a11yId,
  xpath: xpath,
  resourceId: resourceId,
  platformType: platformType,
  depth: depth,
  parentId: parentId,
);

void main() {
  group('NativeNode equality', () {
    test('two nodes with equal members are equal and have one hashCode', () {
      final NativeNode a = _node();
      final NativeNode b = _node();

      expect(identical(a, b), isFalse);
      expect(identical(a.rect, b.rect), isFalse);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('a different rect makes two nodes differ', () {
      expect(_node(), isNot(_node(rect: <int>[1, 2, 3, 5])));
    });

    test('one different action makes two nodes differ', () {
      expect(_node(), isNot(_node(actions: <String>['tap', 'scroll'])));
      expect(_node(), isNot(_node(actions: <String>['tap'])));
    });

    final Map<String, NativeNode> others = <String, NativeNode>{
      'id': _node(id: 2),
      'role': _node(role: 'button'),
      'label': _node(label: 'Password'),
      'a11yId': _node(a11yId: 'password'),
      'value': _node(value: 'd@e.f'),
      'state': _node(state: <String>['disabled']),
      'scroll': _node(scroll: <String, Object?>{'position': 11}),
    };
    others.forEach((String member, NativeNode other) {
      test('a different $member alone makes two nodes differ', () {
        expect(_node(), isNot(other));
      });
    });

    test('scroll is compared by its content, in any order of its keys', () {
      final NativeNode reordered = _node(
        scroll: <String, Object?>{
          'range': <String, Object?>{
            'stops': <int>[10, 20],
            'min': 0,
          },
          'position': 10,
        },
      );
      final NativeNode otherStop = _node(
        scroll: <String, Object?>{
          'position': 10,
          'range': <String, Object?>{
            'min': 0,
            'stops': <int>[10, 21],
          },
        },
      );

      expect(_node(), reordered);
      expect(_node().hashCode, reordered.hashCode);
      expect(_node(), isNot(otherStop));
    });

    test('an empty label equals an absent one', () {
      expect(_node(label: ''), _node(label: null));
      expect(_node(label: '').hashCode, _node(label: null).hashCode);
    });

    final Map<String, NativeNode> alike = <String, NativeNode>{
      'xpath': _node(xpath: '//XCUIElementTypeTextField[1]'),
      'resourceId': _node(resourceId: 'com.example:id/email'),
      'platformType': _node(platformType: 'XCUIElementTypeTextField'),
      'depth': _node(depth: 7),
      'parentId': _node(parentId: 3),
    };
    alike.forEach((String member, NativeNode other) {
      test('a different $member alone leaves two nodes equal', () {
        expect(_node(), other);
        expect(_node().hashCode, other.hashCode);
      });
    });
  });
}
