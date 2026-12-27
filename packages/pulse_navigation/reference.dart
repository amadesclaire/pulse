// Standalone pinned Flutter observer probe. See docs/evidence/T-019.md.
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class Trace extends NavigatorObserver {
  final pushed = <String?, Route>{};

  void log(String action, Route route, Route? previous) {
    if (action == 'push') pushed[route.settings.name] = route;
    stderr.writeln(
      '$action ${route.settings.name} after ${previous?.settings.name}',
    );
  }

  @override
  void didPush(Route route, Route? previousRoute) =>
      log('push', route, previousRoute);

  @override
  void didPop(Route route, Route? previousRoute) =>
      log('pop', route, previousRoute);

  @override
  void didRemove(Route route, Route? previousRoute) =>
      log('remove', route, previousRoute);
}

class Screen extends Page<void> {
  Screen(String? name) : super(name: name, key: name == null ? null : ValueKey(name));

  @override
  Route<void> createRoute(BuildContext context) => PageRouteBuilder<void>(
    settings: this,
    pageBuilder: (_, _, _) => const SizedBox(),
  );
}

Future<void> main() async {
  final tester = AutomatedTestWidgetsFlutterBinding.ensureInitialized();
  await tester.runTest(() async {
    final observer = Trace();
    var key = GlobalKey<NavigatorState>();
    Future<void> show(List<String?> names) async {
      tester.attachRootWidget(
        tester.wrapWithDefaultView(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Navigator(
              key: key,
              observers: [observer],
              pages: names.map(Screen.new).toList(),
              onDidRemovePage: (_) {},
            ),
          ),
        ),
      );
      tester.scheduleFrame();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    await show(['/', 'A']);
    await show(['/', 'B']);
    await show(['/', 'B', 'C']);
    await show(['/']);
    await show(['/', 'A', null]);
    final old = observer.pushed[null]!;
    await show(['/', null, 'B']);
    stderr.writeln('fresh anonymous: ${!identical(old, observer.pushed[null])}');

    Future<void> replacement(List<String> initial, String target, String name,
        {bool push = false, bool drop = false}) async {
      key = GlobalKey<NavigatorState>();
      await show(initial);
      final nav = key.currentState!;
      final route = PageRouteBuilder<void>(
        settings: RouteSettings(name: name),
        pageBuilder: (_, _, _) => const SizedBox(),
      );
      if (push) {
        nav.pushReplacement(route);
      } else {
        nav.replace(oldRoute: observer.pushed[target]!, newRoute: route);
      }
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await show(drop ? ['/'] : initial);
      final names = <String?>[];
      nav.popUntil((route) {
        names.add(route.settings.name);
        return route.isFirst;
      });
      stderr.writeln('restored: ${names.reversed.toList()}');
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    await replacement(['/', 'A'], 'A', 'R');
    await replacement(['/', 'A'], 'A', 'R2', push: true);
    await replacement(['/', 'A', 'B'], 'A', 'R');
    await replacement(['/', 'A'], '/', 'R0');
    await replacement(['/', 'A'], 'A', 'R', drop: true);
  }, () {});
}
