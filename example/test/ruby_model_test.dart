// Port of the DOM-independent assertions of the upstream
// `third_party/mecari/mecari/web_demo/ruby_renderer_test.ts`: the fake
// alignment provider, the simple mora/katakana helpers and every test
// case, with DOM structure assertions replaced by assertions on the
// [RubySegment] flow.
import 'package:flutter_test/flutter_test.dart';
import 'package:mecari_example/ruby/ruby_model.dart';

const Set<String> _smallYoon = {
  'ゃ',
  'ゅ',
  'ょ',
  'ぁ',
  'ぃ',
  'ぅ',
  'ぇ',
  'ぉ',
  'ャ',
  'ュ',
  'ョ',
  'ァ',
  'ィ',
  'ゥ',
  'ェ',
  'ォ',
};

List<String> _simpleSplitMoras(String pron) {
  final cps = pron.runes.toList();
  final moras = <String>[];
  for (var i = 0; i < cps.length; i++) {
    if (i + 1 < cps.length &&
        _smallYoon.contains(String.fromCharCode(cps[i + 1]))) {
      moras.add(String.fromCharCodes([cps[i], cps[i + 1]]));
      i++;
    } else {
      moras.add(String.fromCharCode(cps[i]));
    }
  }
  return moras;
}

String _simpleToKatakana(String pron) => String.fromCharCodes([
  for (final cp in pron.runes)
    (cp >= 0x3041 && cp <= 0x3096) || cp == 0x309D || cp == 0x309E
        ? cp + 0x60
        : cp,
]);

/// The upstream test's `createFakeProvider`.
class _FakeProvider implements RubyAlignmentProvider {
  _FakeProvider([this._alignments = const {}]);

  final Map<String, List<RubyAlignedSpan>> _alignments;

  @override
  final bool hasPronAligner = true;

  @override
  List<RubyAlignedSpan> alignPronunciation(
    String surface,
    String pronunciation,
    RubyRenderConfig config, {
    RubyToken? token,
    int? tokenIndex,
  }) {
    final keySurface = token?.normalizedSurface ?? surface;
    return _alignments['$keySurface|$pronunciation'] ??
        _alignments['$surface|$pronunciation'] ??
        const [];
  }

  @override
  List<String> splitIntoMorasForRuby(String pron) => _simpleSplitMoras(pron);

  @override
  int countMoras(String pron) => _simpleSplitMoras(pron).length;

  @override
  bool isSpecialPronunciation(String pron) =>
      pron == '∅' || pron == '*' || pron.startsWith('sil');

  @override
  String toKatakana(String pron) => _simpleToKatakana(pron);
}

/// The upstream fine-grained test's inline `alignPronunciation` override.
class _FineProvider extends _FakeProvider {
  _FineProvider() : super();

