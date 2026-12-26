// Copyright 2026 The Pulse Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.
//
// Generates deterministic JSON reference fixtures for Pulse parity
// verification. Run via `flutter test` with:
//
//   flutter test --dart-define=PULSE_TRACES_DIR=<absolute-output-dir> \
//       test/generate_fixtures_test.dart
//
// The fixtures are byte-for-byte reproducible against the pinned Flutter SDK
// (see generate_traces.sh). Do NOT regenerate expected fixtures from Pulse
// itself: these are generated exclusively from the pinned Flutter reference.
//
// This harness mirrors the following upstream Flutter behavior and tests
// (pinned SDK 6655482ec06e547f90abf8ae7590466f4415978d, paths relative to
// /opt/homebrew/share/flutter):
//
//   * Counter tap trace (gesture + semantics + layout):
//       - packages/flutter/lib/src/widgets/gesture_detector.dart  (tap recognizer)
//       - packages/flutter/lib/src/widgets/basic.dart             (Semantics widget)
//       - packages/flutter/test/widgets/gesture_detector_test.dart
//       - packages/flutter/test/widgets/semantics_test.dart
//   * Geometry / constraints cases:
//       - packages/flutter/lib/src/rendering/box.dart             (BoxConstraints)
//       - packages/flutter/test/rendering/box_constraints_test.dart
//       - packages/flutter/lib/src/painting/alignment.dart        (Alignment.inscribe)
//       - packages/flutter/test/painting/alignment_test.dart
//       - packages/flutter/lib/src/painting/edge_insets.dart      (EdgeInsets.deflateRect)
//       - packages/flutter/test/painting/edge_insets_test.dart
//       - bin/cache/pkg/sky_engine/lib/ui/geometry.dart           (Rect/RRect, dart:ui)
//   * Scheduler callback ordering:
//       - packages/flutter/lib/src/scheduler/binding.dart         (handleDrawFrame phases)
//       - packages/flutter/test/scheduler/binding_test.dart       (callback added
//         during a frame runs on the next frame)
//       - packages/flutter/test/scheduler/scheduler_test.dart

import 'dart:convert';
import 'dart:io';

import 'dart:ui' as ui show Color, Offset, Rect, RRect, Size;

import 'package:flutter/rendering.dart' show RenderView;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/semantics.dart'
    show SemanticsData, SemanticsNode, SemanticsOwner;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pinned Flutter SDK revision (see AGENTS.md / T-004 ticket).
const String kPinnedFlutterRevision = '6655482ec06e547f90abf8ae7590466f4415978d';

/// Directory that receives the generated fixture files.
///
/// Passed by generate_traces.sh via `--dart-define=PULSE_TRACES_DIR=...`.
/// Falls back to `build/fixtures` (relative to the package root) so the test
/// can be run standalone without the wrapper script.
String get tracesDir {
  const String fromEnv = String.fromEnvironment('PULSE_TRACES_DIR');
  if (fromEnv.isNotEmpty) {
    return fromEnv;
  }
  return 'build/fixtures';
}

/// Recursively replaces non-finite doubles (which have no JSON representation)
/// with stable string labels so that `jsonEncode` never throws.
Object? _sanitize(Object? value) {
  if (value is double) {
    if (value.isNaN) {
      return 'NaN';
    }
    if (value == double.infinity) {
      return 'Infinity';
    }
    if (value == double.negativeInfinity) {
      return '-Infinity';
    }
    return value;
  }
  if (value is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in value.entries)
        entry.key.toString(): _sanitize(entry.value),
    };
  }
  if (value is List) {
    return value.map<Object?>(_sanitize).toList();
  }
  return value;
}

void writeFixture(String name, Object? root) {
  final Directory dir = Directory(tracesDir);
  dir.createSync(recursive: true);
  final String json = const JsonEncoder.withIndent('  ').convert(_sanitize(root));
  File('${dir.path}${Platform.pathSeparator}$name').writeAsStringSync('$json\n');
}

Map<String, Object?> sizeToJson(ui.Size size) => <String, Object?>{
  'width': size.width,
  'height': size.height,
};

Map<String, Object?> rectToJson(ui.Rect rect) => <String, Object?>{
  'left': rect.left,
  'top': rect.top,
  'right': rect.right,
  'bottom': rect.bottom,
};

