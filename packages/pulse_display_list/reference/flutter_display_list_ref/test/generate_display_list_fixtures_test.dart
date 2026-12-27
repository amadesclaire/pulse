// Copyright 2026 The Pulse Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.
//
// T-005 reference fixture generator for packages/pulse_display_list.
// Run through ../generate_fixtures.sh (verifies the pinned SDK revision):
//
//   flutter test --dart-define=PULSE_FIXTURES_DIR=<abs-dir> \
//       test/generate_display_list_fixtures_test.dart
//
// Upstream behavior captured (pinned SDK 6655482ec06e547f90abf8ae7590466f4415978d,
// paths relative to /opt/homebrew/share/flutter):
//   * engine/src/flutter/lib/ui/painting.dart  Color.fromARGB / fromRGBO /
//     toARGB32 / alpha / opacity / withAlpha / withOpacity / Color.lerp
//   * packages/flutter/lib/src/painting/text_painter.dart  TextPainter.layout,
//     width, height, computeLineMetrics, min/maxIntrinsicWidth, using the
//     flutter_test bundled fonts (default "FlutterTest" and "Ahem").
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

Map<String, Object?> colorCase(String name, String op, ui.Color c) => <String, Object?>{
      'name': name,
      'operation': op,
      'argb32': c.toARGB32(),
      'alpha': c.alpha,
      'red': c.red,
      'green': c.green,
      'blue': c.blue,
      'opacity': c.opacity,
    };

