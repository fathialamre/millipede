import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:millipede_probe/src/element_registry.dart';
import 'package:millipede_probe/src/tree_reader.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('denoises a login screen to labeled elements', (tester) async {
    await tester.pumpWidget(_wrap(Column(children: [
      const Text('Welcome'),
      const TextField(
          decoration: InputDecoration(labelText: 'Email')),
      TextField(
          controller: TextEditingController(text: 'secret'),
          decoration: const InputDecoration(hintText: 'Password')),
      ElevatedButton(onPressed: () {}, child: const Text('Login')),
    ])));
    final registry = ElementRegistry();
    final snap = TreeReader(registry).snapshot();
    final elements = (snap['elements']! as List).cast<Map<String, Object?>>();

    expect(elements.length, 4, reason: 'noise containers must be dropped');
    expect(elements.map((e) => e['type']).toSet(),
        {'text', 'textField', 'button'});

    final button =
        elements.singleWhere((e) => e['type'] == 'button');
    expect(button['label'], 'Login');
    expect(button['tappable'], true);
    // Button text absorbed — no standalone 'Login' text element.
    expect(
        elements.where(
            (e) => e['type'] == 'text' && e['text'] == 'Login'),
        isEmpty);

    final email = elements.singleWhere((e) => e['label'] == 'Email');
    expect(email['editable'], true);
    final password =
        elements.singleWhere((e) => e['label'] == 'Password');
    expect(password['text'], 'secret');

    for (final e in elements) {
      expect(e['id'], matches(RegExp(r'^m\d+$')));
      expect((e['rect']! as Map)['w'], greaterThan(0));
    }
  });

  testWidgets('ids are monotonic; stale ids throw after new snapshot',
      (tester) async {
    await tester.pumpWidget(_wrap(const Text('one')));
    final registry = ElementRegistry();
    final reader = TreeReader(registry);
    final first = (reader.snapshot()['elements']! as List)
        .cast<Map<String, Object?>>();
    final firstId = first.single['id']! as String;

    await tester.pumpWidget(_wrap(const Text('two')));
    final second = (reader.snapshot()['elements']! as List)
        .cast<Map<String, Object?>>();
    final secondId = second.single['id']! as String;

    expect(secondId, isNot(firstId), reason: 'counter never resets');
    expect(() => registry.lookup(firstId),
        throwsA(isA<MilliStaleElementException>()));
    expect(registry.lookup(secondId), isA<Object>());
  });

  testWidgets('offscreen elements are filtered out', (tester) async {
    await tester.pumpWidget(_wrap(SingleChildScrollView(
      child: Column(children: [
        const Text('above fold'),
        const SizedBox(height: 5000),
        const Text('below fold'),
      ]),
    )));
    final snap = TreeReader(ElementRegistry()).snapshot();
    final texts = (snap['elements']! as List)
        .cast<Map<String, Object?>>()
        .where((e) => e['type'] == 'text')
        .map((e) => e['text'])
        .toList();
    expect(texts, contains('above fold'));
    expect(texts, isNot(contains('below fold')));
  });

  testWidgets('long ListView stays compact and is marked scrollable',
      (tester) async {
    await tester.pumpWidget(_wrap(ListView.builder(
      itemCount: 100,
      itemBuilder: (_, i) => ListTile(title: Text('Item $i')),
    )));
    final elements = (TreeReader(ElementRegistry()).snapshot()['elements']!
            as List)
        .cast<Map<String, Object?>>();
    expect(elements.length, lessThan(30));
    expect(elements.any((e) => e['scrollable'] == true), isTrue);
    expect(
        elements.any((e) => e['text'] == 'Item 0'), isTrue);
  });

  testWidgets('switch is emitted as a tappable switch', (tester) async {
    await tester.pumpWidget(
        _wrap(Switch(value: true, onChanged: (_) {})));
    final elements = (TreeReader(ElementRegistry()).snapshot()['elements']!
            as List)
        .cast<Map<String, Object?>>();
    final sw = elements.singleWhere((e) => e['type'] == 'switch');
    expect(sw['tappable'], true);
  });

  testWidgets('snapshot includes the logical screen size', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Center(child: Text('hi')))));
    final snap = TreeReader(ElementRegistry.instance).snapshot();
    final screen = snap['screen'] as Map<String, Object?>;
    expect(screen['w'], greaterThan(0));
    expect(screen['h'], greaterThan(0));
  });
}
