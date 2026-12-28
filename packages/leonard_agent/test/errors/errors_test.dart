import 'package:leonard_agent/leonard_agent.dart';
import 'package:test/test.dart';

void main() {
  group('BindingNotInitializedError', () {
    test('is a StateError', () {
      expect(BindingNotInitializedError(), isA<StateError>());
    });

    test('message contains the host setup snippet', () {
      final err = BindingNotInitializedError();
      expect(err.message, contains('LeonardBinding.ensureInitialized'));
      expect(err.message, contains('kDebugMode'));
      expect(err.message, contains('runApp'));
    });
  });

  group('ProtocolVersionError', () {
    test('is not a StateError — it must not be caught as transport loss', () {
      final ProtocolVersionError error = ProtocolVersionError(
        agentVersion: '3',
        hostVersion: '2',
      );
      expect(error, isA<Error>());
      expect(error, isNot(isA<StateError>()));
    });

    test('names both versions and what to do', () {
      expect(
        ProtocolVersionError(agentVersion: '3', hostVersion: '2').toString(),
        'ProtocolVersionError: the host speaks Leonard protocol version 2, and '
        'this agent speaks version 3. Upgrade the app and the agent together.',
      );
    });

    test('says that the host states no version', () {
      expect(
        ProtocolVersionError(agentVersion: '3', hostVersion: null).toString(),
        'ProtocolVersionError: the host states no Leonard protocol version, '
        'and this agent speaks version 3. Upgrade the app and the agent '
        'together.',
      );
    });

    test('withHost names the host and keeps the versions', () {
      final ProtocolVersionError error = ProtocolVersionError(
        agentVersion: '3',
        hostVersion: '2',
      ).withHost('native');
      expect(error.host, 'native');
      expect(error.agentVersion, '3');
      expect(error.hostVersion, '2');
      expect(error.toString(), contains('the host "native" speaks'));
    });
  });

  group('ObservationEnvelopeError', () {
    test('is not a StateError — it must not be caught as transport loss', () {
      final ObservationEnvelopeError error = ObservationEnvelopeError(
        isolateId: 'panel-isolate',
        topLevelKeys: const <String>['type', 'result'],
      );
      expect(error, isA<Error>());
      expect(error, isNot(isA<StateError>()));
    });

    test('sorts the keys and renders them for the footer', () {
      final ObservationEnvelopeError error = ObservationEnvelopeError(
        isolateId: 'panel-isolate',
        topLevelKeys: const <String>['type', 'result'],
      );
      expect(error.isolateId, 'panel-isolate');
      expect(error.topLevelKeys, <String>['result', 'type']);
      expect(error.keySummary, '[result, type]');
      expect(error.toString(), contains('panel-isolate'));
      expect(error.toString(), contains('document map'));
    });
  });
}
