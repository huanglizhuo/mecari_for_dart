/// Flutter widgets that display the [RubyFlow] produced by
/// `ruby_model.dart`, mirroring the upstream web demo's `<mecari-ruby>`
/// output and its `index.css` styling (`.ruby-mecari`, `.ruby-mecari rt`,
/// `.ruby-mecari__pitch` …).
library;

import 'package:flutter/material.dart';

import 'ruby_model.dart';

/// Sizes and text styles of the ruby display.
///
/// Defaults mirror the upstream demo: 1.75 rem base text, 54 % furigana
/// in `#334155`, pitch markers at 82 % of the furigana size in `#c2410c`,
/// and a reserved annotation row above every segment (the demo's
/// `line-height: 2.25` reserves the `<rt>` area for all ruby elements,
/// including trivial ones). [baseStyle] must set `fontSize` and `height`.
class RubyViewStyle {
  /// Creates a style.
  const RubyViewStyle({
    this.baseStyle = const TextStyle(
      fontSize: 28,
      height: 1.3,
      color: Color(0xFF0F172A),
    ),
    this.rubyStyle = const TextStyle(
      fontSize: 15.1,
      height: 1.3,
      color: Color(0xFF334155),
      fontWeight: FontWeight.w500,
    ),
    this.markerStyle = const TextStyle(
      fontSize: 12.4,
      color: Color(0xFFC2410C),
      fontWeight: FontWeight.w700,
    ),
    this.rubyRowHeight = 26,
  });

  /// Style of the base (surface) text.
  final TextStyle baseStyle;

  /// Style of the ruby (furigana) annotation text.
  final TextStyle rubyStyle;

  /// Style of the `^`/`!` pitch markers.
  final TextStyle markerStyle;

  /// Reserved height of the annotation row above every base row.
  final double rubyRowHeight;

  /// The total height of one ruby line (annotation row + base row).
  double get lineHeight =>
      rubyRowHeight + baseStyle.fontSize! * baseStyle.height!;
}

/// Displays a [RubyFlow] (whitespace strings and [RubySegment]s) as
/// flowing ruby text, the Flutter counterpart of the demo's
/// `<mecari-ruby>` element.
///
/// Segments flow inline inside a [Wrap]; `\n` inside whitespace ends the
/// current run (the demo's `<br>`).
class RubyFlowView extends StatelessWidget {
  /// Creates a ruby flow view.
  const RubyFlowView({
    required this.flow,
    this.style = const RubyViewStyle(),
    super.key,
  });

  /// The rendered flow to display.
  final RubyFlow flow;

  /// The visual style.
  final RubyViewStyle style;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      children: [
        for (final item in flow)
          if (item is RubySegment)
            RubySegmentView(segment: item, style: style)
          else
            ..._whitespaceChildren(item as String, style),
      ],
    );
  }

  /// Whitespace becomes space runs on the text line; `\n` becomes a
  /// full-width child that ends the current [Wrap] run (a line break).
  static Iterable<Widget> _whitespaceChildren(
    String whitespace,
    RubyViewStyle style,
  ) sync* {
    if (whitespace.isEmpty) {
      return;
    }
    // Whitespace pieces occupy a full ruby line, like every other run.
    final lineStyle = style.baseStyle.copyWith(
      height: style.lineHeight / style.baseStyle.fontSize!,
    );
    final parts = whitespace.split('\n');
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) {
        yield SizedBox(width: double.infinity, height: style.lineHeight);
      }
      if (parts[i].isNotEmpty) {
        yield Text(parts[i], style: lineStyle);
      }
    }
  }
}

/// Displays one [RubySegment]: the ruby annotation (with pitch markers)
/// centered above the base text. Trivial segments reserve the annotation
/// row so all segments in a line have the same height.
class RubySegmentView extends StatelessWidget {
  /// Creates a segment view.
  const RubySegmentView({
    required this.segment,
    required this.style,
    super.key,
  });

  /// The segment to display.
  final RubySegment segment;

  /// The visual style.
  final RubyViewStyle style;

  @override
  Widget build(BuildContext context) {
    final runs = segment.ruby;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          height: style.rubyRowHeight,
          child: runs == null
              ? null
              : Align(
                  // The annotation sits directly above the base text;
                  // widthFactor keeps the segment shrink-wrapped (an
                  // Align would otherwise expand to the full line width).
                  alignment: Alignment.bottomCenter,
                  widthFactor: 1.0,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        for (final run in runs) ..._runSpans(run, style),
                      ],
                    ),
                    style: style.rubyStyle,
                  ),
                ),
        ),
        Text(segment.base, style: style.baseStyle),
      ],
    );
  }

  /// One annotation run as inline spans: the `^` phrase-start marker is
  /// raised to the top of the annotation line (`vertical-align:
  /// text-top` upstream), the `!` down-pitch marker to its middle.
  static List<InlineSpan> _runSpans(RubyRun run, RubyViewStyle style) {
    return [
      if (run.phraseStart)
        WidgetSpan(
          alignment: PlaceholderAlignment.top,
          child: Text('^', style: style.markerStyle),
        ),
      TextSpan(text: run.text),
      if (run.downPitch)
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Text('!', style: style.markerStyle),
        ),
    ];
  }
}