void main() {
  test('color cases', () {
    const ui.Color teal = ui.Color(0xFF42A5F5);
    const ui.Color red = ui.Color(0xFFFF0000);
    const ui.Color blueHalf = ui.Color(0x800000FF);
    final List<Map<String, Object?>> cases = <Map<String, Object?>>[
      colorCase('value_teal', 'Color(0xFF42A5F5)', teal),
      colorCase('from_argb', 'Color.fromARGB(0x80, 0x12, 0x34, 0x56)', const ui.Color.fromARGB(0x80, 0x12, 0x34, 0x56)),
      colorCase('from_rgbo_half', 'Color.fromRGBO(66, 165, 245, 0.5)', const ui.Color.fromRGBO(66, 165, 245, 0.5)),
      colorCase('from_rgbo_one', 'Color.fromRGBO(1, 2, 3, 1.0)', const ui.Color.fromRGBO(1, 2, 3, 1.0)),
      colorCase('from_rgbo_zero', 'Color.fromRGBO(1, 2, 3, 0.0)', const ui.Color.fromRGBO(1, 2, 3, 0.0)),
      colorCase('from_rgbo_third', 'Color.fromRGBO(10, 20, 30, 0.333)', const ui.Color.fromRGBO(10, 20, 30, 0.333)),
      colorCase('from_rgbo_over', 'Color.fromRGBO(10, 20, 30, 1.5)', const ui.Color.fromRGBO(10, 20, 30, 1.5)),
      colorCase('with_alpha', 'Color(0xFF42A5F5).withAlpha(0x40)', teal.withAlpha(0x40)),
      // ignore: deprecated_member_use
      colorCase('with_opacity_half', 'Color(0xFF42A5F5).withOpacity(0.5)', teal.withOpacity(0.5)),
      // ignore: deprecated_member_use
      colorCase('with_opacity_quarter', 'Color(0xFF42A5F5).withOpacity(0.25)', teal.withOpacity(0.25)),
      colorCase('lerp_0', 'Color.lerp(0xFFFF0000, 0x800000FF, 0.0)', ui.Color.lerp(red, blueHalf, 0.0)!),
      colorCase('lerp_quarter', 'Color.lerp(0xFFFF0000, 0x800000FF, 0.25)', ui.Color.lerp(red, blueHalf, 0.25)!),
      colorCase('lerp_half', 'Color.lerp(0xFFFF0000, 0x800000FF, 0.5)', ui.Color.lerp(red, blueHalf, 0.5)!),
      colorCase('lerp_1', 'Color.lerp(0xFFFF0000, 0x800000FF, 1.0)', ui.Color.lerp(red, blueHalf, 1.0)!),
      colorCase('lerp_extrapolate_high', 'Color.lerp(0xFFFF0000, 0x800000FF, 1.5)', ui.Color.lerp(red, blueHalf, 1.5)!),
      colorCase('lerp_extrapolate_low', 'Color.lerp(0xFFFF0000, 0x800000FF, -0.5)', ui.Color.lerp(red, blueHalf, -0.5)!),
      colorCase('lerp_teal_white_third', 'Color.lerp(0xFF42A5F5, 0xFFFFFFFF, 1/3)', ui.Color.lerp(teal, const ui.Color(0xFFFFFFFF), 1 / 3)!),
    ];
    writeFixture('color_cases.json', <String, Object?>{
      'schema_version': 1,
      'generator': 'flutter_display_list_ref',
      'flutter': <String, Object?>{'revision': kPinnedFlutterRevision},
      'case_count': cases.length,
      'cases': cases,
    });
  });

  test('text metrics cases', () {
    final List<Map<String, Object?>> cases = <Map<String, Object?>>[];
    void add(String name, String text,
        {String family = 'FlutterTest', double fontSize = 10, double height = 1.0, double letterSpacing = 0.0,
        FontWeight weight = FontWeight.w400, double maxWidth = double.infinity}) {
      final TextPainter tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(fontFamily: family, fontSize: fontSize, height: height, letterSpacing: letterSpacing, fontWeight: weight),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: maxWidth);
      final List<ui.LineMetrics> lines = tp.computeLineMetrics();
      cases.add(<String, Object?>{
        'name': name,
        'text': text,
        'font_family': family,
        'font_size': fontSize,
        'height': height,
        'letter_spacing': letterSpacing,
        'font_weight': weight.value,
        'max_width': maxWidth.isFinite ? maxWidth : null,
        'expected': <String, Object?>{
          'width': tp.width,
          'height': tp.height,
          'min_intrinsic_width': tp.minIntrinsicWidth,
          'max_intrinsic_width': tp.maxIntrinsicWidth,
          'alphabetic_baseline': tp.computeDistanceToActualBaseline(TextBaseline.alphabetic),
          'lines': <Object?>[
            for (final ui.LineMetrics l in lines)
              <String, Object?>{'width': l.width, 'ascent': l.ascent, 'descent': l.descent, 'height': l.height, 'baseline': l.baseline},
          ],
        },
      });
    }

    for (final String family in <String>['FlutterTest', 'Ahem']) {
      final String p = family == 'Ahem' ? 'ahem_' : '';
      add('${p}empty', '', family: family);
      add('${p}single_char', 'a', family: family);
      add('${p}hello', 'Hello', family: family);
      add('${p}hello_wrap_chars', 'Hello', family: family, maxWidth: 35);
      add('${p}trailing_space', 'a ', family: family);
      add('${p}two_words_fit', 'ab cd', family: family, maxWidth: 50);
      add('${p}two_words_wrap', 'ab cd', family: family, maxWidth: 35);
      add('${p}three_words_50', 'ab cd ef', family: family, maxWidth: 50);
      add('${p}three_words_35', 'ab cd ef', family: family, maxWidth: 35);
      add('${p}long_word_50', 'abcdefgh', family: family, maxWidth: 50);
      add('${p}long_word_35', 'abcdefgh', family: family, maxWidth: 35);
      add('${p}hard_newline', 'a\nbc', family: family);
      add('${p}non_ascii', 'Été', family: family);
    }
    add('font_size_24', 'Count: 3', fontSize: 24);
    add('font_size_14_default', 'You have pushed the button this many times:', fontSize: 14);
    add('font_size_14_wrap_200', 'You have pushed the button this many times:', fontSize: 14, maxWidth: 200);
    add('height_2', 'ab', height: 2.0);
    add('height_1_5_wrap', 'ab cd', height: 1.5, maxWidth: 30);
    add('letter_spacing_2', 'abc', letterSpacing: 2.0);
    add('letter_spacing_wrap', 'ab cd', letterSpacing: 2.0, maxWidth: 40);
    add('bold_weight', 'abc', weight: FontWeight.w700);
    add('multiple_spaces_wrap', 'ab   cd', maxWidth: 30);
    add('leading_space', ' ab', maxWidth: 25);
    add('trailing_newline', 'ab\n');
    add('blank_line', 'a\n\nb');
    add('zero_width', 'ab', maxWidth: 0);
    writeFixture('text_metrics_cases.json', <String, Object?>{
      'schema_version': 1,
      'generator': 'flutter_display_list_ref',
      'flutter': <String, Object?>{'revision': kPinnedFlutterRevision},
      'case_count': cases.length,
      'cases': cases,
    });
  });
}
