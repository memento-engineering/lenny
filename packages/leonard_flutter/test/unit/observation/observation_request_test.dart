import 'package:leonard_flutter/src/observation/observation_request.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ObservationRequest defaults', () {
    test('empty JSON yields all PRD §9.1 defaults', () {
      final ObservationRequest r = ObservationRequest.fromJson(
        <String, dynamic>{},
      );
      expect(r.policy, StabilityPolicy.actionRelative);
      expect(r.actionRelativeBudgetMs, 800);
      expect(r.actionRelativeSettleBudgetMs, 1500);
      expect(r.quietFrameN, 2);
      expect(r.boundedStabilityBudgetMs, 1500);
      expect(r.includeScreenshot, isFalse);
    });
  });

  group('policy parsing', () {
    test('parses each wire token by name', () {
      expect(
        ObservationRequest.fromJson(<String, dynamic>{
          'policy': 'action-relative',
        }).policy,
        StabilityPolicy.actionRelative,
      );
      expect(
        ObservationRequest.fromJson(<String, dynamic>{
          'policy': 'quiet-frame',
        }).policy,
        StabilityPolicy.quietFrame,
      );
      expect(
        ObservationRequest.fromJson(<String, dynamic>{
          'policy': 'bounded-stability',
        }).policy,
        StabilityPolicy.boundedStability,
      );
    });

    test('throws FormatException on unknown policy', () {
      expect(
        () => ObservationRequest.fromJson(<String, dynamic>{'policy': 'nope'}),
        throwsFormatException,
      );
    });
  });

  group('budget clamping', () {
    test('actionRelativeBudgetMs > 30000 clamps to 30000', () {
      final ObservationRequest r = ObservationRequest.fromJson(
        <String, dynamic>{'actionRelativeBudgetMs': 60000},
      );
      expect(r.actionRelativeBudgetMs, 30000);
    });

    test('actionRelativeSettleBudgetMs parses and clamps to 30000', () {
      expect(
        ObservationRequest.fromJson(<String, dynamic>{
          'actionRelativeSettleBudgetMs': 2000,
        }).actionRelativeSettleBudgetMs,
        2000,
      );
      expect(
        ObservationRequest.fromJson(<String, dynamic>{
          'actionRelativeSettleBudgetMs': 60000,
        }).actionRelativeSettleBudgetMs,
        30000,
      );
      expect(
        ObservationRequest.fromJson(<String, dynamic>{
          'actionRelativeSettleBudgetMs': -5,
        }).actionRelativeSettleBudgetMs,
        0,
      );
    });

    test('boundedStabilityBudgetMs > 30000 clamps to 30000', () {
      final ObservationRequest r = ObservationRequest.fromJson(
        <String, dynamic>{'boundedStabilityBudgetMs': 99999},
      );
      expect(r.boundedStabilityBudgetMs, 30000);
    });

    test('budgets at or below 30000 are preserved', () {
      final ObservationRequest r = ObservationRequest.fromJson(
        <String, dynamic>{
          'actionRelativeBudgetMs': 30000,
          'boundedStabilityBudgetMs': 1500,
        },
      );
      expect(r.actionRelativeBudgetMs, 30000);
      expect(r.boundedStabilityBudgetMs, 1500);
    });

    test('negative budgets clamp to zero (defence in depth)', () {
      final ObservationRequest r = ObservationRequest.fromJson(
        <String, dynamic>{'actionRelativeBudgetMs': -100},
      );
      expect(r.actionRelativeBudgetMs, 0);
    });
  });

  group('overrides', () {
    test('explicit overrides parse and preserve', () {
      final ObservationRequest r = ObservationRequest.fromJson(
        <String, dynamic>{
          'policy': 'quiet-frame',
          'quietFrameN': 4,
          'includeScreenshot': true,
        },
      );
      expect(r.policy, StabilityPolicy.quietFrame);
      expect(r.quietFrameN, 4);
      expect(r.includeScreenshot, isTrue);
    });

    test('quietFrameN below 1 clamps up to 1', () {
      final ObservationRequest r = ObservationRequest.fromJson(
        <String, dynamic>{'quietFrameN': 0},
      );
      expect(r.quietFrameN, 1);
    });
  });

  group('since and policy none', () {
    test('policy none parses by its wire name', () {
      expect(
        ObservationRequest.fromJson(<String, dynamic>{'policy': 'none'}).policy,
        StabilityPolicy.none,
      );
      expect(
        ObservationRequest.fromVmParams(<String, String>{
          'policy': 'none',
        }).policy,
        StabilityPolicy.none,
      );
    });

    test('since is read as it was sent', () {
      for (final String since in <String>['k3f9-1', '12', 'true', '']) {
        expect(
          ObservationRequest.fromJson(<String, dynamic>{'since': since}).since,
          since,
        );
        expect(
          ObservationRequest.fromVmParams(<String, String>{
            'since': since,
          }).since,
          since,
        );
      }
      expect(ObservationRequest.fromJson(<String, dynamic>{}).since, isNull);
      expect(ObservationRequest.fromVmParams(<String, String>{}).since, isNull);
      expect(const ObservationRequest().since, isNull);
    });

    test('since that is no string is passed over', () {
      for (final Object? since in <Object?>[
        12,
        true,
        null,
        <String>['k3f9-1'],
      ]) {
        final ObservationRequest r = ObservationRequest.fromJson(
          <String, dynamic>{'since': since},
        );
        expect(r.since, isNull, reason: '$since');
        expect(r.policy, StabilityPolicy.actionRelative, reason: '$since');
      }
    });
  });

  group('VM-extension string params', () {
    test('decode the settle budget like its sibling budgets', () {
      final ObservationRequest r = ObservationRequest.fromVmParams(
        <String, String>{
          'actionRelativeBudgetMs': '600',
          'actionRelativeSettleBudgetMs': '2000',
        },
      );
      expect(r.actionRelativeBudgetMs, 600);
      expect(r.actionRelativeSettleBudgetMs, 2000);
    });

    test('a removed parameter is passed over', () {
      for (final MapEntry<String, String> param in <MapEntry<String, String>>[
        const MapEntry<String, String>('coreBudgetBytes', '256'),
        const MapEntry<String, String>('coreBudgetBytes', 'lots'),
        const MapEntry<String, String>('extensionBudgets', '{"a":256}'),
        const MapEntry<String, String>('extensionBudgets', 'not json'),
        const MapEntry<String, String>('errorCursor', '7'),
        const MapEntry<String, String>('errorCursor', 'later'),
      ]) {
        final String reason = '${param.key}=${param.value}';
        final ObservationRequest r = ObservationRequest.fromVmParams(
          <String, String>{param.key: param.value},
        );
        expect(r.policy, StabilityPolicy.actionRelative, reason: reason);
        expect(r.actionRelativeBudgetMs, 800, reason: reason);
        expect(r.actionRelativeSettleBudgetMs, 1500, reason: reason);
        expect(r.quietFrameN, 2, reason: reason);
        expect(r.boundedStabilityBudgetMs, 1500, reason: reason);
        expect(r.includeScreenshot, isFalse, reason: reason);
      }
    });
  });
}
