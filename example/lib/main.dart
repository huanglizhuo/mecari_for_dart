// Mecari — Flutter example app for package:mecari_for_dart.
//
// Replicates the upstream web demo: pick a model, type Japanese text, and
// see furigana (ruby) with optional pitch-accent markers. The output
// toolbar mirrors the web demo's controls (trivial-kana mode,
// equivalences, pauses, pitch accents, copy).
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, rootBundle;
import 'package:mecari_for_dart/mecari_for_dart.dart';

import 'model_loader.dart';
import 'ruby/ruby_model.dart';
import 'ruby/ruby_view.dart';

/// The demo sentence of the upstream web demo.
const String kDefaultInput = '３月１日は日曜日で祝日晴れの日でした';

/// Friendly labels for the model switcher (mirroring the web demo pills).
const Map<MecariModel, String> kModelLabels = {
  MecariModel.readings: 'Readings',
  MecariModel.readingsPitch: 'Readings + Pitch',
  MecariModel.prons: 'Pronunciations',
  MecariModel.pronsPitch: 'Pronunciations + Pitch',
  MecariModel.tenji: 'Tenji',
};

/// Values of the "Trivial kana" dropdown (the web demo's `ruby_prons`
/// select). `custom` is not selectable; it is derived from the
/// equivalences checkboxes.
enum _TrivialKana { strict, fuzzy, all }

void main() {
  runApp(const MecariExampleApp());
}

class MecariExampleApp extends StatelessWidget {
  const MecariExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mecari',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Mecari? _mecari;
  MecariModel _model = MecariModel.readingsPitch;
  MecariModel? _loadingModel;
  MecariAnalysis? _analysis;
  String? _error;
  late final TextEditingController _controller;
  Timer? _debounce;
  int _seq = 0;

  // Model loads, analyses, batch alignments and engine disposal share this
  // serialization chain. The engine rejects model changes and disposal while
  // any async analysis or alignment is pending.
  Future<void>? _engineWork;

  // Ruby rendering options (the web demo toolbar, see index.html).
  _TrivialKana _trivialKana = _TrivialKana.strict;
  bool _equivalencesExpanded = false;
  bool _vowelEqChoonpu = false;
  bool _haEqWa = false;
  bool _heEqE = false;
  bool _woEqO = false;
  RubyPauseRenderMode _pauses = RubyPauseRenderMode.none;
  bool _showPitch = true;