  @override
  List<RubyAlignedSpan> alignPronunciation(
    String surface,
    String pronunciation,
    RubyRenderConfig config, {
    RubyToken? token,
    int? tokenIndex,
  }) {
    final key = '${token?.normalizedSurface ?? surface}|$pronunciation';
    final fine = config.fineGrained ?? true;
    final mergeTrivial = config.pronCompareMode == RubyPronCompareMode.all;
    if (key == '東京|とうきょう') {
      return fine
          ? const [
              RubyAlignedSpan(text: '東', pronunciation: 'とう', isTrivial: false),
              RubyAlignedSpan(
                text: '京',
                pronunciation: 'きょう',
                isTrivial: false,
              ),
            ]
          : const [
              RubyAlignedSpan(
                text: '東京',
                pronunciation: 'とうきょう',
                isTrivial: false,
              ),
            ];
    }
    if (key == '今日|きょう') {
      return const [
        RubyAlignedSpan(text: '今日', pronunciation: 'きょう', isTrivial: false),
      ];
    }
    if (key == 'へ|へ') {
      return const [
        RubyAlignedSpan(text: 'へ', pronunciation: 'へ', isTrivial: true),
      ];
    }
    if (key == '行く|いく') {
      return const [
        RubyAlignedSpan(text: '行', pronunciation: 'い', isTrivial: false),
        RubyAlignedSpan(text: 'く', pronunciation: 'く', isTrivial: true),
      ];
    }
    if (key == 'Gパン|じーぱん') {
      if (mergeTrivial) {
        return const [
          RubyAlignedSpan(
            text: 'G',
            pronunciation: 'じー',
            isTrivial: false,
            isForeignScript: true,
          ),
          RubyAlignedSpan(
            text: 'パン',
            pronunciation: 'ぱん',
            isTrivial: true,
            isForeignScript: false,
          ),
        ];
      }
      return const [
        RubyAlignedSpan(
          text: 'G',
          pronunciation: 'じー',
          isTrivial: false,
          isForeignScript: true,
        ),
        RubyAlignedSpan(text: 'パ', pronunciation: 'ぱ', isTrivial: true),
        RubyAlignedSpan(text: 'ン', pronunciation: 'ん', isTrivial: true),
      ];
    }
    if (key == '有機EL|ゆうきいーえる') {
      return fine
          ? const [
              RubyAlignedSpan(text: '有', pronunciation: 'ゆう', isTrivial: false),
              RubyAlignedSpan(text: '機', pronunciation: 'き', isTrivial: false),
              RubyAlignedSpan(
                text: 'EL',
                pronunciation: 'いーえる',
                isTrivial: false,
                isForeignScript: true,
              ),
            ]
          : const [
              RubyAlignedSpan(
                text: '有機',
                pronunciation: 'ゆうき',
                isTrivial: false,
              ),
              RubyAlignedSpan(
                text: 'EL',
                pronunciation: 'いーえる',
                isTrivial: false,
                isForeignScript: true,
              ),
            ];
    }
    if (key == 'A|えー') {
      return const [
        RubyAlignedSpan(
          text: 'Ⓐ',
          pronunciation: 'えー',
          isTrivial: false,
          isForeignScript: true,
        ),
      ];
    }
    if (key == 'km|きろめーとる') {
      return const [
        RubyAlignedSpan(
          text: '㎞',
          pronunciation: 'きろめーとる',
          isTrivial: false,
          isForeignScript: true,
        ),
      ];
    }
    return const [];
  }
}

/// The upstream `DEFAULT_CONFIG`.
const RubyRenderConfig _defaultConfig = RubyRenderConfig();

RubyFlow _render(
  List<RubyToken> tokens,
  RubyAlignmentProvider provider, {
  RubyRenderConfig config = _defaultConfig,
  String trailingWhitespace = '',
}) => renderRubyTokens(
  tokens,
  config,
  provider,
  trailingWhitespace: trailingWhitespace,
);

String _plain(RubyFlow flow) => rubyFlowToPlainText(flow);

RubyToken _token(
  String surface,
  List<RubyPronPart> parts, {
  String leadingWhitespace = '',
  String? normalizedSurface,
  bool isSemiotic = false,
}) => RubyToken(
  leadingWhitespace: leadingWhitespace,
  surface: surface,
  normalizedSurface: normalizedSurface,
  isSemiotic: isSemiotic,
  pronParts: parts,
);

RubyPronPart _part(
  String pronunciation, {
  bool hasAccent = false,
  bool phraseStart = false,
  int accentType = 0,
  bool? isForeignScript,
}) => RubyPronPart(
  pronunciation: pronunciation,
  hasAccent: hasAccent,
  phraseStart: phraseStart,
  accentType: accentType,
  isForeignScript: isForeignScript,
);

RubySegment _seg(String base, [List<RubyRun>? ruby]) => RubySegment(base, ruby);

RubyRun _run(String text, {bool ps = false, bool dp = false}) =>
    RubyRun(text, phraseStart: ps, downPitch: dp);

