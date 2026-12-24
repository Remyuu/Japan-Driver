import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Switches to another browser tab for [duration] and back.
Future<void> hideAndShowPage(
  WidgetTester tester, {
  Duration duration = const Duration(seconds: 1),
}) async {
  tester.binding
    ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
    ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  await tester.pump(duration);
  tester.binding
    ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
    ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pump();
}
