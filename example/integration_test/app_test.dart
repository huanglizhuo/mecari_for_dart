import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mecari_example/main.dart' as app;
import 'package:mecari_example/ruby/ruby_view.dart';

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

  /// Pumps frames in a loop until [finder] no longer matches.
  Future<void> pumpUntilGone(
    WidgetTester tester,
    Finder finder, {
    Duration timeout = const Duration(minutes: 4),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (finder.evaluate().isNotEmpty) {
      if (DateTime.now().isAfter(deadline)) {
        fail('Timed out waiting for $finder to disappear');
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('ruby rendering analyzes 東京へ行く with fine-grained furigana', (
    tester,
  ) async {
    app.main();

    // The engine, the pron aligner and the default readingsPitch model
    // load, then the initial sentence is rendered as ruby (readingsPitch
    // defaults to `Pitch accents` on, so `^`/`!` markers appear).
    await pumpUntil(tester, find.byType(RubyFlowView));

    // Switch to the `readings` model (default is `readingsPitch`).
    await tester.tap(find.widgetWithText(ChoiceChip, 'Readings'));
    // Without pitch data the markers disappear once the model re-analyzed.
    await pumpUntilGone(tester, find.text('^'));

    // Register the test keyboard backend before entering text: the
    // integration binding disables the automatic registration
    // (`registerTestTextInput == false`), and without registration
    // `enterText` injects the editing state with client id -1, which the
    // framework only accepts in debug builds (profile builds drop it, so
    // the text would never land in the field — e.g. `flutter drive
    // --profile` on Android, where the debug app exceeds the emulator's
    // free storage).
    if (!tester.testTextInput.isRegistered) {
      tester.testTextInput.register();
    }
    await tester.enterText(find.byType(TextField), '東京へ行く');
    // The input must actually land in the field before the analysis is
    // awaited (find.text also matches EditableText controllers).
    await pumpUntil(tester, find.text('東京へ行く'));

    await pumpUntil(tester, find.text('とう'));

    // Fine-grained furigana: 東(とう)京(きょう); trivial kana (へ, く)
    // render without annotation; 行 keeps furigana い.
    expect(find.text('東'), findsOneWidget);
    expect(find.text('とう'), findsOneWidget);
    expect(find.text('京'), findsOneWidget);
    expect(find.text('きょう'), findsOneWidget);
    expect(find.text('へ'), findsOneWidget);
    expect(find.text('行'), findsOneWidget);
    expect(find.text('い'), findsOneWidget);
    expect(find.text('く'), findsOneWidget);
  }, timeout: const Timeout(Duration(minutes: 10)));

  testWidgets('unmounting during a model load cleans up without errors', (
    tester,
  ) async {
    app.main();
    // Engine, aligner and the default readingsPitch model load and the
    // initial sentence renders.
    await pumpUntil(tester, find.byType(RubyFlowView));

    // Switch to another 28 MiB model; a single frame is enough for the
    // choice chip to run _selectModel and start the load (it suspends at
    // the asset read), so the load is guaranteed to be in flight.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Pronunciations + Pitch'));
    await tester.pump();

    // Remove the app from the widget tree while the model load is still
    // running: the state disposes its analysis now and defers the engine
    // release until the load settles.
    await tester.pumpWidget(const SizedBox.shrink());

    // Wait for the original load (and the deferred cleanup) to finish.
    // A setState-after-dispose, a StateError from the engine, or an
    // unhandled Future error would fail the test (the loading indicator
    // must not reappear either — the state is gone).
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(minutes: 10)));
}