void main() {
  test('renders tokens with whitespace into a segment flow', () {
    final tokens = [
      _token(
        '３月',
        [_part('さんがつ')],
        leadingWhitespace: ' ',
        normalizedSurface: '3月',
        isSemiotic: true,
      ),
      _token('は', [_part('は')]),
    ];
    final provider = _FakeProvider({
      '3月|さんがつ': const [
        RubyAlignedSpan(text: '３月', pronunciation: 'さんがつ', isTrivial: false),
      ],
      'は|は': const [
        RubyAlignedSpan(text: 'は', pronunciation: 'は', isTrivial: true),
      ],
    });

    final flow = _render(tokens, provider, trailingWhitespace: ' ');
    expect(flow, [
      ' ',
      _seg('３月', [_run('さんがつ')]),
      _seg('は'),
      ' ',
    ]);
    expect(_plain(flow), ' ３月(さんがつ)は ');
  });

  test('omits ruby on trivial kana and annotates non-trivial spans', () {
    final tokens = [
      _token('晴れ', [_part('はれ')]),
      _token('でした', [_part('でした')]),
    ];
    final provider = _FakeProvider({
      '晴れ|はれ': const [
        RubyAlignedSpan(text: '晴', pronunciation: 'は', isTrivial: false),
        RubyAlignedSpan(text: 'れ', pronunciation: 'れ', isTrivial: true),
      ],
      'でした|でした': const [
        RubyAlignedSpan(text: 'でした', pronunciation: 'でした', isTrivial: true),
      ],
    });

    final flow = _render(tokens, provider);
    expect(flow, [
      _seg('晴', [_run('は')]),
      _seg('れ'),
      _seg('でした'),
    ]);
    expect(_plain(flow), '晴(は)れでした');
  });

  test('omits stray spaces when sil-* pauses are hidden', () {
    final tokens = [
      _token('、', [_part('sil-p')]),
      _token('日曜日、', [_part('にちようび'), _part('sil-p')]),
    ];
    final provider = _FakeProvider({});

    // Pure pause tokens get no ruby; multi-part tokens have no trailing
    // separator space when the pause renders nothing.
    final flow = _render(
      tokens,
      provider,
      config: const RubyRenderConfig(pauseRenderMode: RubyPauseRenderMode.none),
    );
    expect(flow, [
      _seg('、'),
      _seg('日曜日、', [_run('にちようび')]),
    ]);
    expect(_plain(flow), '、日曜日、(にちようび)');
  });

  test('formats pauses as symbols or verbatim when selected', () {
    final tokens = [
      _token('<img src=x onerror=alert(1)>', [
        _part('sil-s'),
      ], leadingWhitespace: ' \n '),
    ];
    final provider = _FakeProvider({});

    final symbol = _render(
      tokens,
      provider,
      config: const RubyRenderConfig(
        pauseRenderMode: RubyPauseRenderMode.symbol,
      ),
    );
    expect(symbol, [
      ' \n ',
      _seg('<img src=x onerror=alert(1)>', [_run('⏸️')]),
    ]);
    expect(_plain(symbol), ' \n <img src=x onerror=alert(1)>(⏸️)');

    final verbatim = _render(
      tokens,
      provider,
      config: const RubyRenderConfig(
        pauseRenderMode: RubyPauseRenderMode.verbatim,
      ),
    );
    expect(_plain(verbatim), ' \n <img src=x onerror=alert(1)>(sil-s)');
  });

  test('omits ∅ empty pronunciations, even with pitch enabled', () {
    final tokens = [
      _token('ジャン', [
        _part('じゃん', hasAccent: true, phraseStart: true, accentType: 1),
      ]),
      _token('＝', [_part('∅', hasAccent: true, phraseStart: true)]),
      _token(
        '１ー２',
        [_part('いち'), _part('∅'), _part('に')],
        normalizedSurface: '1-2',
        isSemiotic: true,
      ),
    ];
    final provider = _FakeProvider({
      'ジャン|じゃん': const [
        RubyAlignedSpan(text: 'ジャン', pronunciation: 'じゃん', isTrivial: true),
      ],
    });

    final flow = _render(
      tokens,
      provider,
      config: const RubyRenderConfig(displayPitchAccents: true),
    );
    expect(flow, [
      _seg('ジャン', [_run('じゃ', ps: true, dp: true), _run('ん')]),
      _seg('＝'),
      _seg('１ー２', [_run('いち'), _run(' '), _run('に')]),
    ]);
    expect(_plain(flow), 'ジャン(^じゃ!ん)＝１ー２(いち に)');
  });

  test('omits * unknown pronunciations, preserving literal * surfaces', () {
    final tokens = [
      _token('😀', [_part('*', hasAccent: true, phraseStart: true)]),
      _token('*', [_part('*')]),
      _token(
        '１？２',
        [_part('いち'), _part('*'), _part('に')],
        normalizedSurface: '1?2',
        isSemiotic: true,
      ),
    ];
    final provider = _FakeProvider({});

    for (final mode in [RubyPronCompareMode.strict, RubyPronCompareMode.all]) {
      final flow = _render(
        tokens,
        provider,
        config: RubyRenderConfig(
          pronCompareMode: mode,
          displayPitchAccents: true,
        ),
      );
      expect(flow, [
        _seg('😀'),
        _seg('*'),
        _seg('１？２', [_run('いち'), _run(' '), _run('に')]),
      ]);
      expect(_plain(flow), '😀*１？２(いち に)');
    }
  });

  test('renders pitch markers on moras without inner annotations', () {
    final tokens = [
      _token('ビール', [
        _part('びーる', hasAccent: true, phraseStart: true, accentType: 1),
      ]),
    ];
    final provider = _FakeProvider({
      'ビール|びーる': const [
        RubyAlignedSpan(text: 'ビ', pronunciation: 'び', isTrivial: true),
        RubyAlignedSpan(text: 'ー', pronunciation: 'ー', isTrivial: true),
        RubyAlignedSpan(text: 'ル', pronunciation: 'る', isTrivial: true),
      ],
    });

    final flow = _render(
      tokens,
      provider,
      config: const RubyRenderConfig(
        pronCompareMode: RubyPronCompareMode.fuzzy,
        displayPitchAccents: true,
      ),
    );
    expect(flow, [
      _seg('ビ', [_run('び', ps: true, dp: true)]),
      _seg('ー'),
      _seg('ル'),
    ]);
  });

  test(
    'handles multi-subnode semiotic tokens and toggles annotateSemiotics',
    () {
      final tokens = [
        _token(
          '３月１日',
          [
            _part('さんがつ', hasAccent: true, phraseStart: true, accentType: 1),
            _part('ついたち', hasAccent: true, accentType: 4),
          ],
          normalizedSurface: '3月1日',
          isSemiotic: true,
        ),
        _token('祝日', [_part('しゅくじつ')]),
      ];
      final provider = _FakeProvider({
        '3月1日|さんがつついたち': const [
          RubyAlignedSpan(text: '３月', pronunciation: 'さんがつ', isTrivial: false),
          RubyAlignedSpan(text: '１日', pronunciation: 'ついたち', isTrivial: false),
        ],
        '祝日|しゅくじつ': const [
          RubyAlignedSpan(text: '祝日', pronunciation: 'しゅくじつ', isTrivial: false),
        ],
      });

      final annotated = _render(
        tokens,
        provider,
        config: const RubyRenderConfig(displayPitchAccents: true),
      );
      expect(annotated, [
        _seg('３月', [
          _run('さ', ps: true, dp: true),
          _run('ん'),
          _run('が'),
          _run('つ'),
        ]),
        _seg('１日', [_run('つ'), _run('い'), _run('た'), _run('ち', dp: true)]),
        _seg('祝日', [_run('しゅくじつ')]),
      ]);
      expect(_plain(annotated), '３月(^さ!んがつ)１日(ついたち!)祝日(しゅくじつ)');

      final unannotated = _render(
        tokens,
        provider,
        config: const RubyRenderConfig(
          annotateSemiotics: false,
          displayPitchAccents: true,
        ),
      );
      expect(unannotated, [
        _seg('３月１日'),
        _seg('祝日', [_run('しゅくじつ')]),
      ]);
      expect(_plain(unannotated), '３月１日祝日(しゅくじつ)');
    },
  );

  test('katakanizes foreign-script ruby while keeping Japanese and '
      'semiotics in hiragana', () {
    final tokens = [
      _token('Google', [
        _part(
          'ぐーぐる',
          hasAccent: true,
          phraseStart: true,
          accentType: 1,
          isForeignScript: true,
        ),
      ]),
      _token('Shake', [
        _part(
          'しぇいく',
          hasAccent: true,
          phraseStart: true,
          accentType: 1,
          isForeignScript: true,
        ),
      ], leadingWhitespace: ' '),
      _token('Tシャツ', [_part('てぃーしゃつ')], leadingWhitespace: ' '),
      _token(
        '10:30 AM',
        [_part('ごぜん'), _part('じゅうじ'), _part('さんじゅっぷん')],
        leadingWhitespace: ' ',
        isSemiotic: true,
      ),
      _token('東京', [_part('とうきょう')], leadingWhitespace: ' '),
    ];
    final provider = _FakeProvider({
      'Google|ぐーぐる': const [
        RubyAlignedSpan(
          text: 'Google',
          pronunciation: 'ぐーぐる',
          isTrivial: false,
          isForeignScript: true,
        ),
      ],
      'Shake|しぇいく': const [
        RubyAlignedSpan(
          text: 'Shake',
          pronunciation: 'しぇいく',
          isTrivial: false,
          isForeignScript: true,
        ),
      ],
      'Tシャツ|てぃーしゃつ': const [
        RubyAlignedSpan(
          text: 'T',
          pronunciation: 'てぃー',
          isTrivial: false,
          isForeignScript: true,
        ),
        RubyAlignedSpan(text: 'シャツ', pronunciation: 'しゃつ', isTrivial: true),
      ],
      '東京|とうきょう': const [
        RubyAlignedSpan(text: '東京', pronunciation: 'とうきょう', isTrivial: false),
      ],
    });

    expect(
      _plain(_render(tokens, provider)),
      'Google(グーグル) Shake(シェイク) T(ティー)シャツ '
      '10:30 AM(ごぜん じゅうじ さんじゅっぷん) 東京(とうきょう)',
    );

    // With pitch (verifies Katakana digraph mora splitting on シェ).
    expect(
      _plain(
        _render(
          tokens,
          provider,
          config: const RubyRenderConfig(displayPitchAccents: true),
        ),
      ),
      'Google(^グ!ーグル) Shake(^シェ!イク) T(ティー)シャツ '
      '10:30 AM(ごぜん じゅうじ さんじゅっぷん) 東京(とうきょう)',
    );
  });

  test('serializes newline-preserving plain text', () {
    final tokens = [
      _token(
        '３月',
        [_part('さんがつ', hasAccent: true, phraseStart: true, accentType: 1)],
        normalizedSurface: '3月',
        isSemiotic: true,
      ),
      _token('１日', [_part('ついたち')], normalizedSurface: '1日', isSemiotic: true),
      _token('は', [_part('は')]),
      _token('晴れ', [_part('はれ')], leadingWhitespace: '\n\n'),
      _token('でした', [_part('でした')]),
    ];
    final provider = _FakeProvider({
      '3月|さんがつ': const [
        RubyAlignedSpan(text: '３月', pronunciation: 'さんがつ', isTrivial: false),
      ],
      '1日|ついたち': const [
        RubyAlignedSpan(text: '１日', pronunciation: 'ついたち', isTrivial: false),
      ],
      'は|は': const [
        RubyAlignedSpan(text: 'は', pronunciation: 'は', isTrivial: true),
      ],
      '晴れ|はれ': const [
        RubyAlignedSpan(text: '晴', pronunciation: 'は', isTrivial: false),
        RubyAlignedSpan(text: 'れ', pronunciation: 'れ', isTrivial: true),
      ],
      'でした|でした': const [
        RubyAlignedSpan(text: 'でした', pronunciation: 'でした', isTrivial: true),
      ],
    });

    expect(
      _plain(_render(tokens, provider, trailingWhitespace: '\n')),
      '３月(さんがつ)１日(ついたち)は\n\n晴(は)れでした\n',
    );
    expect(
      _plain(
        _render(
          tokens,
          provider,
          config: const RubyRenderConfig(annotateSemiotics: false),
        ),
      ),
      '３月１日は\n\n晴(は)れでした',
    );

    // Pitch markers serialize with ^/! around the marked moras; arbitrary
    // surface text is kept verbatim (no HTML to escape here).
    final pitchTokens = [
      tokens[0],
      _token('<a&"b">', [
        _part('えー', isForeignScript: true),
      ], leadingWhitespace: ' '),
    ];
    expect(
      _plain(
        _render(
          pitchTokens,
          provider,
          config: const RubyRenderConfig(displayPitchAccents: true),
        ),
      ),
      '３月(^さ!んがつ) <a&"b">(エー)',
    );
  });

  test('accumulates subnode slices into one ruby per aligned span', () {
    final tokens = [
      _token('㍿テスト', [
        _part('かぶしき', hasAccent: true, phraseStart: true),
        _part('がいしゃ', hasAccent: true, accentType: 1),
        _part('てすと', hasAccent: true, phraseStart: true, accentType: 1),
      ], normalizedSurface: '株式会社テスト'),
    ];
    final provider = _FakeProvider({
      '株式会社テスト|かぶしきがいしゃてすと': const [
        RubyAlignedSpan(text: '㍿', pronunciation: 'かぶしきがいしゃ', isTrivial: false),
        RubyAlignedSpan(text: 'テスト', pronunciation: 'てすと', isTrivial: true),
      ],
    });

    final noPitch = _render(tokens, provider);
    expect(noPitch, [
      _seg('㍿', [_run('かぶしき'), _run(' '), _run('がいしゃ')]),
      _seg('テスト'),
    ]);
    expect(_plain(noPitch), '㍿(かぶしき がいしゃ)テスト');

    final withPitch = _render(
      tokens,
      provider,
      config: const RubyRenderConfig(displayPitchAccents: true),
    );
    expect(withPitch, [
      _seg('㍿', [
        _run('か', ps: true),
        _run('ぶ'),
        _run('し'),
        _run('き'),
        _run(' '),
        _run('が', dp: true),
        _run('い'),
        _run('しゃ'),
      ]),
      _seg('テスト', [_run('て', ps: true, dp: true), _run('す'), _run('と')]),
    ]);
    expect(_plain(withPitch), '㍿(^かぶしき が!いしゃ)テスト(^て!すと)');
  });

  test('preserves spaces around line breaks in whitespace', () {
    final tokens = [
      _token('東京', [_part('とうきょう')]),
      _token('大阪', [_part('おおさか')], leadingWhitespace: ' \n  '),
    ];
    final provider = _FakeProvider({
      '東京|とうきょう': const [
        RubyAlignedSpan(text: '東京', pronunciation: 'とうきょう', isTrivial: false),
      ],
      '大阪|おおさか': const [
        RubyAlignedSpan(text: '大阪', pronunciation: 'おおさか', isTrivial: false),
      ],
    });

    final flow = _render(tokens, provider, trailingWhitespace: '  \n ');
    expect(flow, [
      _seg('東京', [_run('とうきょう')]),
      ' \n  ',
      _seg('大阪', [_run('おおさか')]),
      '  \n ',
    ]);
    expect(_plain(flow), '東京(とうきょう) \n  大阪(おおさか)  \n ');
  });

  test('supports fineGrained, Show all, and per-span foreign scripts', () {
    final provider = _FineProvider();

    final sentence = [
      _token('今日', [_part('きょう')]),
      _token('東京', [_part('とうきょう')]),
      _token('へ', [_part('へ')]),
      _token('行く', [_part('いく')]),
    ];

    // Strict + fine-grained (default): jukujikun grouped, multi-kanji split.
    expect(
      _plain(
        _render(
          sentence,
          provider,
          config: const RubyRenderConfig(fineGrained: true),
        ),
      ),
      '今日(きょう)東(とう)京(きょう)へ行(い)く',
    );
    // Strict + coarse: multi-kanji grouped.
    expect(
      _plain(
        _render(
          sentence,
          provider,
          config: const RubyRenderConfig(fineGrained: false),
        ),
      ),
      '今日(きょう)東京(とうきょう)へ行(い)く',
    );
    // Show all + fine-grained ON vs OFF.
    expect(
      _plain(
        _render(
          sentence,
          provider,
          config: const RubyRenderConfig(
            pronCompareMode: RubyPronCompareMode.all,
            fineGrained: true,
          ),
        ),
      ),
      '今日(きょう)東(とう)京(きょう)へ(へ)行(い)く(く)',
    );
    expect(
      _plain(
        _render(
          sentence,
          provider,
          config: const RubyRenderConfig(
            pronCompareMode: RubyPronCompareMode.all,
            fineGrained: false,
          ),
        ),
      ),
      '今日(きょう)東京(とうきょう)へ(へ)行く(いく)',
    );

    // Gパン in Show all: fine-grained keeps Katakana on G and Hiragana on
    // パン (per-span isForeignScript).
    final gpan = [
      _token('Gパン', [_part('じーぱん', isForeignScript: false)]),
    ];
    expect(
      _plain(
        _render(
          gpan,
          provider,
          config: const RubyRenderConfig(
            pronCompareMode: RubyPronCompareMode.all,
            fineGrained: true,
          ),
        ),
      ),
      'G(ジー)パン(ぱん)',
    );
    expect(
      _plain(
        _render(
          gpan,
          provider,
          config: const RubyRenderConfig(
            pronCompareMode: RubyPronCompareMode.all,
            fineGrained: false,
          ),
        ),
      ),
      'Gパン(じーぱん)',
    );

    // 有機EL + Ⓐ + ㎞ + ㎡ (mixed foreign + Japanese subnodes).
    final symbols = [
      _token('有機EL', [_part('ゆうきいーえる', isForeignScript: false)]),
      _token(
        'Ⓐ',
        [_part('えー', isForeignScript: true)],
        leadingWhitespace: ' ',
        normalizedSurface: 'A',
      ),
      _token(
        '㎞',
        [_part('きろめーとる', isForeignScript: true)],
        leadingWhitespace: ' ',
        normalizedSurface: 'km',
      ),
      _token(
        '㎡',
        [
          _part('えむ', isForeignScript: true),
          _part('の に じょー', isForeignScript: false),
        ],
        leadingWhitespace: ' ',
        normalizedSurface: 'm²',
      ),
    ];
    expect(
      _plain(
        _render(
          symbols,
          provider,
          config: const RubyRenderConfig(fineGrained: true),
        ),
      ),
      '有(ゆう)機(き)EL(イーエル) Ⓐ(エー) ㎞(キロメートル) ㎡(エム の に じょー)',
    );
    expect(
      _plain(
        _render(
          symbols,
          provider,
          config: const RubyRenderConfig(fineGrained: false),
        ),
      ),
      '有機(ゆうき)EL(イーエル) Ⓐ(エー) ㎞(キロメートル) ㎡(エム の に じょー)',
    );
  });
}
