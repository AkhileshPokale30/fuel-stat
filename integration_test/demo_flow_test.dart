import 'package:ev_stat/main.dart' as app;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import '../test/demo_flow_scenario.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android demo flow with native Firebase bootstrap',
      (tester) async {
    app.main();
    await tester.pumpAndSettle(const Duration(seconds: 2));
    // Environment and native plugin startup run outside the first Flutter frame.
    for (var i = 0;
        i < 30 && find.text('Continue as Demo User').evaluate().isEmpty;
        i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pumpAndSettle();
    await exerciseDemoFlow(tester);
  });
}
