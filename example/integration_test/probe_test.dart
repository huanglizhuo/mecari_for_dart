import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mecari_for_dart/mecari_for_dart.dart';

const _sentences = [
  '３月１日は日曜日で祝日晴れの日でした',
  '会議は午後３時から６時まで行われ、約２０人が参加しました。',
  '今日は良い天気なので、今日中にこの本を読みたい。',
  '明日、東京駅から新幹線に乗って京都へ行きます。',
  '一番星が見えた時に願い事をした。',
  'お母さんと一緒に病院へ行って、先生に相談しました。',
  '時間がないので、後でまた話します。',
  'この会社を作った人の名前を知っていますか。',
  '新しい車を買うために、一年間お金を貯めました。',
  '暑い夏に冷たいビールを飲みたい。',
  '山田さんは田中さんに花束を渡した。',
  '彼女の笑顔を見て、不安な気持ちが消えた。',
  '人口は去年より３パーセント増え、十万人を超えました。',
  'スマートフォンとiPhoneの違いを説明してください。',
  '思い出の場所をもう一度訪れたい。',
  '大人になってから、毎朝６時に起きて走るようになりました。',
  '一人で５キロメートル歩いて、３時間かかりました。',
  '昨日は寿司を食べましたが、あまり寝られませんでした。',
  '交流を深めるために、楽しいイベントを企画しました。',
  'カレーとコーヒーとアイスクリームを買った。',
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('readings model timing and RSS probe', (tester) async {
    final data = await rootBundle.load('assets/models/mecari_readings.bin');
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final temp = await Directory.systemTemp.createTemp('mecari_probe_');
    final modelFile = File('${temp.path}/mecari_readings.bin');
    await modelFile.writeAsBytes(bytes, flush: true);

    Mecari? mecari;
    Mecari? asyncMecari;
    try {
      final createWatch = Stopwatch()..start();
      mecari = await Mecari.create();
      createWatch.stop();
      final createUs = createWatch.elapsedMicroseconds;
      final rssBeforeLoad = ProcessInfo.currentRss;

      final fileWatch = Stopwatch()..start();
      mecari.loadModelFile(MecariModel.readings, modelFile.path);
      fileWatch.stop();
      final loadFileUs = fileWatch.elapsedMicroseconds;
      final rssAfterLoad = ProcessInfo.currentRss;

      final analyzeWatch = Stopwatch()..start();
      for (final sentence in _sentences) {
        final analysis = mecari.analyze(sentence, model: MecariModel.readings);
        try {
          for (final token in analysis.tokens) {
            expect(
              analysis.text.substring(token.start, token.end),
              token.surface,
            );
          }
        } finally {
          analysis.dispose();
        }
      }
      analyzeWatch.stop();
      final rssAfter20 = ProcessInfo.currentRss;

      asyncMecari = await Mecari.create();
      final asyncWatch = Stopwatch()..start();
      await asyncMecari.loadModelAsync(MecariModel.readings, bytes);
      asyncWatch.stop();
      final asyncAnalysis = asyncMecari.analyze(
        '東京へ行く',
        model: MecariModel.readings,
      );
      expect(asyncAnalysis.tokens.first.pronunciation, 'とうきょう');
      asyncAnalysis.dispose();

      debugPrint(
        'PROBE platform=${Platform.operatingSystem} '
        'model_bytes=${bytes.length} sentences=${_sentences.length} '
        'create_us=$createUs load_file_us=$loadFileUs '
        'create_load_file_us=${createUs + loadFileUs} '
        'load_async_us=${asyncWatch.elapsedMicroseconds} '
        'analyze_avg_us=${analyzeWatch.elapsedMicroseconds ~/ _sentences.length} '
        'rss_before_load_bytes=$rssBeforeLoad '
        'rss_after_load_bytes=$rssAfterLoad '
        'rss_after_20_analyze_bytes=$rssAfter20 '
        'rss_load_delta_bytes=${rssAfterLoad - rssBeforeLoad} '
        'rss_after_20_delta_bytes=${rssAfter20 - rssBeforeLoad}',
      );
    } finally {
      asyncMecari?.dispose();
      mecari?.dispose();
      await temp.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
