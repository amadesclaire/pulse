// Copyright 2026 The Pulse Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.
//
// Generates deterministic JSON reference fixtures for the T-040 differential
// parity suite. Run via `flutter test` with:
//
//   flutter test --dart-define=PULSE_TRACES_DIR=<absolute-output-dir> \
//       test/generate_parity_fixtures_test.dart
//
// Fixtures are generated exclusively from the pinned Flutter SDK
// (6655482ec06e547f90abf8ae7590466f4415978d). Do NOT regenerate expected
// results from Pulse.
//
// Upstream paths mirrored (relative to /opt/homebrew/share/flutter):
//   packages/flutter/lib/src/physics/spring_simulation.dart
//   packages/flutter/lib/src/physics/friction_simulation.dart
//   packages/flutter/lib/src/physics/gravity_simulation.dart
//   packages/flutter/lib/src/animation/curves.dart
//   packages/flutter/lib/src/rendering/flex.dart
//   packages/flutter/lib/src/widgets/scroll_physics.dart
//   packages/flutter/lib/src/widgets/scroll_metrics.dart
//   packages/flutter/lib/src/semantics/semantics.dart
//   packages/flutter/lib/src/widgets/navigator.dart
//   packages/flutter/test/physics/spring_simulation_test.dart
//   packages/flutter/test/animation/curves_test.dart
//   packages/flutter/test/widgets/flex_test.dart
//   packages/flutter/test/widgets/scroll_physics_test.dart
//   packages/flutter/test/widgets/semantics_test.dart
//   packages/flutter/test/widgets/navigator_test.dart

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const String kPinnedFlutterRevision = '6655482ec06e547f90abf8ae7590466f4415978d';

String get tracesDir {
  const String fromEnv = String.fromEnvironment('PULSE_TRACES_DIR');
  if (fromEnv.isNotEmpty) {
    return fromEnv;
  }
  return 'build/fixtures';
}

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

Map<String, Object?> fixtureHeader() => <String, Object?>{
  'schema_version': 1,
  'generator': 'flutter_counter_ref',
  'flutter': <String, Object?>{
    'revision': kPinnedFlutterRevision,
    'channel': 'stable',
  },
};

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

List<Map<String, Object?>> sampleSimulation(Simulation simulation, List<double> times) {
  return <Map<String, Object?>>[
    for (final double t in times)
      <String, Object?>{
        't': t,
        'x': simulation.x(t),
        'dx': simulation.dx(t),
        'isDone': simulation.isDone(t),
      },
  ];
}

FixedScrollMetrics metrics({
  required double pixels,
  double min = 0.0,
  double max = 200.0,
  double viewport = 100.0,
}) {
  return FixedScrollMetrics(
    minScrollExtent: min,
    maxScrollExtent: max,
    pixels: pixels,
    viewportDimension: viewport,
    axisDirection: AxisDirection.down,
    devicePixelRatio: 1.0,
  );
}

