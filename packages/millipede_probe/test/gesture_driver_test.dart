import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:millipede_probe/src/element_registry.dart';
import 'package:millipede_probe/src/gesture_driver.dart';
import 'package:millipede_probe/src/tree_reader.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

/// Snapshot and return the id of the first element matching [type].
String _idOf(ElementRegistry registry, String type) {
  final elements = (TreeReader(registry).snapshot()['elements']! as List)
      .cast<Map<String, Object?>>();
  return elements.firstWhere((e) => e['type'] == type)['id']! as String;
}

/// Snapshot and return all element ids of the given [type], in tree order.
List<String> _idsOf(ElementRegistry registry, String type) =>
    (TreeReader(registry).snapshot()['elements']! as List)
        .cast<Map<String, Object?>>()
        .where((e) => e['type'] == type)
        .map((e) => e['id']! as String)
        .toList();

/// Await [action] while pumping frames so endOfFrame/animations complete.
Future<T> _pumped<T>(WidgetTester tester, Future<T> action) async {
  T? result;
  var done = false;
  action.then((r) {
    result = r;
    done = true;
  });
  for (var i = 0; i < 60 && !done; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(done, isTrue, reason: 'action did not complete within 60 frames');
  return result as T;
}

void main() {
  testWidgets('tap fires onPressed via real pointer events', (tester) async {
    var tapped = false;
    await tester.pumpWidget(_wrap(Center(
      child: ElevatedButton(
          onPressed: () => tapped = true, child: const Text('Go')),
    )));
    final registry = ElementRegistry();
    final id = _idOf(registry, 'button');
    await _pumped(tester, GestureDriver(registry).tap(id));
    expect(tapped, isTrue);
  });

  testWidgets('type focuses the field and fills it', (tester) async {
    final controller = TextEditingController();
    await tester.pumpWidget(_wrap(TextField(
        controller: controller,
        decoration: const InputDecoration(labelText: 'Email'))));
    final registry = ElementRegistry();
    final id = _idOf(registry, 'textField');
    await _pumped(
        tester, GestureDriver(registry).type(id, 'user@demo.com'));
    expect(controller.text, 'user@demo.com');
  });

  testWidgets('scroll moves a ListView', (tester) async {
    final controller = ScrollController();
    await tester.pumpWidget(_wrap(ListView.builder(
      controller: controller,
      itemCount: 100,
      itemBuilder: (_, i) => SizedBox(height: 48, child: Text('Item $i')),
    )));
    final registry = ElementRegistry();
    final id = _idOf(registry, 'scrollable');
    await _pumped(tester, GestureDriver(registry).scroll(id, 300));
    expect(controller.offset, greaterThan(100));
  });

  testWidgets('tap auto-scrolls an off-viewport (but mounted) target',
      (tester) async {
    var tapped = false;
    final scrollController = ScrollController();
    await tester.pumpWidget(_wrap(SingleChildScrollView(
      controller: scrollController,
      child: Column(children: [
        ElevatedButton(
            onPressed: () => tapped = true, child: const Text('Buy')),
        const SizedBox(height: 3000),
      ]),
    )));
    final registry = ElementRegistry();
    final id = _idOf(registry, 'button');
    scrollController.jumpTo(2000); // button scrolled out of view, still mounted
    await tester.pump();
    await _pumped(tester, GestureDriver(registry).tap(id));
    expect(tapped, isTrue);
  });

  testWidgets('unknown id throws MilliStaleElementException', (tester) async {
    await tester.pumpWidget(_wrap(const Text('x')));
    final driver = GestureDriver(ElementRegistry());
    expect(() => driver.tap('m999'),
        throwsA(isA<MilliStaleElementException>()));
  });

  testWidgets('type on a non-editable throws MilliActionException',
      (tester) async {
    await tester.pumpWidget(_wrap(const Text('just text')));
    final registry = ElementRegistry();
    final id = _idOf(registry, 'text');
    await expectLater(GestureDriver(registry).type(id, 'nope'),
        throwsA(isA<MilliActionException>()));
  });

  testWidgets('long_press fires onLongPress', (tester) async {
    var longPressed = false;
    await tester.pumpWidget(_wrap(Center(
      child: ElevatedButton(
        onPressed: () {},
        onLongPress: () => longPressed = true,
        child: const Text('Hold me'),
      ),
    )));
    final registry = ElementRegistry();
    final id = _idOf(registry, 'button');
    await _pumped(tester, GestureDriver(registry).longPress(id));
    expect(longPressed, isTrue);
  });

  testWidgets('double_tap fires onDoubleTap', (tester) async {
    var doubled = false;
    await tester.pumpWidget(_wrap(Center(
      child: GestureDetector(
        onTap: () {},
        onDoubleTap: () => doubled = true,
        child: Container(width: 120, height: 120, color: const Color(0xFF2196F3)),
      ),
    )));
    final registry = ElementRegistry();
    final id = _idOf(registry, 'tappable');
    await _pumped(tester, GestureDriver(registry).doubleTap(id));
    expect(doubled, isTrue);
  });

  testWidgets('swipe left dismisses a Dismissible', (tester) async {
    var dismissed = false;
    await tester.pumpWidget(_wrap(ListView(children: [
      Dismissible(
        key: const ValueKey('row0'),
        onDismissed: (_) => dismissed = true,
        child: const SizedBox(height: 64, child: Text('Swipe me')),
      ),
    ])));
    final registry = ElementRegistry();
    final id = _idOf(registry, 'text');
    await _pumped(tester, GestureDriver(registry).swipe(id, 'left', distance: 400));
    await tester.pumpAndSettle();
    expect(dismissed, isTrue);
  });

  testWidgets('swipe rejects a bad direction', (tester) async {
    await tester.pumpWidget(_wrap(const Text('x')));
    final registry = ElementRegistry();
    final id = _idOf(registry, 'text');
    await expectLater(GestureDriver(registry).swipe(id, 'sideways'),
        throwsA(isA<MilliActionException>()));
  });

  testWidgets('drag reorders a ReorderableListView', (tester) async {
    final items = ['A', 'B', 'C'];
    await tester.pumpWidget(_wrap(StatefulBuilder(
      builder: (context, setState) => ReorderableListView(
        onReorder: (oldIndex, newIndex) => setState(() {
          if (newIndex > oldIndex) newIndex -= 1;
          items.insert(newIndex, items.removeAt(oldIndex));
        }),
        children: [
          for (final label in items)
            SizedBox(
                key: ValueKey(label), height: 72, child: Text(label)),
        ],
      ),
    )));
    final registry = ElementRegistry();
    final ids = _idsOf(registry, 'text');
    await _pumped(
        tester, GestureDriver(registry).drag(ids.first, ids.last, holdMs: 600));
    await tester.pumpAndSettle();
    expect(items.first, isNot('A'));
  });

  testWidgets('pinch out reports a scale > 1', (tester) async {
    double? captured;
    await tester.pumpWidget(_wrap(Center(
      child: GestureDetector(
        onTap: () {},
        onScaleUpdate: (d) => captured = d.scale,
        child: Container(width: 200, height: 200, color: const Color(0xFF4CAF50)),
      ),
    )));
    final registry = ElementRegistry();
    final id = _idOf(registry, 'tappable');
    await _pumped(tester, GestureDriver(registry).pinch(id, 2.0));
    await tester.pump(const Duration(milliseconds: 50));
    expect(captured, isNotNull);
    expect(captured!, greaterThan(1.0));
  });

  testWidgets('pinch rejects a non-positive scale', (tester) async {
    await tester.pumpWidget(_wrap(const Text('x')));
    final registry = ElementRegistry();
    final id = _idOf(registry, 'text');
    await expectLater(GestureDriver(registry).pinch(id, 0),
        throwsA(isA<MilliActionException>()));
  });
}
