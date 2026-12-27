// Standalone pinned Flutter observer probe. See docs/evidence/T-019.md.
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class Trace extends NavigatorObserver {
  void log(String action, Route route, Route? previous) {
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
  Screen(String name) : super(name: name, key: ValueKey(name));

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
    Future<void> show(List<String> names) async {
      tester.attachRootWidget(
        tester.wrapWithDefaultView(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Navigator(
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
  }, () {});
}