void main() {
  test('physics spring friction gravity cases', () {
    const List<double> times = <double>[0.0, 0.05, 0.1, 0.25, 0.5, 1.0, 2.0];
    final List<Map<String, Object?>> cases = <Map<String, Object?>>[];

    void addSpring({
      required String name,
      required SpringDescription spring,
      required double start,
      required double end,
      required double velocity,
      bool snapToEnd = false,
      bool scroll = false,
    }) {
      final Simulation simulation = scroll
          ? ScrollSpringSimulation(spring, start, end, velocity)
          : SpringSimulation(spring, start, end, velocity, snapToEnd: snapToEnd);
      final SpringType type = scroll
          ? (simulation as ScrollSpringSimulation).type
          : (simulation as SpringSimulation).type;
      cases.add(<String, Object?>{
        'name': name,
        'kind': scroll ? 'scroll_spring' : 'spring',
        'mass': spring.mass,
        'stiffness': spring.stiffness,
        'damping': spring.damping,
        'start': start,
        'end': end,
        'velocity': velocity,
        'snapToEnd': snapToEnd,
        'springType': type.toString().split('.').last,
        'samples': sampleSimulation(simulation, times),
      });
    }

    addSpring(
      name: 'critical_ratio_1',
      spring: SpringDescription.withDampingRatio(mass: 1.0, stiffness: 400.0),
      start: 0.0,
      end: 1.0,
      velocity: 0.0,
    );
    addSpring(
      name: 'underdamped_ratio_half',
      spring: SpringDescription.withDampingRatio(mass: 1.0, stiffness: 400.0, ratio: 0.5),
      start: 0.0,
      end: 1.0,
      velocity: 0.0,
    );
    addSpring(
      name: 'overdamped_ratio_2',
      spring: SpringDescription.withDampingRatio(mass: 1.0, stiffness: 400.0, ratio: 2.0),
      start: 0.0,
      end: 1.0,
      velocity: 0.0,
    );
    addSpring(
      name: 'critical_with_velocity',
      spring: SpringDescription.withDampingRatio(mass: 1.0, stiffness: 180.0),
      start: 10.0,
      end: 0.0,
      velocity: -5.0,
    );
    addSpring(
      name: 'snap_to_end',
      spring: SpringDescription.withDampingRatio(mass: 1.0, stiffness: 400.0),
      start: 0.0,
      end: 1.0,
      velocity: 0.0,
      snapToEnd: true,
    );
    addSpring(
      name: 'scroll_spring_back',
      spring: SpringDescription.withDampingRatio(mass: 0.5, stiffness: 100.0, ratio: 1.1),
      start: -40.0,
      end: 0.0,
      velocity: 0.0,
      scroll: true,
    );

    final FrictionSimulation friction = FrictionSimulation(0.135, 50.0, 200.0);
    cases.add(<String, Object?>{
      'name': 'friction_drag_0135',
      'kind': 'friction',
      'drag': 0.135,
      'position': 50.0,
      'velocity': 200.0,
      'finalX': friction.finalX,
      'samples': sampleSimulation(friction, times),
    });

    final FrictionSimulation frictionNeg = FrictionSimulation(0.3, 100.0, -400.0);
    cases.add(<String, Object?>{
      'name': 'friction_negative_velocity',
      'kind': 'friction',
      'drag': 0.3,
      'position': 100.0,
      'velocity': -400.0,
      'finalX': frictionNeg.finalX,
      'samples': sampleSimulation(frictionNeg, times),
    });

    final GravitySimulation gravity = GravitySimulation(9.81, 0.0, 100.0, 0.0);
    cases.add(<String, Object?>{
      'name': 'gravity_rest_drop',
      'kind': 'gravity',
      'acceleration': 9.81,
      'distance': 0.0,
      'endDistance': 100.0,
      'velocity': 0.0,
      'samples': sampleSimulation(gravity, times),
    });

    expect(cases, isNotEmpty);
    expect(
      (cases.first['samples']! as List<Map<String, Object?>>).first['x'],
      0.0,
      reason: 'critical spring starts at 0',
    );
    expect(Curves.linear.transform(0.5), 0.5);

    final Map<String, Object?> root = fixtureHeader();
    root['case_count'] = cases.length;
    root['cases'] = cases;
    writeFixture('physics_spring_cases.json', root);
  });

  test('animation curve cases', () {
    const List<double> samplesT = <double>[0.0, 0.1, 0.25, 0.5, 0.75, 0.9, 1.0];
    final Map<String, Curve> curves = <String, Curve>{
      'linear': Curves.linear,
      'decelerate': Curves.decelerate,
      'ease': Curves.ease,
      'easeIn': Curves.easeIn,
      'easeOut': Curves.easeOut,
      'easeInOut': Curves.easeInOut,
      'fastOutSlowIn': Curves.fastOutSlowIn,
      'easeInOutCubic': Curves.easeInOutCubic,
      'easeInBack': Curves.easeInBack,
      'easeOutBack': Curves.easeOutBack,
      'bounceIn': Curves.bounceIn,
      'bounceOut': Curves.bounceOut,
      'bounceInOut': Curves.bounceInOut,
      'elasticIn': Curves.elasticIn,
      'elasticOut': Curves.elasticOut,
      'elasticInOut': Curves.elasticInOut,
      'intervalEase': const Interval(0.25, 0.75, curve: Curves.ease),
      'threshold': const Threshold(0.5),
      'sawTooth': const SawTooth(3),
      'flippedEase': FlippedCurve(Curves.ease),
    };

    final List<Map<String, Object?>> cases = <Map<String, Object?>>[];
    for (final MapEntry<String, Curve> entry in curves.entries) {
      cases.add(<String, Object?>{
        'name': entry.key,
        'samples': <Map<String, Object?>>[
          for (final double t in samplesT)
            <String, Object?>{'t': t, 'value': entry.value.transform(t)},
        ],
      });
    }

    expect(Curves.easeIn.transform(0.0), 0.0);
    expect(Curves.easeIn.transform(1.0), 1.0);
    expect(Curves.elasticOut.transform(0.2), greaterThan(1.0));

    final Map<String, Object?> root = fixtureHeader();
    root['case_count'] = cases.length;
    root['cases'] = cases;
    writeFixture('animation_curve_cases.json', root);
  });

  testWidgets('flex layout cases', (WidgetTester tester) async {
    tester.view.physicalSize = const ui.Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final List<Map<String, Object?>> cases = <Map<String, Object?>>[];

    Future<void> pumpScene(Widget child) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(alignment: Alignment.topLeft, child: child),
        ),
      );
    }

    Future<Map<String, Object?>> recordFlex({
      required String name,
      required String direction,
      required String mainAxisSize,
      required String mainAxisAlignment,
      required String crossAxisAlignment,
      required double boxWidth,
      required double boxHeight,
      EdgeInsets? padding,
      required List<Map<String, Object?>> children,
      required Widget flex,
    }) async {
      final Widget boxed = SizedBox(width: boxWidth, height: boxHeight, child: flex);
      await pumpScene(padding == null ? boxed : Padding(padding: padding, child: boxed));
      final List<Map<String, Object?>> childRects = <Map<String, Object?>>[];
      for (final Map<String, Object?> child in children) {
        final String key = child['key']! as String;
        childRects.add(<String, Object?>{
          'key': key,
          'rect': rectToJson(tester.getRect(find.byKey(ValueKey<String>(key)))),
        });
      }
      return <String, Object?>{
        'name': name,
        'viewport': <String, Object?>{'width': 800.0, 'height': 600.0, 'devicePixelRatio': 1.0},
        'direction': direction,
        'mainAxisSize': mainAxisSize,
        'mainAxisAlignment': mainAxisAlignment,
        'crossAxisAlignment': crossAxisAlignment,
        'boxWidth': boxWidth,
        'boxHeight': boxHeight,
        'padding': padding == null
            ? null
            : <String, Object?>{
                'left': padding.left,
                'top': padding.top,
                'right': padding.right,
                'bottom': padding.bottom,
              },
        'children': children,
        'expected': <String, Object?>{
          'flexRect': rectToJson(tester.getRect(find.byKey(const ValueKey<String>('flex')))),
          'childRects': childRects,
        },
      };
    }

    Widget keyedBox(String key, {double? width, double? height}) {
      return SizedBox(key: ValueKey<String>(key), width: width, height: height);
    }

    List<Map<String, Object?>> rigidChildren() => <Map<String, Object?>>[
      <String, Object?>{'key': 'a', 'width': 10.0, 'height': 10.0, 'flex': 0},
      <String, Object?>{'key': 'b', 'width': 10.0, 'height': 20.0, 'flex': 0},
      <String, Object?>{'key': 'c', 'width': 10.0, 'height': 30.0, 'flex': 0},
    ];

    Widget rigidRow({
      required MainAxisAlignment main,
      required CrossAxisAlignment cross,
      MainAxisSize size = MainAxisSize.max,
    }) {
      return Row(
        key: const ValueKey<String>('flex'),
        mainAxisSize: size,
        mainAxisAlignment: main,
        crossAxisAlignment: cross,
        children: <Widget>[
          keyedBox('a', width: 10, height: 10),
          keyedBox('b', width: 10, height: 20),
          keyedBox('c', width: 10, height: 30),
        ],
      );
    }

    for (final MapEntry<String, MainAxisAlignment> entry in <String, MainAxisAlignment>{
      'row_start': MainAxisAlignment.start,
      'row_end': MainAxisAlignment.end,
      'row_center': MainAxisAlignment.center,
      'row_spaceBetween': MainAxisAlignment.spaceBetween,
      'row_spaceAround': MainAxisAlignment.spaceAround,
      'row_spaceEvenly': MainAxisAlignment.spaceEvenly,
    }.entries) {
      cases.add(
        await recordFlex(
          name: entry.key,
          direction: 'horizontal',
          mainAxisSize: 'max',
          mainAxisAlignment: entry.key.substring(4),
          crossAxisAlignment: 'start',
          boxWidth: 100,
          boxHeight: 50,
          children: rigidChildren(),
          flex: rigidRow(main: entry.value, cross: CrossAxisAlignment.start),
        ),
      );
    }

    for (final MapEntry<String, CrossAxisAlignment> entry in <String, CrossAxisAlignment>{
      'row_cross_start': CrossAxisAlignment.start,
      'row_cross_end': CrossAxisAlignment.end,
      'row_cross_center': CrossAxisAlignment.center,
      'row_cross_stretch': CrossAxisAlignment.stretch,
    }.entries) {
      final bool stretch = entry.value == CrossAxisAlignment.stretch;
      cases.add(
        await recordFlex(
          name: entry.key,
          direction: 'horizontal',
          mainAxisSize: 'max',
          mainAxisAlignment: 'start',
          crossAxisAlignment: entry.key.substring(10),
          boxWidth: 100,
          boxHeight: 50,
          children: stretch
              ? <Map<String, Object?>>[
                  <String, Object?>{'key': 'a', 'width': 10.0, 'height': null, 'flex': 0},
                  <String, Object?>{'key': 'b', 'width': 10.0, 'height': null, 'flex': 0},
                  <String, Object?>{'key': 'c', 'width': 10.0, 'height': null, 'flex': 0},
                ]
              : rigidChildren(),
          flex: stretch
              ? Row(
                  key: const ValueKey<String>('flex'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    keyedBox('a', width: 10),
                    keyedBox('b', width: 10),
                    keyedBox('c', width: 10),
                  ],
                )
              : rigidRow(main: MainAxisAlignment.start, cross: entry.value),
        ),
      );
    }

    cases.add(
      await recordFlex(
        name: 'column_min_center',
        direction: 'vertical',
        mainAxisSize: 'min',
        mainAxisAlignment: 'start',
        crossAxisAlignment: 'center',
        boxWidth: 80,
        boxHeight: 120,
        children: <Map<String, Object?>>[
          <String, Object?>{'key': 'a', 'width': 20.0, 'height': 10.0, 'flex': 0},
          <String, Object?>{'key': 'b', 'width': 40.0, 'height': 15.0, 'flex': 0},
        ],
        flex: Column(
          key: const ValueKey<String>('flex'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            keyedBox('a', width: 20, height: 10),
            keyedBox('b', width: 40, height: 15),
          ],
        ),
      ),
    );

    cases.add(
      await recordFlex(
        name: 'column_flex_1_2',
        direction: 'vertical',
        mainAxisSize: 'max',
        mainAxisAlignment: 'start',
        crossAxisAlignment: 'start',
        boxWidth: 100,
        boxHeight: 300,
        children: <Map<String, Object?>>[
          <String, Object?>{'key': 'fixed', 'width': 20.0, 'height': 50.0, 'flex': 0},
          <String, Object?>{'key': 'f1', 'width': null, 'height': null, 'flex': 1},
          <String, Object?>{'key': 'f2', 'width': null, 'height': null, 'flex': 2},
        ],
        flex: Column(
          key: const ValueKey<String>('flex'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            keyedBox('fixed', width: 20, height: 50),
            Expanded(flex: 1, child: SizedBox.expand(key: const ValueKey<String>('f1'))),
            Expanded(flex: 2, child: SizedBox.expand(key: const ValueKey<String>('f2'))),
          ],
        ),
      ),
    );

    cases.add(
      await recordFlex(
        name: 'row_spaceBetween_stretch_padded',
        direction: 'horizontal',
        mainAxisSize: 'max',
        mainAxisAlignment: 'spaceBetween',
        crossAxisAlignment: 'stretch',
        boxWidth: 180,
        boxHeight: 80,
        padding: const EdgeInsets.all(10),
        children: <Map<String, Object?>>[
          <String, Object?>{'key': 'a', 'width': 30.0, 'height': null, 'flex': 0},
          <String, Object?>{'key': 'b', 'width': 40.0, 'height': null, 'flex': 0},
          <String, Object?>{'key': 'c', 'width': 20.0, 'height': null, 'flex': 0},
        ],
        flex: Row(
          key: const ValueKey<String>('flex'),
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            keyedBox('a', width: 30),
            keyedBox('b', width: 40),
            keyedBox('c', width: 20),
          ],
        ),
      ),
    );

    expect(cases.length, 13);
    expect(
      ((cases.firstWhere((Map<String, Object?> c) => c['name'] == 'row_start')['expected']!
              as Map<String, Object?>)['childRects']!
          as List<Map<String, Object?>>)
          .first['rect'],
      <String, Object?>{'left': 0.0, 'top': 0.0, 'right': 10.0, 'bottom': 10.0},
    );

    final Map<String, Object?> root = fixtureHeader();
    root['case_count'] = cases.length;
    root['cases'] = cases;
    writeFixture('flex_layout_cases.json', root);
  });

  test('scrolling physics cases', () {
    const BouncingScrollPhysics bouncing = BouncingScrollPhysics();
    const ClampingScrollPhysics clamping = ClampingScrollPhysics();
    const NeverScrollableScrollPhysics never = NeverScrollableScrollPhysics();

    final List<Map<String, Object?>> frictionFactors = <Map<String, Object?>>[
      for (final double fraction in <double>[0.0, 0.25, 0.5, 0.75, 1.0])
        <String, Object?>{'fraction': fraction, 'factor': bouncing.frictionFactor(fraction)},
    ];

    final List<Map<String, Object?>> metricsCases = <Map<String, Object?>>[];
    for (final double pixels in <double>[-50.0, 0.0, 40.0, 200.0, 250.0]) {
      final FixedScrollMetrics m = metrics(pixels: pixels);
      metricsCases.add(<String, Object?>{
        'pixels': pixels,
        'minScrollExtent': m.minScrollExtent,
        'maxScrollExtent': m.maxScrollExtent,
        'viewportDimension': m.viewportDimension,
        'extentBefore': m.extentBefore,
        'extentAfter': m.extentAfter,
        'extentInside': m.extentInside,
        'atEdge': m.atEdge,
        'outOfRange': m.outOfRange,
      });
    }

    final List<Map<String, Object?>> userOffsets = <Map<String, Object?>>[];
    for (final List<double> pair in <List<double>>[
      <double>[-50.0, 10.0],
      <double>[-50.0, -10.0],
      <double>[250.0, -10.0],
      <double>[202.0, 10.0],
      <double>[40.0, 12.0],
    ]) {
      final FixedScrollMetrics m = metrics(pixels: pair[0]);
      userOffsets.add(<String, Object?>{
        'pixels': pair[0],
        'offset': pair[1],
        'bouncing': bouncing.applyPhysicsToUserOffset(m, pair[1]),
        'clamping': clamping.applyPhysicsToUserOffset(m, pair[1]),
        'never': never.applyPhysicsToUserOffset(m, pair[1]),
      });
    }

    final List<Map<String, Object?>> boundaries = <Map<String, Object?>>[];
    for (final List<double> triple in <List<double>>[
      <double>[5.0, -7.0],
      <double>[0.0, -4.0],
      <double>[198.0, 210.0],
      <double>[200.0, 220.0],
      <double>[40.0, 55.0],
    ]) {
      final FixedScrollMetrics m = metrics(pixels: triple[0]);
      boundaries.add(<String, Object?>{
        'pixels': triple[0],
        'value': triple[1],
        'clamping': clamping.applyBoundaryConditions(m, triple[1]),
        'bouncing': bouncing.applyBoundaryConditions(m, triple[1]),
      });
    }

    const List<double> times = <double>[0.0, 0.05, 0.1, 0.25, 0.5, 1.0];
    final Simulation bounceBallistic = bouncing.createBallisticSimulation(metrics(pixels: 50.0), 80.0)!;
    final Simulation clampBallistic = clamping.createBallisticSimulation(metrics(pixels: 50.0), 80.0)!;
    final Simulation bounceSpring = bouncing.createBallisticSimulation(metrics(pixels: -40.0), 0.0)!;
    final Simulation clampSpring = clamping.createBallisticSimulation(metrics(pixels: -40.0), 30.0)!;
    final BoundedFrictionSimulation pulseClampStandIn = BoundedFrictionSimulation(0.135, 50.0, 80.0, 0.0, 200.0);

    expect(bouncing.frictionFactor(0.0), 0.52);
    expect(bounceBallistic.x(0.0), 50.0);

    final Map<String, Object?> root = fixtureHeader();
    root['frictionFactors'] = frictionFactors;
    root['metrics'] = metricsCases;
    root['userOffsets'] = userOffsets;
    root['boundaryConditions'] = boundaries;
    root['bouncingBallistic'] = <String, Object?>{
      'pixels': 50.0,
      'velocity': 80.0,
      'samples': sampleSimulation(bounceBallistic, times),
    };
    root['clampingBallisticFlutter'] = <String, Object?>{
      'pixels': 50.0,
      'velocity': 80.0,
      'samples': sampleSimulation(clampBallistic, times),
    };
    root['clampingBallisticBoundedFriction'] = <String, Object?>{
      'pixels': 50.0,
      'velocity': 80.0,
      'samples': sampleSimulation(pulseClampStandIn, times),
    };
    root['bouncingSpringBack'] = <String, Object?>{
      'pixels': -40.0,
      'velocity': 0.0,
      'samples': sampleSimulation(bounceSpring, times),
    };
    root['clampingSpringBack'] = <String, Object?>{
      'pixels': -40.0,
      'velocity': 30.0,
      'samples': sampleSimulation(clampSpring, times),
    };
    writeFixture('scrolling_physics_cases.json', root);
  });

  testWidgets('semantics tree cases', (WidgetTester tester) async {
    tester.view.physicalSize = const ui.Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final SemanticsHandle handle = tester.ensureSemantics();

    Rect globalSemanticsRect(SemanticsNode node) {
      // node.rect is in the node's own coordinate system; node.transform maps
      // that system into the parent. Walk to the root to recover global rects
      // comparable with Pulse SemanticsData.rect (T-008 global logical rects).
      Rect rect = node.rect;
      SemanticsNode? current = node;
      while (current != null) {
        final Matrix4? transform = current.transform;
        if (transform != null) {
          rect = MatrixUtils.transformRect(transform, rect);
        }
        current = current.parent;
      }
      return rect;
    }

    List<Map<String, Object?>> snapshot() {
      final List<Map<String, Object?>> nodes = <Map<String, Object?>>[];
      bool visit(SemanticsNode node) {
        final SemanticsData data = node.getSemanticsData();
        if (data.label.isNotEmpty || data.value.isNotEmpty || data.flagsCollection.isButton || data.flagsCollection.isHeader) {
          nodes.add(<String, Object?>{
            'label': data.label,
            'value': data.value,
            'isButton': data.flagsCollection.isButton,
            'isHeader': data.flagsCollection.isHeader,
            'rect': rectToJson(globalSemanticsRect(node)),
          });
        }
        node.visitChildren(visit);
        return true;
      }

      SemanticsOwner? owner;
      for (final RenderView view in tester.binding.renderViews) {
        owner = view.owner?.semanticsOwner ?? owner;
      }
      final SemanticsNode? root = owner?.rootSemanticsNode;
      if (root != null) {
        visit(root);
      }
      return nodes;
    }

    Future<List<Map<String, Object?>>> pumpTree(Widget child) async {
      await tester.pumpWidget(
        Directionality(textDirection: TextDirection.ltr, child: child),
      );
      return snapshot();
    }

    final List<Map<String, Object?>> cases = <Map<String, Object?>>[];

    cases.add(<String, Object?>{
      'name': 'counter_like_button',
      'tree': 'center_column_text_semantics_button',
      'nodes': await pumpTree(
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text('0'),
              Semantics(
                container: true,
                button: true,
                label: 'Increment',
                value: '0',
                child: const SizedBox(
                  width: 120,
                  height: 48,
                  child: Center(child: Text('Increment')),
                ),
              ),
            ],
          ),
        ),
      ),
    });

    cases.add(<String, Object?>{
      'name': 'sibling_labels',
      'tree': 'column_two_semantics_labels',
      'nodes': await pumpTree(
        Column(
          children: <Widget>[
            Semantics(container: true, label: 'Alpha', child: const SizedBox(width: 40, height: 20)),
            Semantics(container: true, label: 'Beta', child: const SizedBox(width: 40, height: 20)),
          ],
        ),
      ),
    });

    cases.add(<String, Object?>{
      'name': 'header_and_text',
      'tree': 'column_header_then_text',
      'nodes': await pumpTree(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Semantics(container: true, header: true, label: 'Title', child: const SizedBox(width: 80, height: 16)),
            const Text('Body'),
          ],
        ),
      ),
    });

    cases.add(<String, Object?>{
      'name': 'merged_descendants',
      'tree': 'semantics_merge_two_texts',
      'nodes': await pumpTree(
        Semantics(
          container: true,
          explicitChildNodes: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const <Widget>[Text('Hello'), Text('World')],
          ),
        ),
      ),
    });

    cases.add(<String, Object?>{
      'name': 'explicit_child_nodes',
      'tree': 'semantics_explicit_two_labels',
      'nodes': await pumpTree(
        Semantics(
          container: true,
          explicitChildNodes: true,
          label: 'Group',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Semantics(container: true, label: 'One', child: const SizedBox(width: 30, height: 10)),
              Semantics(container: true, label: 'Two', child: const SizedBox(width: 30, height: 10)),
            ],
          ),
        ),
      ),
    });

    expect(cases.first['nodes'], isNotEmpty);
    expect(
      (cases.first['nodes']! as List<Map<String, Object?>>).any(
        (Map<String, Object?> n) => n['isButton'] == true,
      ),
      isTrue,
    );

    handle.dispose();
    final Map<String, Object?> root = fixtureHeader();
    root['viewport'] = <String, Object?>{'width': 800.0, 'height': 600.0, 'devicePixelRatio': 1.0};
    root['case_count'] = cases.length;
    root['cases'] = cases;
    writeFixture('semantics_tree_cases.json', root);
  });

  testWidgets('navigation stack trace', (WidgetTester tester) async {
    tester.view.physicalSize = const ui.Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final List<Map<String, Object?>> steps = <Map<String, Object?>>[];
    final _TraceObserver observer = _TraceObserver();
    final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();

    Future<void> pumpNav() async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Navigator(
            key: navKey,
            observers: <NavigatorObserver>[observer],
            onGenerateRoute: (RouteSettings settings) {
              return PageRouteBuilder<void>(
                settings: settings,
                pageBuilder: (_, _, _) => const SizedBox.shrink(),
              );
            },
          ),
        ),
      );
      await tester.pump();
    }

    String? currentName() {
      String? name;
      navKey.currentState!.popUntil((Route<dynamic> route) {
        name = route.settings.name;
        return true;
      });
      return name;
    }

    final List<String?> stack = <String?>[];

    Map<String, Object?> capture(String op) {
      final List<Map<String, Object?>> events = observer.take();
      expect(currentName(), stack.isEmpty ? null : stack.last);
      expect(navKey.currentState!.canPop(), stack.length > 1);
      return <String, Object?>{
        'op': op,
        'stack': List<String?>.of(stack),
        'canPop': navKey.currentState!.canPop(),
        'events': events,
      };
    }

    await pumpNav();
    stack.add('/');
    steps.add(capture('initial'));

    navKey.currentState!.push(
      PageRouteBuilder<void>(
        settings: const RouteSettings(name: 'A'),
        pageBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    stack.add('A');
    steps.add(capture('push_A'));

    navKey.currentState!.push(
      PageRouteBuilder<void>(
        settings: const RouteSettings(name: 'B'),
        pageBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    stack.add('B');
    steps.add(capture('push_B'));

    navKey.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    stack.removeLast();
    steps.add(capture('pop_B'));

    navKey.currentState!.pushReplacement(
      PageRouteBuilder<void>(
        settings: const RouteSettings(name: 'C'),
        pageBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    stack[stack.length - 1] = 'C';
    steps.add(capture('pushReplacement_C'));

    navKey.currentState!.popUntil((Route<dynamic> route) => route.settings.name == '/');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    stack
      ..clear()
      ..add('/');
    steps.add(capture('popUntil_root'));

    expect(steps.first['stack'], <String?>['/']);
    expect(steps[1]['stack'], <String?>['/', 'A']);

    // Declarative pages sequence from T-019 / navigator.dart update_pages.
    final _TraceObserver pageObserver = _TraceObserver();
    final GlobalKey<NavigatorState> pageKey = GlobalKey<NavigatorState>();
    Future<void> show(List<String?> names) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Navigator(
            key: pageKey,
            observers: <NavigatorObserver>[pageObserver],
            pages: names.map(_Screen.new).toList(),
            onDidRemovePage: (_) {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    final List<Map<String, Object?>> pageSteps = <Map<String, Object?>>[];
    Future<void> recordPages(String op, List<String?> names) async {
      await show(names);
      pageSteps.add(<String, Object?>{
        'op': op,
        'pages': names,
        'stack': names,
        'events': pageObserver.take(),
      });
    }

    await recordPages('pages_root_A', <String?>['/', 'A']);
    await recordPages('pages_root_B', <String?>['/', 'B']);
    await recordPages('pages_root_B_C', <String?>['/', 'B', 'C']);
    await recordPages('pages_root', <String?>['/']);

    expect(pageSteps[1]['events'], isNotEmpty);

    final Map<String, Object?> root = fixtureHeader();
    root['imperative'] = steps;
    root['pages'] = pageSteps;
    writeFixture('navigation_stack_trace.json', root);
  });
}

class _TraceObserver extends NavigatorObserver {
  final List<Map<String, Object?>> events = <Map<String, Object?>>[];

  List<Map<String, Object?>> take() {
    final List<Map<String, Object?>> out = List<Map<String, Object?>>.of(events);
    events.clear();
    return out;
  }

  void log(String action, Route<dynamic> route, Route<dynamic>? previous) {
    events.add(<String, Object?>{
      'action': action,
      'route': route.settings.name,
      'previous': previous?.settings.name,
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      log('push', route, previousRoute);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      log('pop', route, previousRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      log('remove', route, previousRoute);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    events.add(<String, Object?>{
      'action': 'replace',
      'route': newRoute?.settings.name,
      'previous': oldRoute?.settings.name,
    });
  }
}

class _Screen extends Page<void> {
  _Screen(String? name) : super(name: name, key: name == null ? null : ValueKey<String>(name));

  @override
  Route<void> createRoute(BuildContext context) => PageRouteBuilder<void>(
    settings: this,
    pageBuilder: (_, _, _) => const SizedBox.shrink(),
  );
}
