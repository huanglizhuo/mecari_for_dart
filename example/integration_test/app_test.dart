import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mecari_example/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// Pumps frames in a loop until [finder] matches, using real time (model
  /// loading from the bundled assets and the 200 ms input debounce need it).
  Future<void> pumpUntil(
    WidgetTester tester,
    Finder finder, {
    Duration timeout = const Duration(minutes: 4),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (finder.evaluate().isEmpty) {
      if (DateTime.now().isAfter(deadline)) {
        fail('Timed out waiting for $finder');
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('readings model analyzes 東京へ行く', (tester) async {
    app.main();

    // The engine, the pron aligner and the default readingsPitch model
    // load, then the initial sentence is analyzed (pitch models annotate
    // accent types, e.g. `日曜 → にちよう [3]`).
    await pumpUntil(tester, find.textContaining('→'));

    // Switch to the `readings` model (default is `readingsPitch`).
    await tester.tap(find.widgetWithText(ChoiceChip, 'Readings'));
    // Without pitch data the same token reads `日曜 → にちよう`.
    await pumpUntil(tester, find.text('日曜 → にちよう'));

    await tester.enterText(find.byType(TextField), '東京へ行く');
    await pumpUntil(tester, find.textContaining('とうきょう'));

    expect(find.text('東京 → とうきょう'), findsOneWidget);
  }, timeout: const Timeout(Duration(minutes: 10)));
}