Map<String, Object?> offsetToJson(ui.Offset offset) => <String, Object?>{
  'dx': offset.dx,
  'dy': offset.dy,
};

Map<String, Object?> constraintsToJson(BoxConstraints constraints) =>
    <String, Object?>{'minWidth': constraints.minWidth, 'maxWidth': constraints.maxWidth, 'minHeight': constraints.minHeight, 'maxHeight': constraints.maxHeight};

/// ---------------------------------------------------------------------------
/// Fixture (a): counter tap trace.
/// ---------------------------------------------------------------------------

const Key incrementButtonKey = Key('increment-button');

class CounterApp extends StatefulWidget {
  const CounterApp({super.key, required this.onGesture, required this.onChanged});

  final void Function(String event) onGesture;
  final ValueChanged<int> onChanged;

  @override
  State<CounterApp> createState() => CounterAppState();
}

class CounterAppState extends State<CounterApp> {
  int count = 0;

  void increment() {
    setState(() {
      count += 1;
    });
    widget.onChanged(count);
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text('$count'),
            Semantics(
              key: incrementButtonKey,
              container: true,
              button: true,
              label: 'Increment',
              value: '$count',
              child: GestureDetector(
                onTapDown: (_) => widget.onGesture('onTapDown'),
                onTapUp: (_) => widget.onGesture('onTapUp'),
                onTap: () {
                  increment();
                  widget.onGesture('onTap');
                },
                child: const SizedBox(
                  width: 120,
                  height: 48,
                  child: Center(child: Text('Increment')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Returns the [SemanticsOwner] that manages the (single) test view's semantics
/// tree. `renderView.owner` is the view's [PipelineOwner]; its `semanticsOwner`
/// is created once semantics are enabled via [WidgetTester.ensureSemantics].
SemanticsOwner? semanticsOwnerOf(WidgetTester tester) {
  for (final RenderView view in tester.binding.renderViews) {
    final SemanticsOwner? owner = view.owner?.semanticsOwner;
    if (owner != null) {
      return owner;
    }
  }
  return null;
}

/// Returns the "interesting" semantics nodes (non-empty label/value, or a
/// button) in pre-order traversal, as label/value/isButton triples.
List<Map<String, Object?>> semanticsSnapshot(WidgetTester tester) {
  final SemanticsOwner? owner = semanticsOwnerOf(tester);
  if (owner == null) {
    return <Map<String, Object?>>[];
  }
  final List<Map<String, Object?>> nodes = <Map<String, Object?>>[];
  bool visit(SemanticsNode node) {
    final SemanticsData data = node.getSemanticsData();
    final String label = data.label;
    final String value = data.value;
    final bool isButton = data.flagsCollection.isButton;
    if (label.isNotEmpty || value.isNotEmpty || isButton) {
      nodes.add(<String, Object?>{'label': label, 'value': value, 'isButton': isButton});
    }
    node.visitChildren(visit);
    return true;
  }

  final SemanticsNode? root = owner.rootSemanticsNode;
  if (root != null) {
    visit(root);
  }
  return nodes;
}

void main() {
  testWidgets('counter tap trace', (WidgetTester tester) async {
    tester.view.physicalSize = const ui.Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final SemanticsHandle semanticsHandle = tester.ensureSemantics();

    final List<String> gestureLog = <String>[];
    int currentCount = 0;

    // The frame count is observed from Flutter's frame scheduler (a persistent
    // frame callback), not computed by the harness.
    int frameCount = 0;
    void countFrame(Duration timestamp) {
      frameCount += 1;
    }

    // Note: persistent frame callbacks cannot be unregistered (see
    // SchedulerBinding.addPersistentFrameCallback); the closure below only
    // mutates a captured local, so leaving it registered for the lifetime of
    // the test isolate is harmless and mirrors upstream binding_test.dart.
    SchedulerBinding.instance.addPersistentFrameCallback(countFrame);

    final GlobalKey<CounterAppState> appKey = GlobalKey<CounterAppState>();

    await tester.pumpWidget(
      WidgetsApp(
        color: const ui.Color(0xFFFFFFFF),
        builder: (BuildContext context, Widget? child) => CounterApp(
          key: appKey,
          onGesture: gestureLog.add,
          onChanged: (int value) => currentCount = value,
        ),
      ),
    );

    String buttonValue() {
      for (final Map<String, Object?> node in semanticsSnapshot(tester)) {
        if (node['isButton'] == true) {
          return node['value'] as String;
        }
      }
      return '';
    }

    // The rendered count text is read from the live widget tree via
    // `find.text(...)`, never reconstructed from the counter variable.
    String renderedCountText() => tester.widget<Text>(find.text('$currentCount')).data!;

    ui.Rect countTextRect() => tester.getRect(find.text('$currentCount'));
    ui.Rect buttonRect() => tester.getRect(find.byKey(incrementButtonKey));

    final Map<String, Object?> root = <String, Object?>{
      'schema_version': 1,
      'generator': 'flutter_counter_ref',
      'flutter': <String, Object?>{
        'revision': kPinnedFlutterRevision,
        'channel': 'stable',
      },
      'viewport': <String, Object?>{
        'width': 800.0,
        'height': 600.0,
        'devicePixelRatio': 1.0,
      },
      'initial': <String, Object?>{
        'count': appKey.currentState!.count,
        'countText': renderedCountText(),
        'layout': <String, Object?>{
          'countText': <String, Object?>{'rect': rectToJson(countTextRect()), 'text': renderedCountText()},
          'incrementButton': <String, Object?>{'rect': rectToJson(buttonRect()), 'text': 'Increment'},
        },
        'semantics': semanticsSnapshot(tester),
        'frameCount': frameCount,
      },
      'taps': <Map<String, Object?>>[],
    };

    final List<Map<String, Object?>> taps = <Map<String, Object?>>[];
    for (int i = 0; i < 2; i += 1) {
      final ui.Offset center = tester.getCenter(find.byKey(incrementButtonKey));
      gestureLog.clear();
      await tester.tapAt(center);
      await tester.pump();

      // Assert the exact gesture callback sequence and state transition.
      expect(gestureLog, <String>['onTapDown', 'onTapUp', 'onTap']);
      expect(appKey.currentState!.count, i + 1);
      expect(find.text('${i + 1}'), findsOneWidget);
      expect(buttonValue(), '${i + 1}');

      taps.add(<String, Object?>{
        'label': 'tap-${i + 1}',
        'location': offsetToJson(center),
        'gestureSequence': List<String>.of(gestureLog),
        'countAfter': appKey.currentState!.count,
        'countText': renderedCountText(),
        'semanticsValue': buttonValue(),
        'frameCount': frameCount,
      });
    }
    root['taps'] = taps;

    // Adversarial tap outside the button: no gesture callbacks, count unchanged.
    const ui.Offset outsideLocation = ui.Offset(700, 550);
    gestureLog.clear();
    await tester.tapAt(outsideLocation);
    await tester.pump();
    final int countAfterOutside = appKey.currentState!.count;
    expect(gestureLog, isEmpty);
    expect(countAfterOutside, 2);
    expect(find.text('2'), findsOneWidget);
    root['adversarialTapOutside'] = <String, Object?>{
      'location': offsetToJson(outsideLocation),
      'gestureSequence': List<String>.of(gestureLog),
      'countAfter': countAfterOutside,
      'countText': renderedCountText(),
      'semanticsValue': buttonValue(),
      'noOnTapFired': gestureLog.isEmpty,
      'frameCount': frameCount,
    };

    writeFixture('counter_tap_trace.json', root);
    semanticsHandle.dispose();
  });

  /// -------------------------------------------------------------------------
  /// Fixture (b): geometry & constraints cases.
  /// -------------------------------------------------------------------------

  test('geometry constraints cases', () {
    final List<Map<String, Object?>> cases = <Map<String, Object?>>[];

    void addCase(String name, String operation, Object? expected) {
      cases.add(<String, Object?>{'name': name, 'operation': operation, 'expected': expected});
    }

    // --- BoxConstraints.constrain ---
    addCase(
      'constrain_loose',
      'BoxConstraints(minWidth:0,maxWidth:800,minHeight:0,maxHeight:600).constrain(Size(500,400))',
      sizeToJson(const BoxConstraints(maxWidth: 800, maxHeight: 600).constrain(const ui.Size(500, 400))),
    );
    addCase(
      'constrain_loose_below_min',
      'BoxConstraints(minWidth:100,minHeight:100,maxWidth:800,maxHeight:600).constrain(Size(10,10))',
      sizeToJson(const BoxConstraints(minWidth: 100, minHeight: 100, maxWidth: 800, maxHeight: 600).constrain(const ui.Size(10, 10))),
    );
    addCase(
      'constrain_tight',
      'BoxConstraints.tight(Size(100,100)).constrain(Size(50,50))',
      sizeToJson(BoxConstraints.tight(const ui.Size(100, 100)).constrain(const ui.Size(50, 50))),
    );
    addCase(
      'constrain_unbounded_height_passthrough',
      'BoxConstraints(maxWidth:200).constrain(Size(1000,1000))',
      sizeToJson(const BoxConstraints(maxWidth: 200).constrain(const ui.Size(1000, 1000))),
    );
    addCase(
      'constrain_infinite_clamped',
      'BoxConstraints(maxWidth:300,maxHeight:200).constrain(Size(infinity,infinity))',
      sizeToJson(const BoxConstraints(maxWidth: 300, maxHeight: 200).constrain(const ui.Size(double.infinity, double.infinity))),
    );

    // --- BoxConstraints.enforce ---
    addCase(
      'enforce_narrower',
      'BoxConstraints(minWidth:0,maxWidth:1000,minHeight:0,maxHeight:1000).enforce(BoxConstraints(minWidth:100,maxWidth:500,minHeight:50,maxHeight:400))',
      constraintsToJson(const BoxConstraints(maxWidth: 1000, maxHeight: 1000).enforce(const BoxConstraints(minWidth: 100, maxWidth: 500, minHeight: 50, maxHeight: 400))),
    );
    addCase(
      'enforce_wider',
      'BoxConstraints(minWidth:50,maxWidth:400,minHeight:25,maxHeight:300).enforce(BoxConstraints(minWidth:0,maxWidth:1000,minHeight:0,maxHeight:1000))',
      constraintsToJson(const BoxConstraints(minWidth: 50, maxWidth: 400, minHeight: 25, maxHeight: 300).enforce(const BoxConstraints(maxWidth: 1000, maxHeight: 1000))),
    );

    // --- BoxConstraints.deflate ---
    addCase(
      'deflate_symmetric',
      'BoxConstraints(minWidth:0,maxWidth:800,minHeight:0,maxHeight:600).deflate(EdgeInsets.all(10))',
      constraintsToJson(const BoxConstraints(maxWidth: 800, maxHeight: 600).deflate(const EdgeInsets.all(10))),
    );
    addCase(
      'deflate_asymmetric',
      'BoxConstraints(minWidth:0,maxWidth:800,minHeight:0,maxHeight:600).deflate(EdgeInsets.fromLTRB(10,20,30,40))',
      constraintsToJson(const BoxConstraints(maxWidth: 800, maxHeight: 600).deflate(const EdgeInsets.fromLTRB(10, 20, 30, 40))),
    );

    // --- BoxConstraints.constrainSizeAndAttemptToPreserveAspectRatio ---
    addCase(
      'preserve_aspect_fit_width',
      'BoxConstraints(minWidth:0,maxWidth:200,minHeight:0,maxHeight:200).constrainSizeAndAttemptToPreserveAspectRatio(Size(400,100))',
      sizeToJson(const BoxConstraints(maxWidth: 200, maxHeight: 200).constrainSizeAndAttemptToPreserveAspectRatio(const ui.Size(400, 100))),
    );
    addCase(
      'preserve_aspect_fit_height',
      'BoxConstraints(minWidth:0,maxWidth:100,minHeight:0,maxHeight:100).constrainSizeAndAttemptToPreserveAspectRatio(Size(100,400))',
      sizeToJson(const BoxConstraints(maxWidth: 100, maxHeight: 100).constrainSizeAndAttemptToPreserveAspectRatio(const ui.Size(100, 400))),
    );
    addCase(
      'preserve_aspect_tight',
      'BoxConstraints.tight(Size(50,50)).constrainSizeAndAttemptToPreserveAspectRatio(Size(999,999))',
      sizeToJson(BoxConstraints.tight(const ui.Size(50, 50)).constrainSizeAndAttemptToPreserveAspectRatio(const ui.Size(999, 999))),
    );
    addCase(
      'preserve_aspect_enlarge_to_min',
      'BoxConstraints(minWidth:100,minHeight:100,maxWidth:1000,maxHeight:1000).constrainSizeAndAttemptToPreserveAspectRatio(Size(10,10))',
      sizeToJson(const BoxConstraints(minWidth: 100, minHeight: 100, maxWidth: 1000, maxHeight: 1000).constrainSizeAndAttemptToPreserveAspectRatio(const ui.Size(10, 10))),
    );

    // --- Rect.intersect ---
    addCase(
      'rect_intersect_overlap',
      'Rect.fromLTRB(0,0,100,100).intersect(Rect.fromLTRB(50,50,150,150))',
      rectToJson(const ui.Rect.fromLTRB(0, 0, 100, 100).intersect(const ui.Rect.fromLTRB(50, 50, 150, 150))),
    );
    addCase(
      'rect_intersect_disjoint',
      'Rect.fromLTRB(0,0,10,10).intersect(Rect.fromLTRB(20,20,30,30))',
      rectToJson(const ui.Rect.fromLTRB(0, 0, 10, 10).intersect(const ui.Rect.fromLTRB(20, 20, 30, 30))),
    );

    // --- Rect.expandToInclude ---
    addCase(
      'rect_expand_include_overlapping',
      'Rect.fromLTRB(0,0,100,100).expandToInclude(Rect.fromLTRB(50,50,200,200))',
      rectToJson(const ui.Rect.fromLTRB(0, 0, 100, 100).expandToInclude(const ui.Rect.fromLTRB(50, 50, 200, 200))),
    );
    addCase(
      'rect_expand_include_disjoint',
      'Rect.fromLTRB(0,0,10,10).expandToInclude(Rect.fromLTRB(20,20,30,30))',
      rectToJson(const ui.Rect.fromLTRB(0, 0, 10, 10).expandToInclude(const ui.Rect.fromLTRB(20, 20, 30, 30))),
    );

    // --- RRect.fromRectAndRadius(...).contains(...) ---
    final ui.RRect cornerRounded = ui.RRect.fromRectAndRadius(
      const ui.Rect.fromLTRB(0, 0, 100, 100),
      const Radius.circular(20),
    );
    addCase(
      'rrect_contains_center',
      'RRect.fromRectAndRadius(Rect.fromLTRB(0,0,100,100), Radius.circular(20)).contains(Offset(50,50))',
      cornerRounded.contains(const ui.Offset(50, 50)),
    );
    addCase(
      'rrect_contains_corner_hit',
      'RRect.fromRectAndRadius(Rect.fromLTRB(0,0,100,100), Radius.circular(20)).contains(Offset(10,10))',
      cornerRounded.contains(const ui.Offset(10, 10)),
    );
    addCase(
      'rrect_contains_corner_miss',
      'RRect.fromRectAndRadius(Rect.fromLTRB(0,0,100,100), Radius.circular(20)).contains(Offset(2,2))',
      cornerRounded.contains(const ui.Offset(2, 2)),
    );
    addCase(
      'rrect_contains_edge_hit',
      'RRect.fromRectAndRadius(Rect.fromLTRB(0,0,100,100), Radius.circular(20)).contains(Offset(50,0))',
      cornerRounded.contains(const ui.Offset(50, 0)),
    );

    // --- Alignment.inscribe ---
    addCase(
      'align_inscribe_topLeft',
      'Alignment.topLeft.inscribe(Size(100,50), Rect.fromLTRB(0,0,200,200))',
      rectToJson(Alignment.topLeft.inscribe(const ui.Size(100, 50), const ui.Rect.fromLTRB(0, 0,200,200))),
    );
    addCase(
      'align_inscribe_center',
      'Alignment.center.inscribe(Size(100,50), Rect.fromLTRB(0,0,200,200))',
      rectToJson(Alignment.center.inscribe(const ui.Size(100, 50), const ui.Rect.fromLTRB(0, 0, 200, 200))),
    );
    addCase(
      'align_inscribe_bottomRight',
      'Alignment.bottomRight.inscribe(Size(100,50), Rect.fromLTRB(0,0,200,200))',
      rectToJson(Alignment.bottomRight.inscribe(const ui.Size(100, 50), const ui.Rect.fromLTRB(0, 0, 200, 200))),
    );

    // --- EdgeInsets.deflateRect ---
    addCase(
      'edge_insets_deflate',
      'EdgeInsets.fromLTRB(10,20,30,40).deflateRect(Rect.fromLTRB(0,0,200,100))',
      rectToJson(const EdgeInsets.fromLTRB(10, 20, 30, 40).deflateRect(const ui.Rect.fromLTRB(0, 0, 200, 100))),
    );

    // --- Sanity checks (guard the harness itself from regressions). ---
    expect(
      BoxConstraints.tight(const ui.Size(100, 100)).constrain(const ui.Size(50, 50)),
      const ui.Size(100, 100),
      reason: 'tight constraints must force the given size',
    );
    expect(
      const ui.Rect.fromLTRB(0, 0, 100, 100).intersect(const ui.Rect.fromLTRB(50, 50, 150, 150)),
      const ui.Rect.fromLTRB(50, 50, 100, 100),
      reason: 'intersect must compute the overlap',
    );
    expect(
      cornerRounded.contains(const ui.Offset(50, 50)),
      isTrue,
      reason: 'center must always be inside the rounded rect',
    );

    writeFixture('geometry_constraints_cases.json', <String, Object?>{
      'schema_version': 1,
      'generator': 'flutter_counter_ref',
      'flutter': <String, Object?>{'revision': kPinnedFlutterRevision, 'channel': 'stable'},
      'case_count': cases.length,
      'cases': cases,
    });
  });

  /// -------------------------------------------------------------------------
  /// Fixture (c): scheduler callback ordering.
  /// -------------------------------------------------------------------------

  testWidgets('scheduler callback ordering', (WidgetTester tester) async {
    final SchedulerBinding binding = SchedulerBinding.instance;
    final List<String> log = <String>[];

    // Settle any frame scheduled during test setup.
    await tester.pump();

    binding.addPersistentFrameCallback((_) => log.add('persistent:P1'));
    binding.addPersistentFrameCallback((_) => log.add('persistent:P2'));

    binding.scheduleFrameCallback((_) => log.add('transient:T1'));
    binding.scheduleFrameCallback((_) => log.add('transient:T2'));
    final int cancelledId = binding.scheduleFrameCallback((_) => log.add('transient:T3-CANCELLED'));
    binding.cancelFrameCallbackWithId(cancelledId);

    binding.addPostFrameCallback((_) {
      log.add('post:PF1');
      // A post-frame callback scheduled inside another post-frame callback is
      // deferred to the NEXT frame (the current frame's list was already
      // copied and cleared). `scheduleFrameCallback` below schedules that next
      // frame; the follow-up post-frame callback would NOT get a frame by
      // itself.
      binding.addPostFrameCallback((_) => log.add('post:PF2'));
      binding.scheduleFrameCallback((_) => log.add('transient:T4'));
    });

    final List<Map<String, Object?>> frames = <Map<String, Object?>>[];

    await tester.pump();
    frames.add(<String, Object?>{'pump': 1, 'events': List<String>.of(log)});
    log.clear();

    await tester.pump();
    frames.add(<String, Object?>{'pump': 2, 'events': List<String>.of(log)});
    log.clear();

    await tester.pump();
    frames.add(<String, Object?>{'pump': 3, 'events': List<String>.of(log)});
    log.clear();

    // Assert the exact callback ordering per frame (transient -> persistent ->
    // post-frame), that the cancelled callback never fired, and that the
    // post-frame callback added inside another post-frame callback runs on the
    // next frame.
    expect(
      frames[0]['events'],
      <String>['transient:T1', 'transient:T2', 'persistent:P1', 'persistent:P2', 'post:PF1'],
    );
    expect(
      frames[1]['events'],
      <String>['transient:T4', 'persistent:P1', 'persistent:P2', 'post:PF2'],
    );
    expect(frames[2]['events'], isEmpty);
    final List<String> allEvents = <String>[
      for (final Map<String, Object?> frame in frames) ...(frame['events']! as List<String>),
    ];
    expect(allEvents, isNot(contains('transient:T3-CANCELLED')));

    writeFixture('scheduler_order_trace.json', <String, Object?>{
      'schema_version': 1,
      'generator': 'flutter_counter_ref',
      'flutter': <String, Object?>{'revision': kPinnedFlutterRevision, 'channel': 'stable'},
      'schedulerPhaseAfterFrames': binding.schedulerPhase.toString(),
      'transientCallbackCountAfterFrames': binding.transientCallbackCount,
      'frames': frames,
    });
  });
}
