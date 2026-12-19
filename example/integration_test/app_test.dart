import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mecari_example/main.dart' as app;
import 'package:mecari_example/model_loader.dart';
import 'package:mecari_example/ruby/ruby_model.dart';
import 'package:mecari_example/ruby/ruby_view.dart';

Future<void> pumpUntil(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(minutes: 4),
}) {
  return pumpUntilCondition(
    tester,
    () => finder.evaluate().isNotEmpty,
    '$finder',
    timeout: timeout,
  );
}

Future<void> pumpUntilGone(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(minutes: 4),
}) {
  return pumpUntilCondition(
    tester,
    () => finder.evaluate().isEmpty,
    '$finder to disappear',
    timeout: timeout,
  );
}

Future<void> pumpUntilCondition(
  WidgetTester tester,
  bool Function() condition,
  String description, {
  Duration timeout = const Duration(minutes: 4),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for $description');
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<HttpServer> startModelServer(
  List<String> requests, {
  Future<void>? responseGate,
}) async {
  final data = await rootBundle.load('assets/models/mecari_readings_pitch.bin');
  final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  modelBaseUriOverride = Uri.parse('http://127.0.0.1:${server.port}/');
  server.listen((request) async {
    requests.add(request.uri.path);
    if (responseGate != null) await responseGate;
    request.response.add(bytes);
    await request.response.close();
  });
  addTearDown(() async {
    modelBaseUriOverride = null;
    await server.close(force: true);
  });
  return server;
}

void registerTextInput(WidgetTester tester) {
  if (!tester.testTextInput.isRegistered) tester.testTextInput.register();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('ruby rendering analyzes 東京へ行く with fine-grained furigana', (
    tester,
  ) async {
    // The local server only feeds the downloaded Readings model, which the
    // web build fetches from its own origin instead; web keeps the bundled
    // pitch model.
    if (!kIsWeb) {
      await startModelServer([]);
      app.main();
      await pumpUntil(tester, find.byType(RubyFlowView));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Readings'));
      await pumpUntilGone(tester, find.text('^'));
    } else {
      app.main();
      await pumpUntil(tester, find.byType(RubyFlowView));
    }

    registerTextInput(tester);
    await tester.enterText(find.byType(TextField), '東京へ行く');
    await pumpUntil(tester, find.text('東京へ行く'));
    // The web build keeps the bundled pitch model, which marks the accent
    // onto the first ruby.
    final toh = kIsWeb ? '^とう' : 'とう';
    await pumpUntil(tester, find.text(toh));

    expect(find.text('東'), findsOneWidget);
    expect(find.text(toh), findsOneWidget);
    expect(find.text('京'), findsOneWidget);
    expect(find.text('きょう'), findsOneWidget);
    expect(find.text('へ'), findsOneWidget);
    expect(find.text('行'), findsOneWidget);
    expect(find.text('い'), findsOneWidget);
    expect(find.text('く'), findsOneWidget);
  }, timeout: const Timeout(Duration(minutes: 10)));

  testWidgets(
    'download switch caches a local model and analyzes with it',
    (tester) async {
      final requests = <String>[];
      await startModelServer(requests);
      app.main();
      await pumpUntil(tester, find.byType(RubyFlowView));
      registerTextInput(tester);
      await tester.enterText(find.byType(TextField), '東京へ行く');
      await pumpUntil(tester, find.text('東'));

      await tester.tap(find.widgetWithText(ChoiceChip, 'Readings'));
      await pumpUntilCondition(
        tester,
        () => requests.contains('/mecari_readings.bin.xz'),
        'the local model download',
      );
      await pumpUntilGone(
        tester,
        find.text('Downloading mecari_readings.bin.xz…'),
      );
      await pumpUntilCondition(tester, () {
        for (final text in tester.widgetList<Text>(find.byType(Text))) {
          if (text.textSpan?.toPlainText().contains('^') ?? false) return false;
        }
        return true;
      }, 'ruby output without pitch markers');

      final cache = File(
        '${Directory.systemTemp.path}/mecari_models/mecari_readings.bin.xz',
      );
      expect(await cache.exists(), isTrue);
      expect(await cache.length(), greaterThan(1000000));
      expect(requests, ['/mecari_readings.bin.xz']);
      expect(find.text('東'), findsOneWidget);
      expect(find.text('とう'), findsOneWidget);
      expect(find.text('京'), findsOneWidget);
      expect(find.text('きょう'), findsOneWidget);
    },
    timeout: const Timeout(Duration(minutes: 10)),
    skip: kIsWeb,
  );

  testWidgets(
    'unmounting during a model load cleans up without errors',
    (tester) async {
      final responseGate = Completer<void>();
      await startModelServer([], responseGate: responseGate.future);
      app.main();
      await pumpUntil(tester, find.byType(RubyFlowView));

      await tester.tap(
        find.widgetWithText(ChoiceChip, 'Pronunciations + Pitch'),
      );
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      responseGate.complete();

      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
    },
    timeout: const Timeout(Duration(minutes: 10)),
    skip: kIsWeb,
  );

  testWidgets('unmounting during analysis cleans up without errors', (
    tester,
  ) async {
    if (!kIsWeb) await startModelServer([]);
    app.main();
    await pumpUntil(tester, find.byType(RubyFlowView));
    registerTextInput(tester);
    final input = List.filled(2000, '東京へ行く').join();
    await tester.enterText(find.byType(TextField), input);

    // Fire the debounce and remove the page while the 10,000-character
    // native analysis is running in its background isolate.
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpWidget(const SizedBox.shrink());
    for (var i = 0; i < 70; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(minutes: 10)));

  testWidgets('10,000 characters build only visible ruby paragraphs', (
    tester,
  ) async {
    if (!kIsWeb) await startModelServer([]);
    app.main();
    await pumpUntil(tester, find.byType(RubyFlowView));
    registerTextInput(tester);
    final paragraph = List.filled(20, '東京へ行く').join();
    final input = List.filled(100, paragraph).join('\n');
    expect(input.replaceAll('\n', '').length, 10000);
    await tester.enterText(find.byType(TextField), input);

    await pumpUntilCondition(tester, () {
      final views = find.byType(RubyFlowView).evaluate();
      if (views.isEmpty) return false;
      final flow = (views.first.widget as RubyFlowView).flow;
      final surface = flow
          .whereType<RubySegment>()
          .map((segment) => segment.base)
          .join();
      return surface == paragraph;
    }, 'the first paragraph of the new analysis');
    final visibleParagraphs = find.byType(RubyFlowView).evaluate().length;
    debugPrint('LAZY_RENDER total_paragraphs=100 built=$visibleParagraphs');
    expect(visibleParagraphs, greaterThan(0));
    expect(visibleParagraphs, lessThan(100));
    expect(find.byType(RubyFlowList), findsOneWidget);
    expect(find.byType(RepaintBoundary), findsWidgets);
  }, timeout: const Timeout(Duration(minutes: 10)));
}
