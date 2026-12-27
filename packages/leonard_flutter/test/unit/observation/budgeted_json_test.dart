import 'dart:convert';

import 'package:leonard_flutter/src/observation/budgeted_json.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('defaults the diagnostics budget to 32768 bytes', () {
    expect(kCoreBudgetBytes, 32768);
  });

  group('encodeWithBudget passthrough', () {
    test('fragment under budget round-trips verbatim', () {
      final BudgetedJson out = encodeWithBudget(<String, Object?>{
        'a': 1,
        'b': 'hi',
      }, 1024);
      expect(out.truncated, isFalse);
      expect(jsonDecode(out.json), <String, Object?>{'a': 1, 'b': 'hi'});
      expect(out.bytes, utf8.encode(out.json).length);
    });

    test('fragment exactly at budget is kept', () {
      final String raw = jsonEncode(<String, Object?>{'k': 'v'});
      final int budget = utf8.encode(raw).length;
      final BudgetedJson out = encodeWithBudget(<String, Object?>{
        'k': 'v',
      }, budget);
      expect(out.truncated, isFalse);
      expect(out.json, raw);
    });
  });

  group('encodeWithBudget truncation marker', () {
    test('overflow yields PRD §11.4 marker shape', () {
      final Map<String, Object?> big = <String, Object?>{
        'payload': List<int>.filled(500, 9),
      };
      final int original = utf8.encode(jsonEncode(big)).length;
      final BudgetedJson out = encodeWithBudget(big, 32);
      expect(out.truncated, isTrue);
      final Map<String, Object?> decoded =
          jsonDecode(out.json) as Map<String, Object?>;
      expect(decoded['_truncated'], isTrue);
      expect(decoded['originalBytes'], original);
      expect(decoded['budgetBytes'], 32);
    });
  });
}
