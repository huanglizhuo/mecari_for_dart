import 'dart:convert';

import 'package:mecari_for_dart/mecari_for_dart.dart';
import 'package:test/test.dart';

import 'helpers/models_source.dart';
import 'helpers/token_positions.dart';

/// Position tests: for inputs with full-width digits and Latin letters,
/// half-width katakana, emoji, newlines and tabs, leading/trailing
/// whitespace and mixed scripts, every token satisfies
/// `text.substring(token.start, token.end) == token.surface`, tokens are
/// ordered by position and do not overlap, and the text between tokens is
/// the reported leading/trailing whitespace.
void main() {
  late Mecari mecari;

  setUpAll(() async {
    if (modelsSkip != null) return;
    mecari = await Mecari.create(moduleUrl: moduleUrl);
    await loadModelFromSource(mecari, MecariModel.readings);
  });

  tearDownAll(() {
    if (modelsSkip != null) return;
    mecari.dispose();
  });

  for (final (label, text) in _inputs) {
    test('$label: ${jsonEncode(text)}', () {
      final analysis = mecari.analyze(text, model: MecariModel.readings);
      try {
        expectTokenPositions(analysis);
      } finally {
        analysis.dispose();
      }
    }, skip: modelsSkip);
  }

  test('full-width digits: ２０ is [0, 2) and 人 is [2, 3)', () {
    final analysis = mecari.analyze('２０人', model: MecariModel.readings);
    addTearDown(analysis.dispose);
    expect(
      [
        for (final token in analysis.tokens)
          (token.surface, token.start, token.end),
      ],
      [('２０', 0, 2), ('人', 2, 3)],
    );
    // The positions are the ones of the original, not the normalized, text.
    expect(analysis.tokens.first.normalizedSurface, '20');
    expect(analysis.tokens.first.normByteBegin, 0);
    expect(analysis.tokens.first.normByteEnd, 2);
  }, skip: modelsSkip);

  test('half-width katakana: ｶﾀｶﾅ is one token at [0, 4)', () {
    final analysis = mecari.analyze('ｶﾀｶﾅ', model: MecariModel.readings);
    addTearDown(analysis.dispose);
    expect(analysis.normalizedText, 'カタカナ');
    expect(
      [
        for (final token in analysis.tokens)
          (token.surface, token.start, token.end),
      ],
      [('ｶﾀｶﾅ', 0, 4)],
    );
  }, skip: modelsSkip);

  test('an emoji outside the BMP counts as two UTF-16 code units', () {
    final analysis = mecari.analyze('😀東京へ', model: MecariModel.readings);
    addTearDown(analysis.dispose);
    expect(
      [
        for (final token in analysis.tokens)
          (token.surface, token.start, token.end),
      ],
      [('😀', 0, 2), ('東京', 2, 4), ('へ', 4, 5)],
    );
  }, skip: modelsSkip);

  test('a ZWJ emoji sequence is one token of 8 code units', () {
    const family = '👨‍👩‍👧';
    final analysis = mecari.analyze('$familyです', model: MecariModel.readings);
    addTearDown(analysis.dispose);
    expect(family.codeUnits.length, 8);
    expect(
      [
        for (final token in analysis.tokens)
          (token.surface, token.start, token.end),
      ],
      [(family, 0, 8), ('です', 8, 10)],
    );
  }, skip: modelsSkip);

  test('leading and trailing whitespace are not part of any token', () {
    final analysis = mecari.analyze('  前後  ', model: MecariModel.readings);
    addTearDown(analysis.dispose);
    expect(analysis.tokens.single.start, 2);
    expect(analysis.tokens.single.end, 4);
    expect(analysis.tokens.single.leadingWhitespace, '  ');
    expect(analysis.trailingWhitespace, '  ');
  }, skip: modelsSkip);
}

/// `(label, input)` pairs.
const _inputs = <(String, String)>[
  // Full-width digits and Latin letters (normalized to ASCII).
  ('full-width digits', '２０人'),
  ('full-width Latin letters', 'ＡＢＣ'),
  ('full-width digits and letters', '２０２６年ＡＢＣ'),
  // Half-width katakana (normalized to full-width, voiced marks merged).
  ('half-width katakana', 'ｶﾀｶﾅ'),
  ('half-width voiced katakana', 'ﾃﾞｨｽﾞにｼﾝｸﾛﾅｲｼﾞﾝ'),
  // Emoji: surrogate pairs, ZWJ sequences, skin-tone modifiers,
  // variation selectors, flags and keycaps.
  ('emoji', '😀'),
  ('emoji before kanji', '😀東京へ'),
  ('emoji after kanji', '絵文字🎉は楽しい'),
  ('ZWJ emoji sequence', '👨‍👩‍👧です'),
  ('emoji with skin-tone modifier and flag', '👍🏽OK🇯🇵'),
  ('emoji with variation selector and keycap', '❤️と1️⃣と🇯🇵'),
  // Newlines, carriage returns and tabs.
  ('newline and tab', '行1\n行2\ttab'),
  ('CRLF, CR and leading CRLF', '\r\n東京\r\nへ\r行く\r\n'),
  ('CRLF around emoji and normalized text', '😀\r\n２０人\rｶﾀｶﾅ'),
  ('newline and trailing tab', '東京へ\n行く\t'),
  ('newline', '\n'),
  ('tab', '\t'),
  ('blank lines', '\n\n\n'),
  // Leading and trailing whitespace.
  ('leading and trailing spaces', '  前後  '),
  ('leading newline and tab', '\n\t京都へ\n'),
  ('ideographic spaces', '\u3000東京都\u3000'),
  ('inner whitespace', ' 東京 \t へ '),
  // Mixed Chinese, English and Japanese.
  ('Chinese, English, Japanese', '中文English日本語'),
  ('mixed scripts', '这是中文と日本語mixed text。'),
  ('English with punctuation', "Let's go to 東京!"),
  ('Latin words around Japanese', 'フィールドでalphabetとALPHABETをmixする'),
  ('normalized punctuation around Latin', '新しいiPhone（ Apple）を買った！'),
  // Inputs whose normalization changes the UTF-8 byte length.
  ('one character expanded by normalization', '㈱です'),
  ('vulgar fraction', '½です'),
  ('circled digits', '①②③'),
  ('decomposed accent', 'a\u0301b'), // a + U+0301 (combining acute)
  ('mixed punctuation', '①(丸数字)「括弧」・中点…'),
];