  // The rendered ruby output of the current analysis, plus its plain-text
  // form for the copy button.
  RubyFlow? _flow;
  List<List<AlignedSpan>?>? _alignments;
  String _plainText = '';
  bool _copied = false;
  Timer? _copyFeedbackTimer;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: kDefaultInput);
    _controller.addListener(_onInputChanged);
    _bootstrap();
  }

  @override
  void dispose() {
    _copyFeedbackTimer?.cancel();
    _debounce?.cancel();
    _controller.dispose();
    final analysis = _analysis;
    final engine = _mecari;
    final engineWork = _engineWork;

    void release() {
      analysis?.dispose();
      engine?.dispose();
    }

    if (engineWork != null) {
      // Analysis and alignment hold native handles until their async work
      // settles. Queued operations check mounted before touching the engine.
      unawaited(engineWork.then((_) => release(), onError: (_) => release()));
    } else {
      release();
    }
    super.dispose();
  }

  /// Creates the engine, loads the pronunciation aligner, then analyzes the
  /// initial input (which loads the default model on demand).
  Future<void> _bootstrap() async {
    try {
      final mecari = await Mecari.create();
      final aligner = await rootBundle.load(
        'assets/models/$pronAlignerFileName',
      );
      mecari.loadPronAligner(
        aligner.buffer.asUint8List(
          aligner.offsetInBytes,
          aligner.lengthInBytes,
        ),
      );
      if (!mounted) {
        mecari.dispose();
        return;
      }
      setState(() => _mecari = mecari);
      await _rerun();
    } catch (e) {
      if (mounted) setState(() => _error = _messageOf(e));
    }
  }

  void _onInputChanged() {
    // Debounced live analysis, like the web demo.
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), _rerun);
  }

  void _selectModel(MecariModel model) {
    if (model == _model) return;
    setState(() {
      _model = model;
      _error = null;
    });
    _rerun();
  }

  Future<void> _enqueue(Future<void> Function() operation) {
    Future<void> run() => operation();
    final previous = _engineWork;
    final pending = previous == null
        ? run()
        : previous.then((_) => run(), onError: (_) => run());
    _engineWork = pending;
    return pending;
  }

  /// Queues analysis behind earlier engine work and loads the selected model.
  Future<void> _rerun() {
    _debounce?.cancel();
    final mecari = _mecari;
    if (mecari == null) return Future<void>.value();
    final seq = ++_seq;
    return _enqueue(() => _runAnalysis(mecari, seq));
  }

  Future<void> _runAnalysis(Mecari mecari, int seq) async {
    if (seq != _seq || !mounted) return;
    final old = _analysis;
    MecariAnalysis? next;
    Object? error;
    (RubyFlow?, String, List<List<AlignedSpan>?>?)? rendered;
    try {
      await _ensureModelLoaded(mecari, _model);
      if (seq != _seq || !mounted) return;
      // The old result stays alive through model loading, then is released
      // immediately before the replacement analysis starts.
      old?.dispose();
      final text = _controller.text;
      if (text.trim().isNotEmpty) {
        next = await mecari.analyzeAsync(text, model: _model);
        if (seq != _seq || !mounted) {
          next.dispose();
          next = null;
          return;
        }
        rendered = await _renderRuby(mecari, next, _rubyConfig());
      }
    } catch (e) {
      error = e;
    }
    if (seq != _seq || !mounted) {
      next?.dispose();
      return;
    }
    old?.dispose();
    setState(() {
      _analysis = next;
      _flow = rendered?.$1;
      _plainText = rendered?.$2 ?? '';
      _alignments = rendered?.$3;
      _error = error == null ? null : _messageOf(error);
    });
  }

  /// Loads [model] through the platform model source and unloads every other
  /// model. [_enqueue] keeps this serialized with analysis and alignment.
  Future<void> _ensureModelLoaded(Mecari mecari, MecariModel model) async {
    if (!mounted) return;
    if (mecari.hasModel(model)) {
      _unloadOtherModels(mecari, model);
      return;
    }
    setState(() => _loadingModel = model);
    try {
      await loadMecariModel(mecari, model);
      // A failed switch leaves the previous working model loaded.
      _unloadOtherModels(mecari, model);
    } finally {
      if (mounted) setState(() => _loadingModel = null);
    }
  }

  /// Unloads every loaded model except [model] — the switch invariant that
  /// keeps a single model (tens of MiB each) in memory.
  void _unloadOtherModels(Mecari mecari, MecariModel model) {
    for (final other in MecariModel.values) {
      if (other == model) continue;
      if (mecari.hasModel(other)) mecari.unloadModel(other);
    }
  }

  /// Builds the render config from the toolbar state (upstream
  /// `readRubyRenderConfig`: any equivalence checkbox switches the strict
  /// dropdown into custom mode; pitch markers require a pitch model).
  RubyRenderConfig _rubyConfig() => RubyRenderConfig(
    pronCompareMode: switch (_trivialKana) {
      _TrivialKana.fuzzy => RubyPronCompareMode.fuzzy,
      _TrivialKana.all => RubyPronCompareMode.all,
      _TrivialKana.strict =>
        (_vowelEqChoonpu || _haEqWa || _heEqE || _woEqO)
            ? RubyPronCompareMode.custom
            : RubyPronCompareMode.strict,
    },
    vowelEqChoonpu: _vowelEqChoonpu,
    haEqWa: _haEqWa,
    heEqE: _heEqE,
    woEqO: _woEqO,
    pauseRenderMode: _pauses,
    displayPitchAccents: _model.hasPitchAccent && _showPitch,
  );

  /// Batch-aligns [analysis], then builds its ruby flow with one config.
  Future<(RubyFlow?, String, List<List<AlignedSpan>?>?)> _renderRuby(
    Mecari mecari,
    MecariAnalysis analysis,
    RubyRenderConfig config,
  ) async {
    if (analysis.tokens.isEmpty) return (null, '', null);
    final alignments = await mecari.alignAllTokensAsync(
      analysis,
      options: rubyPronCompareOptions(config),
    );
    final flow = renderRubyTokens(
      [for (final token in analysis.tokens) RubyToken.fromMecari(token)],
      config,
      MecariRubyAlignmentProvider(mecari, analysis, alignments),
      trailingWhitespace: analysis.trailingWhitespace,
    );
    return (flow, rubyFlowToPlainText(flow), alignments);
  }

  /// Re-aligns and re-renders after a toolbar change.
  Future<void> _updateRuby() {
    return _enqueue(() async {
      if (!mounted) return;
      final mecari = _mecari;
      final analysis = _analysis;
      final seq = _seq;
      if (mecari == null || analysis == null) {
        setState(() {
          _flow = null;
          _alignments = null;
          _plainText = '';
        });
        return;
      }
      try {
        final rendered = await _renderRuby(mecari, analysis, _rubyConfig());
        if (!mounted || seq != _seq || analysis != _analysis) return;
        setState(() {
          _flow = rendered.$1;
          _plainText = rendered.$2;
          _alignments = rendered.$3;
        });
      } catch (e) {
        if (mounted && seq == _seq) {
          setState(() => _error = _messageOf(e));
        }
      }
    });
  }

  void _onRubyOptionChanged() {
    setState(() {});
    unawaited(_updateRuby());
  }

  /// Copies the plain-text form of the output (upstream
  /// `rubyDomToPlainText` format) and shows feedback briefly.
  Future<void> _copyOutput() async {
    try {
      await Clipboard.setData(ClipboardData(text: _plainText));
    } catch (e) {
      if (mounted) setState(() => _error = 'Failed to copy output: $e');
      return;
    }
    if (!mounted) return;
    _copyFeedbackTimer?.cancel();
    setState(() => _copied = true);
    _copyFeedbackTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  static String _messageOf(Object error) => switch (error) {
    MecariException e => e.message,
    _ => error.toString(),
  };

  @override
  Widget build(BuildContext context) {
    assert(
      _alignments == null || _alignments!.length == _analysis!.tokens.length,
    );
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Mecari')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final model in MecariModel.values)
                ChoiceChip(
                  label: Text(kModelLabels[model]!),
                  selected: model == _model,
                  onSelected: (_) => _selectModel(model),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text('Input', style: theme.textTheme.labelLarge),
              const Spacer(),
              TextButton(
                onPressed: _controller.clear,
                child: const Text('Clear'),
              ),
            ],
          ),
          TextField(
            controller: _controller,
            maxLines: 3,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              hintText: '日本語のテキストを入力してください…',
            ),
          ),
          if (_mecari == null || _loadingModel != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _mecari == null
                        ? 'Loading Mecari engine…'
                        : _loadingModel == MecariModel.readingsPitch
                        ? 'Loading ${_loadingModel!.id}.bin…'
                        : 'Downloading ${_loadingModel!.id}.bin.xz…',
                  ),
                ],
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          if (_flow != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _rubyToolbar(theme),
                    const SizedBox(height: 8),
                    SizedBox(height: 420, child: RubyFlowList(flow: _flow!)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// The output toolbar: the web demo's controls (index.html
  /// `ruby-toolbar`).
  Widget _rubyToolbar(ThemeData theme) {
    final fieldLabel = theme.textTheme.labelMedium;
    final isStrict = _trivialKana == _TrivialKana.strict;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Trivial kana', style: fieldLabel),
                const SizedBox(width: 6),
                DropdownButton<_TrivialKana>(
                  value: _trivialKana,
                  items: const [
                    DropdownMenuItem(
                      value: _TrivialKana.strict,
                      child: Text('Omit strict'),
                    ),
                    DropdownMenuItem(
                      value: _TrivialKana.fuzzy,
                      child: Text('Omit fuzzy'),
                    ),
                    DropdownMenuItem(
                      value: _TrivialKana.all,
                      child: Text('Show all'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value == null || value == _trivialKana) return;
                    _trivialKana = value;
                    _onRubyOptionChanged();
                  },
                ),
              ],
            ),
            // The equivalences only apply in strict mode (web demo).
            Visibility(
              visible: isStrict,
              child: TextButton(
                onPressed: () => setState(
                  () => _equivalencesExpanded = !_equivalencesExpanded,
                ),
                child: const Text('Equivalences'),
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Pauses', style: fieldLabel),
                const SizedBox(width: 6),
                DropdownButton<RubyPauseRenderMode>(
                  value: _pauses,
                  items: const [
                    DropdownMenuItem(
                      value: RubyPauseRenderMode.none,
                      child: Text('Hide'),
                    ),
                    DropdownMenuItem(
                      value: RubyPauseRenderMode.symbol,
                      child: Text('Symbol (⏸)'),
                    ),
                    DropdownMenuItem(
                      value: RubyPauseRenderMode.verbatim,
                      child: Text('Verbatim'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value == null || value == _pauses) return;
                    _pauses = value;
                    _onRubyOptionChanged();
                  },
                ),
              ],
            ),
            if (_model.hasPitchAccent)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Checkbox(
                    value: _showPitch,
                    onChanged: (value) {
                      _showPitch = value ?? false;
                      _onRubyOptionChanged();
                    },
                  ),
                  const Text('Pitch accents'),
                ],
              ),
            TextButton(
              onPressed: _copyOutput,
              child: Text(_copied ? 'Copied!' : 'Copy'),
            ),
          ],
        ),
        if (isStrict && _equivalencesExpanded)
          Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Treat as trivial:', style: fieldLabel),
                _equivCheck('[あいうえお] ≈ ー', _vowelEqChoonpu, (v) {
                  _vowelEqChoonpu = v ?? false;
                  _onRubyOptionChanged();
                }),
                _equivCheck('は ≈ わ', _haEqWa, (v) {
                  _haEqWa = v ?? false;
                  _onRubyOptionChanged();
                }),
                _equivCheck('へ ≈ え', _heEqE, (v) {
                  _heEqE = v ?? false;
                  _onRubyOptionChanged();
                }),
                _equivCheck('を ≈ お', _woEqO, (v) {
                  _woEqO = v ?? false;
                  _onRubyOptionChanged();
                }),
              ],
            ),
          ),
      ],
    );
  }

  Widget _equivCheck(String label, bool value, ValueChanged<bool?> onChanged) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Checkbox(value: value, onChanged: onChanged),
        Text(label),
      ],
    );
  }
}
