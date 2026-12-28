import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leonard_flutter/src/observation/core_fragment.dart';

void main() {
  testWidgets(
    'bestEffortRouteStack names the top route of the root navigator',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Navigator(
            onGenerateRoute: (RouteSettings settings) => PageRouteBuilder<void>(
              settings: settings,
              pageBuilder: (_, _, _) => const SizedBox(),
            ),
          ),
        ),
      );
      expect(bestEffortRouteStack(), <String>['/']);

      tester
          .state<NavigatorState>(find.byType(Navigator))
          .pushNamed<void>('/details');
      await tester.pumpAndSettle();
      expect(bestEffortRouteStack(), <String>['/details']);
    },
  );
}
