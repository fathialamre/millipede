import 'package:flutter/widgets.dart';

/// Maps snapshot ids (m1, m2, …) to live Elements.
///
/// The counter is monotonic for the whole app session so a stale id can
/// never silently collide with a fresh element. beginSnapshot() clears the
/// map: only ids from the latest snapshot are actionable.
class ElementRegistry {
  static final ElementRegistry instance = ElementRegistry();

  int _counter = 0;
  int generation = 0;
  final Map<String, Element> _byId = {};

  void beginSnapshot() {
    generation++;
    _byId.clear();
  }

  String register(Element element) {
    final id = 'm${++_counter}';
    _byId[id] = element;
    return id;
  }

  Element lookup(String id) {
    final element = _byId[id];
    if (element == null || !element.mounted) {
      throw MilliStaleElementException(id);
    }
    return element;
  }
}

class MilliStaleElementException implements Exception {
  MilliStaleElementException(this.id);

  final String id;

  @override
  String toString() =>
      'stale_element: $id is not in the latest snapshot or its widget was '
      'rebuilt. Take a new snapshot and use a fresh id.';
}
