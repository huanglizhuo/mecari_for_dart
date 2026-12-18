import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mecari_example/main.dart' as app;
import 'package:mecari_example/ruby/ruby_view.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('330 character frame timing probe', (tester) async {
    Future<void> pumpUntil(Finder finder) async {
      final deadline = DateTime.now().add(const Duration(minutes: 4));
      while (finder.evaluate().isEmpty) {
        if (DateTime.now().isAfter(deadline)) {
          fail('Timed out waiting for $finder');
        }
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    app.main();
    await pumpUntil(find.byType(RubyFlowView));
    if (!tester.testTextInput.isRegistered) {
      tester.testTextInput.register();
    }

    final frames = <FrameTiming>[];
    void collect(List<FrameTiming> timings) => frames.addAll(timings);
    SchedulerBinding.instance.addTimingsCallback(collect);
    try {
      final input = List.filled(66, '東京へ行く').join();
      expect(input.length, 330);
      await tester.enterText(find.byType(EditableText), input);
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    } finally {
      SchedulerBinding.instance.removeTimingsCallback(collect);
    }

    expect(frames, isNotEmpty);
    final maxBuild = frames
        .map((frame) => frame.buildDuration.inMicroseconds)
        .reduce((a, b) => a > b ? a : b);
    final maxRaster = frames
        .map((frame) => frame.rasterDuration.inMicroseconds)
        .reduce((a, b) => a > b ? a : b);
    debugPrint(
      'FRAME_TIMING characters=330 frames=${frames.length} '
      'max_build_us=$maxBuild max_raster_us=$maxRaster',
    );
  }, timeout: const Timeout(Duration(minutes: 10)));
}
