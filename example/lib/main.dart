// Mecari — Flutter example app for package:mecari_for_dart.
//
// Plain-text analysis view: pick a model, type Japanese text, see one
// `surface → pronunciation` line per token. Furigana/pitch rendering is
// added in T13.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:mecari_for_dart/mecari_for_dart.dart';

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

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: kDefaultInput);
    _controller.addListener(_onInputChanged);
    _bootstrap();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _analysis?.dispose();
    _mecari?.dispose();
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
      if (seq != _seq) return;
      final text = _controller.text;
      if (text.trim().isNotEmpty) {
        next = mecari.analyze(text, model: _model);
      }
    } catch (e) {
      error = e;
    }
    old?.dispose();
    if (seq != _seq || !mounted) {
      next?.dispose();
      return;
    }
    setState(() {
      _analysis = next;
      _error = error == null ? null : _messageOf(error);
    });
  }

  /// Loads [model] from the bundled assets the first time it is selected.
  Future<void> _ensureModelLoaded(Mecari mecari, MecariModel model) async {
    if (mecari.hasModel(model)) return;
    setState(() => _loadingModel = model);
    try {
      final data = await rootBundle.load('assets/models/${model.fileName}');
      mecari.loadModel(
        model,
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      if (mounted) setState(() => _loadingModel = null);
    }
  }

  static String _messageOf(Object error) => switch (error) {
    MecariException e => e.message,
    _ => error.toString(),
  };

  /// The `[accentType]` annotations of a token, for pitch-accent models.
  static String _accentText(MecariToken token) {
    final accents = [
      for (final part in token.pronParts)
        if (part.hasAccent) '[${part.accentType}]',
    ];
    return accents.isEmpty ? '' : ' ${accents.join()}';
  }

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
                        : 'Loading ${_loadingModel!.fileName}…',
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
          if (_analysis != null) ...[
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Text('Output', style: theme.textTheme.labelLarge),
            ),
            for (final token in _analysis!.tokens)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 1),
                child: Text(
                  '${token.leadingWhitespace}${token.surface} → '
                  '${token.pronunciation}${_accentText(token)}',
                ),
              ),
          ],
        ],
      ),
    );
  }
}
