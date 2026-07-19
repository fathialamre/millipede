import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:millipede_probe/src/dispatcher.dart';
import 'package:millipede_probe/src/element_registry.dart';
import 'package:millipede_probe/src/route_tracker.dart';

MilliDispatcher _fresh() {
  final registry = ElementRegistry();
  return MilliDispatcher(registry: registry, routes: RouteTracker());
}

void main() {
  testWidgets('snapshot returns elements plus current route', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Text('hello'))));
    final d = _fresh();
    final result = await d.handle('snapshot', {});
    expect(result['route'], isA<String>());
    expect((result['elements']! as List), isNotEmpty);
  });

  testWidgets('tap through the dispatcher fires the button', (tester) async {
    var tapped = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ElevatedButton(
                onPressed: () => tapped = true,
                child: const Text('Go')))));
    final d = _fresh();
    final snap = await d.handle('snapshot', {});
    final id = ((snap['elements']! as List).cast<Map<String, Object?>>())
        .firstWhere((e) => e['type'] == 'button')['id']! as String;
    final tapFuture = d.handle('tap', {'id': id});
    await tester.pump(const Duration(milliseconds: 100));
    final result = await tapFuture;
    expect(result.containsKey('error'), isFalse, reason: '$result');
    expect(tapped, isTrue);
  });

  testWidgets('stale id returns structured stale_element error',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Text('x')));
    final d = _fresh();
    final result = await d.handle('tap', {'id': 'm999'});
    expect((result['error']! as Map)['code'], 'stale_element');
  });

  testWidgets('unknown method and missing param are structured errors',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Text('x')));
    final d = _fresh();
    expect(((await d.handle('teleport', {}))['error']! as Map)['code'],
        'unknown_method');
    expect(((await d.handle('tap', {}))['error']! as Map)['code'],
        'missing_param');
  });

  testWidgets('logs and network methods return tails', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Text('x')));
    final d = _fresh();
    final logs = await d.handle('logs', {'limit': '5'});
    expect(logs['logs'], isA<List<Object?>>());
    final net = await d.handle('network', {});
    expect(net['requests'], isA<List<Object?>>());
  });

  testWidgets('longPress through the dispatcher fires', (tester) async {
    var longPressed = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ElevatedButton(
                onPressed: () {},
                onLongPress: () => longPressed = true,
                child: const Text('Hold')))));
    final d = _fresh();
    final snap = await d.handle('snapshot', {});
    final id = ((snap['elements']! as List).cast<Map<String, Object?>>())
        .firstWhere((e) => e['type'] == 'button')['id']! as String;
    final future = d.handle('longPress', {'id': id, 'holdMs': '600'});
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final result = await future;
    expect(result.containsKey('error'), isFalse, reason: '$result');
    expect(longPressed, isTrue);
  });

  testWidgets('doubleTap through the dispatcher fires', (tester) async {
    var doubled = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: GestureDetector(
                onTap: () {},
                onDoubleTap: () => doubled = true,
                child: Container(
                    width: 120, height: 120, color: const Color(0xFF2196F3))))));
    final d = _fresh();
    final snap = await d.handle('snapshot', {});
    final id = ((snap['elements']! as List).cast<Map<String, Object?>>())
        .firstWhere((e) => e['type'] == 'tappable')['id']! as String;
    final future = d.handle('doubleTap', {'id': id});
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final result = await future;
    expect(result.containsKey('error'), isFalse, reason: '$result');
    expect(doubled, isTrue);
  });

  testWidgets('swipe through the dispatcher dismisses a row', (tester) async {
    var dismissed = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ListView(children: [
      Dismissible(
        key: const ValueKey('r0'),
        onDismissed: (_) => dismissed = true,
        child: const SizedBox(height: 64, child: Text('row')),
      ),
    ]))));
    final d = _fresh();
    final snap = await d.handle('snapshot', {});
    final id = ((snap['elements']! as List).cast<Map<String, Object?>>())
        .firstWhere((e) => e['type'] == 'text')['id']! as String;
    final future = d.handle('swipe', {'id': id, 'direction': 'left', 'distance': '400'});
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final result = await future;
    expect(result.containsKey('error'), isFalse, reason: '$result');
    await tester.pumpAndSettle();
    expect(dismissed, isTrue);
  });

  testWidgets('drag with a stale toId returns stale_element', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ElevatedButton(
                onPressed: () {}, child: const Text('Src')))));
    final d = _fresh();
    final snap = await d.handle('snapshot', {});
    final id = ((snap['elements']! as List).cast<Map<String, Object?>>())
        .firstWhere((e) => e['type'] == 'button')['id']! as String;
    final result = await d.handle('drag', {'id': id, 'toId': 'm999'});
    expect((result['error']! as Map)['code'], 'stale_element');
  });

  testWidgets('pinch through the dispatcher updates scale', (tester) async {
    double? captured;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: GestureDetector(
                onTap: () {},
                onScaleUpdate: (d) => captured = d.scale,
                child: Container(
                    width: 200, height: 200, color: const Color(0xFF4CAF50))))));
    final d = _fresh();
    final snap = await d.handle('snapshot', {});
    final id = ((snap['elements']! as List).cast<Map<String, Object?>>())
        .firstWhere((e) => e['type'] == 'tappable')['id']! as String;
    final future = d.handle('pinch', {'id': id, 'scale': '2.0'});
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final result = await future;
    expect(result.containsKey('error'), isFalse, reason: '$result');
    expect(captured, isNotNull);
  });
}
