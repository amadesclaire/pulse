// Copyright 2026 The Pulse Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.
//
// T-033 reference fixture generator for packages/pulse_text.
// Run through ../generate_fixtures.sh (verifies the pinned SDK revision):
//
//   flutter test --dart-define=PULSE_FIXTURES_DIR=<abs-dir> \
//       test/generate_text_fixtures_test.dart
//
// Upstream behavior captured (pinned SDK 6655482ec06e547f90abf8ae7590466f4415978d,
// paths relative to /opt/homebrew/share/flutter):
//   * packages/flutter/lib/src/painting/text_painter.dart  TextPainter.layout,
//     width, height, minIntrinsicWidth, maxIntrinsicWidth, computeLineMetrics,
//     getOffsetForCaret, getPositionForOffset, getBoxesForSelection,
//     getLineBoundary, didExceedMaxLines.
//   * engine/src/flutter/lib/ui/text.dart  LineMetrics, TextBox, TextPosition.
//
// The flutter_test default font ("FlutterTest") is used throughout: every glyph
// is a fontSize x fontSize square (ascent 0.75em / descent 0.25em).
//
// Never regenerate these fixtures from Pulse output.

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

const String kPinnedFlutterRevision = '6655482ec06e547f90abf8ae7590466f4415978d';

String get outDir {
  const String fromEnv = String.fromEnvironment('PULSE_FIXTURES_DIR');
  return fromEnv.isNotEmpty ? fromEnv : 'build/fixtures';
}

void writeFixture(String name, Map<String, Object?> body) {
  final Directory dir = Directory(outDir)..createSync(recursive: true);
  const JsonEncoder enc = JsonEncoder.withIndent('  ');
  File('${dir.path}/$name').writeAsStringSync('${enc.convert(body)}\n');
}

TextPainter painter(
  String text, {
  double maxWidth = double.infinity,
  TextAlign align = TextAlign.left,
  TextDirection dir = TextDirection.ltr,
  int? maxLines,
  String? ellipsis,
}) {
  return TextPainter(
    text: TextSpan(
      text: text,
      style: const TextStyle(fontFamily: 'FlutterTest', fontSize: 10.0, height: 1.0),
    ),
    textAlign: align,
    textDirection: dir,
    maxLines: maxLines,
    ellipsis: ellipsis,
  )..layout(maxWidth: maxWidth);
}

String alignName(TextAlign a) {
  switch (a) {
    case TextAlign.left:
      return 'left';
    case TextAlign.right:
      return 'right';
    case TextAlign.center:
      return 'center';
    case TextAlign.justify:
      return 'justify';
    case TextAlign.start:
      return 'start';
    case TextAlign.end:
      return 'end';
  }
}

// Derives per-line UTF-16 code-unit ranges [start, end) by walking
// getLineBoundary. The newline (if any) is not part of a line's range.
List<List<int>> lineRanges(TextPainter tp, String text) {
  final List<ui.LineMetrics> metrics = tp.computeLineMetrics();
  final List<List<int>> ranges = <List<int>>[];
  int offset = 0;
  for (int i = 0; i < metrics.length; i++) {
    final TextRange r = tp.getLineBoundary(TextPosition(offset: offset));
    ranges.add(<int>[r.start, r.end]);
    offset = r.end;
    if (offset < text.length && text.codeUnitAt(offset) == 0x0A) {
      offset += 1;
    }
  }
  return ranges;
}

List<Map<String, Object?>> lineMetrics(TextPainter tp, String text) {
  final List<ui.LineMetrics> metrics = tp.computeLineMetrics();
  final List<List<int>> ranges = lineRanges(tp, text);
  final List<Map<String, Object?>> out = <Map<String, Object?>>[];
  for (int i = 0; i < metrics.length; i++) {
    final ui.LineMetrics m = metrics[i];
    final List<int> range = ranges[i];
    out.add(<String, Object?>{
      'width': m.width,
      'ascent': m.ascent,
      'descent': m.descent,
      'height': m.height,
      'baseline': m.baseline,
      'left': m.left,
      'line_number': m.lineNumber,
      'hard_break': m.hardBreak,
      'start': range[0],
      'end': range[1],
    });
  }
  return out;
}

