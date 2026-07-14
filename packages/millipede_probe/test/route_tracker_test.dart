import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:millipede_probe/src/route_tracker.dart';

void main() {
  test('waitForRoute resolves after a change settles', () async {
    final tracker = RouteTracker();
    tracker.onRouteChanged('/login');
    final future = tracker.waitForRoute(timeoutMs: 3000, quietMs: 100);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    tracker.onRouteChanged('/home');
    final result = await future;
    expect(result['route'], '/home');
    expect(result['changed'], true);
  });

  test('waitForRoute times out as unchanged when nothing navigates',
      () async {
    final tracker = RouteTracker();
    tracker.onRouteChanged('/login');
    final result =
        await tracker.waitForRoute(timeoutMs: 300, quietMs: 100);
    expect(result['route'], '/login');
    expect(result['changed'], false);
  });

  test('rapid changes only settle after quiet period', () async {
    final tracker = RouteTracker();
    tracker.onRouteChanged('/a');
    final future = tracker.waitForRoute(timeoutMs: 3000, quietMs: 200);
    tracker.onRouteChanged('/b');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    tracker.onRouteChanged('/c'); // resets the quiet window
    final result = await future;
    expect(result['route'], '/c');
    expect(result['changed'], true);
  });

  testWidgets('MilliRouteObserver tracks push and pop', (tester) async {
    final tracker = RouteTracker();
    final observer = MilliRouteObserver(tracker);
    await tester.pumpWidget(MaterialApp(
      navigatorObservers: [observer],
      routes: {
        '/': (_) => Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.pushNamed(context, '/second'),
                child: const Text('go'),
              ),
            ),
        '/second': (_) => const Text('second'),
      },
    ));
    expect(tracker.current, '/');
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(tracker.current, '/second');
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(tracker.current, '/');
  });
}
