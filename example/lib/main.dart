// Mecari — Flutter example app for package:mecari_for_dart.
//
// Replicates the upstream web demo: pick a model, type Japanese text, and
// see furigana (ruby) with optional pitch-accent markers. The output
// toolbar mirrors the web demo's controls (trivial-kana mode,
// equivalences, pauses, pitch accents, copy).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, rootBundle;
import 'package:mecari_for_dart/mecari_for_dart.dart';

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

  // The in-flight (or last completed) model load; loads are chained onto
  // it because the engine throws StateError on concurrent calls while an
  // async load is in progress. It is also the future State.dispose waits
  // for before releasing the engine.
  Future<void>? _modelLoad;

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
    _analysis?.dispose();
    final engine = _mecari;
    final modelLoad = _modelLoad;
    if (engine != null && modelLoad != null) {
      // A model load may still be in flight — the engine rejects concurrent
      // calls while it runs, so it cannot be disposed here. Release it once
      // the recorded load settled, on both the success and the failure
      // path (this also covers loads still queued behind it); the engine
      // finalizer is only the fallback, never the plan.
      unawaited(
        modelLoad.then(
          (_) => engine.dispose(),
          onError: (_) => engine.dispose(),
        ),
      );
    } else {
      engine?.dispose();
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

  /// Re-runs the analysis for the current input and model, loading the model
  /// on first use and disposing the previous analysis.
  Future<void> _rerun() async {
    _debounce?.cancel();
    final mecari = _mecari;
    if (mecari == null) return;
    final seq = ++_seq;
    final old = _analysis;
    MecariAnalysis? next;
    Object? error;
    try {
      await _ensureModelLoaded(mecari, _model);
      // Bailing out here means a newer rerun took over (it disposes the
      // old analysis itself) or the page is gone (State.dispose released
      // the current analysis); nothing may be analyzed afterwards.
      if (seq != _seq || !mounted) return;
      // The old analysis is released only now — after the model load
      // completed and this rerun is still the current one — and right
      // before the new analyze, so two long-text results never overlap.
      // If the analyze below fails, the old result is already gone and
      // only the error is shown.
      old?.dispose();
      final text = _controller.text;
      if (text.trim().isNotEmpty) {
        next = mecari.analyze(text, model: _model);
      }
    } catch (e) {
      error = e;
    }
    if (seq != _seq || !mounted) {
      next?.dispose();
      return;
    }
    // A model-load failure jumps here before the dispose above, with the
    // old analysis still alive; release it before the setState below drops
    // the reference (dispose is idempotent, so the success path — which
    // already disposed it — is unaffected).
    old?.dispose();
    // Render the ruby flow while the new analysis is still alive.
    RubyFlow? flow;
    var plainText = '';
    if (next != null) {
      final rendered = _renderRuby(mecari, next);
      flow = rendered.$1;
      plainText = rendered.$2;
    }
    setState(() {
      // On failure (`next == null`) this clears the state that referenced
      // the disposed old analysis and its flow, so toolbar callbacks can
      // no longer align against it; only the error is shown.
      _analysis = next;
      _flow = flow;
      _plainText = plainText;
      _error = error == null ? null : _messageOf(error);
    });
  }

  /// Loads [model] from the bundled assets the first time it is selected
  /// and unloads every other model, so only the selected model stays in
  /// memory.
  ///
  /// The assets hold the uncompressed `<id>.bin` files (populated by
  /// `tool/fetch_models.sh`; xz decoding would dominate the load time), so
  /// the load is fast and `loadModelAsync` keeps it off the UI isolate.
  /// Loads are serialized: the engine throws `StateError` on any other
  /// call while an async load is in progress, so each load is chained onto
  /// the previous one (whose failure must not block the next). The other
  /// models are unloaded only after [model] itself loaded successfully, so
  /// a failed switch keeps the previously working model usable (both are
  /// briefly in memory during the switch).
  Future<void> _ensureModelLoaded(Mecari mecari, MecariModel model) {
    Future<void> load() async {
      // A queued load starting after the page is gone must not call
      // setState nor touch the engine (State.dispose may have released it
      // via the model-load chain).
      if (!mounted) return;
      if (mecari.hasModel(model)) {
        // The target is already loaded; still enforce the invariant.
        _unloadOtherModels(mecari, model);
        return;
      }
      setState(() => _loadingModel = model);
      try {
        final data = await rootBundle.load('assets/models/${model.id}.bin');
        await mecari.loadModelAsync(
          model,
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
        // The new model is loaded; now drop the previous ones (the engine
        // is still alive here: State.dispose's cleanup is queued behind
        // this very load).
        _unloadOtherModels(mecari, model);
      } finally {
        if (mounted) setState(() => _loadingModel = null);
      }
    }

    final pending = (_modelLoad ?? Future<void>.value()).then(
      (_) => load(),
      onError: (_) => load(),
    );
    _modelLoad = pending;
    return pending;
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

  /// Renders the ruby flow of [analysis] with the current options.
  (RubyFlow?, String) _renderRuby(Mecari mecari, MecariAnalysis analysis) {
    if (analysis.tokens.isEmpty) return (null, '');
    final flow = renderRubyTokens(
      [for (final token in analysis.tokens) RubyToken.fromMecari(token)],
      _rubyConfig(),
      MecariRubyAlignmentProvider(mecari, analysis),
      trailingWhitespace: analysis.trailingWhitespace,
    );
    return (flow, rubyFlowToPlainText(flow));
  }

  /// Re-renders the current analysis after a toolbar change (the analysis
  /// itself is unaffected, like re-rendering in the web demo).
  void _updateRuby() {
    final mecari = _mecari;
    final analysis = _analysis;
    if (mecari == null || analysis == null) {
      _flow = null;
      _plainText = '';
      return;
    }
    // The engine rejects calls during an async model load; the _rerun that
    // started the load re-renders with the current options afterwards.
    if (_loadingModel != null) return;
    final rendered = _renderRuby(mecari, analysis);
    _flow = rendered.$1;
    _plainText = rendered.$2;
  }

  void _onRubyOptionChanged() => setState(_updateRuby);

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
                        : 'Loading ${_loadingModel!.id}.bin…',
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
                    RubyFlowView(flow: _flow!),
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