void main() {
  test('text layout cases', () {
    final List<Map<String, Object?>> cases = <Map<String, Object?>>[];
    void add(String name, String text,
        {double maxWidth = double.infinity, TextAlign align = TextAlign.left, TextDirection dir = TextDirection.ltr}) {
      final TextPainter tp = painter(text, maxWidth: maxWidth, align: align, dir: dir);
      cases.add(<String, Object?>{
        'name': name,
        'text': text,
        'max_width': maxWidth.isFinite ? maxWidth : null,
        'align': alignName(align),
        'direction': dir == TextDirection.ltr ? 'ltr' : 'rtl',
        'expected': <String, Object?>{
          'width': tp.width,
          'height': tp.height,
          'min_intrinsic_width': tp.minIntrinsicWidth,
          'max_intrinsic_width': tp.maxIntrinsicWidth,
          'lines': lineMetrics(tp, text),
        },
      });
    }

    // Wrapping / line breaking (left-aligned, default direction ltr).
    add('empty', '');
    add('single_char', 'a');
    add('hello', 'Hello');
    add('hello_wrap_35', 'Hello', maxWidth: 35);
    add('two_words_fit', 'ab cd', maxWidth: 50);
    add('two_words_wrap', 'ab cd', maxWidth: 35);
    add('three_words_50', 'ab cd ef', maxWidth: 50);
    add('three_words_35', 'ab cd ef', maxWidth: 35);
    add('long_word_50', 'abcdefgh', maxWidth: 50);
    add('long_word_35', 'abcdefgh', maxWidth: 35);
    add('hard_newline', 'a\nbc');
    add('trailing_newline', 'ab\n');
    add('blank_line', 'a\n\nb');
    add('leading_space', ' ab', maxWidth: 25);
    add('multiple_spaces', 'ab   cd', maxWidth: 30);
    add('trailing_space', 'a ');

    // Alignment: same single line laid out with a wide finite maxWidth so the
    // line does not wrap, capturing `left` per alignment and direction.
    for (final TextDirection dir in <TextDirection>[TextDirection.ltr, TextDirection.rtl]) {
      final String d = dir == TextDirection.ltr ? 'ltr' : 'rtl';
      add('align_${d}_left', 'ab', maxWidth: 100, align: TextAlign.left, dir: dir);
      add('align_${d}_right', 'ab', maxWidth: 100, align: TextAlign.right, dir: dir);
      add('align_${d}_center', 'ab', maxWidth: 100, align: TextAlign.center, dir: dir);
      add('align_${d}_start', 'ab', maxWidth: 100, align: TextAlign.start, dir: dir);
      add('align_${d}_end', 'ab', maxWidth: 100, align: TextAlign.end, dir: dir);
    }
    // Alignment with a multi-line (wrapped) paragraph.
    add('align_center_wrap', 'ab cd ef', maxWidth: 50, align: TextAlign.center);
    add('align_end_wrap', 'ab cd ef', maxWidth: 50, align: TextAlign.end);
    add('align_rtl_start_wrap', 'ab cd ef', maxWidth: 50, align: TextAlign.start, dir: TextDirection.rtl);

    writeFixture('text_layout_cases.json', <String, Object?>{
      'schema_version': 1,
      'generator': 'flutter_text_ref',
      'flutter': <String, Object?>{'revision': kPinnedFlutterRevision},
      'case_count': cases.length,
      'cases': cases,
    });
  });

  test('caret and selection cases', () {
    final Map<String, Object?> caret = <String, Object?>{};
    // Multi-line (hard breaks): "abc\ndef\nghi".
    {
      const String text = 'abc\ndef\nghi';
      final TextPainter tp = painter(text, maxWidth: 50);
      final List<Map<String, Object?>> offs = <Map<String, Object?>>[];
      for (int off = 0; off <= text.length; off++) {
        for (final ui.TextAffinity aff in <ui.TextAffinity>[ui.TextAffinity.downstream, ui.TextAffinity.upstream]) {
          final Offset o = tp.getOffsetForCaret(
            TextPosition(offset: off, affinity: aff),
            const Rect.fromLTRB(0, 0, 0, 10),
          );
          offs.add(<String, Object?>{
            'offset': off,
            'affinity': aff == ui.TextAffinity.downstream ? 'downstream' : 'upstream',
            'dx': o.dx,
            'dy': o.dy,
          });
        }
      }
      caret['hard_newline'] = <String, Object?>{
        'text': text,
        'max_width': 50.0,
        'carets': offs,
      };
    }
    // Wrapped text: "hello world" at maxWidth 50 -> "hello" / "world".
    {
      const String text = 'hello world';
      final TextPainter tp = painter(text, maxWidth: 50);
      final List<Map<String, Object?>> offs = <Map<String, Object?>>[];
      for (int off = 0; off <= text.length; off++) {
        final Offset o = tp.getOffsetForCaret(
          TextPosition(offset: off, affinity: ui.TextAffinity.downstream),
          const Rect.fromLTRB(0, 0, 0, 10),
        );
        offs.add(<String, Object?>{'offset': off, 'dx': o.dx, 'dy': o.dy});
      }
      caret['wrapped'] = <String, Object?>{
        'text': text,
        'max_width': 50.0,
        'carets': offs,
      };
    }
    // getPositionForOffset: probe a grid of coordinates for the wrapped text.
    {
      const String text = 'hello world';
      final TextPainter tp = painter(text, maxWidth: 50);
      final List<Map<String, Object?>> pos = <Map<String, Object?>>[];
      for (final double dx in <double>[0, 5, 12, 25, 45, 55]) {
        for (final double dy in <double>[2, 8, 15]) {
          final TextPosition p = tp.getPositionForOffset(Offset(dx, dy));
          pos.add(<String, Object?>{
            'dx': dx,
            'dy': dy,
            'offset': p.offset,
            'affinity': p.affinity == ui.TextAffinity.downstream ? 'downstream' : 'upstream',
          });
        }
      }
      caret['positions'] = <String, Object?>{'text': text, 'max_width': 50.0, 'probes': pos};
    }
    writeFixture('caret_selection_cases.json', <String, Object?>{
      'schema_version': 1,
      'generator': 'flutter_text_ref',
      'flutter': <String, Object?>{'revision': kPinnedFlutterRevision},
      'cases': caret,
    });

    // Selection boxes: one rect per spanned line.
    final List<Map<String, Object?>> selections = <Map<String, Object?>>[];
    void addSel(String name, String text, int base, int extent, {double maxWidth = double.infinity}) {
      final TextPainter tp = painter(text, maxWidth: maxWidth);
      final List<ui.TextBox> boxes =
          tp.getBoxesForSelection(TextSelection(baseOffset: base, extentOffset: extent));
      selections.add(<String, Object?>{
        'name': name,
        'text': text,
        'max_width': maxWidth.isFinite ? maxWidth : null,
        'base': base,
        'extent': extent,
        'boxes': <Object?>[
          for (final ui.TextBox b in boxes)
            <String, Object?>{'left': b.left, 'top': b.top, 'right': b.right, 'bottom': b.bottom},
        ],
      });
    }

    addSel('sel_collapsed_start', 'hello world', 0, 0, maxWidth: 50);
    addSel('sel_one_line', 'hello world', 2, 7, maxWidth: 50);
    addSel('sel_wrapped_multi_line', 'hello world', 2, 9, maxWidth: 50);
    addSel('sel_whole_wrapped', 'hello world', 0, 11, maxWidth: 50);
    addSel('sel_hard_newline_multi', 'abc\ndef\nghi', 1, 8, maxWidth: 50);

    writeFixture('selection_cases.json', <String, Object?>{
      'schema_version': 1,
      'generator': 'flutter_text_ref',
      'flutter': <String, Object?>{'revision': kPinnedFlutterRevision},
      'case_count': selections.length,
      'cases': selections,
    });
  });

  test('maxLines and ellipsis cases', () {
    final List<Map<String, Object?>> cases = <Map<String, Object?>>[];
    void add(String name, String text,
        {double maxWidth = 50, int? maxLines, String? ellipsis}) {
      final TextPainter tp = painter(text, maxWidth: maxWidth, maxLines: maxLines, ellipsis: ellipsis);
      cases.add(<String, Object?>{
        'name': name,
        'text': text,
        'max_width': maxWidth,
        'max_lines': maxLines,
        'ellipsis': ellipsis,
        'expected': <String, Object?>{
          'width': tp.width,
          'height': tp.height,
          'did_exceed_max_lines': tp.didExceedMaxLines,
          'lines': lineMetrics(tp, tp.text?.toPlainText() ?? text),
        },
      });
    }

    add('no_limit', 'ab cd ef gh', maxLines: null);
    add('no_limit_ellipsis', 'hello world foo', maxLines: null, ellipsis: '...');
    add('no_limit_ellipsis_hard_fit', 'a\nb\nc', maxLines: null, ellipsis: '...');
    add('no_limit_ellipsis_after_hard', 'ab\nhello world foo', maxLines: null, ellipsis: '...');
    add('no_limit_ellipsis_overlong', 'Hello', maxWidth: 35, maxLines: null, ellipsis: '...');
    add('no_limit_ellipsis_wrap_words', 'ab cd', maxWidth: 35, maxLines: null, ellipsis: '...');
    add('no_limit_ellipsis_marker_only', 'hello world foo', maxWidth: 30, maxLines: null, ellipsis: '...');
    add('limit_2', 'ab cd ef gh', maxLines: 2);
    add('limit_2_ellipsis_overflow', 'ab cd ef gh ij', maxLines: 2, ellipsis: '...');
    add('limit_2_ellipsis', 'ab cd ef gh', maxLines: 2, ellipsis: '...');
    add('limit_3_ellipsis', 'ab cd ef gh', maxLines: 3, ellipsis: '...');
    add('limit_1_ellipsis', 'ab cd ef gh', maxLines: 1, ellipsis: '...');
    add('limit_4_no_exceed', 'ab cd ef gh', maxLines: 4, ellipsis: '...');
    add('hard_newline_limit_1', 'a\nb\nc', maxLines: 1, ellipsis: '...');

    writeFixture('ellipsis_cases.json', <String, Object?>{
      'schema_version': 1,
      'generator': 'flutter_text_ref',
      'flutter': <String, Object?>{'revision': kPinnedFlutterRevision},
      'case_count': cases.length,
      'cases': cases,
    });
  });
}
