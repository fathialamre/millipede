import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'element_registry.dart';

class MilliActionException implements Exception {
  MilliActionException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}

/// Synthesizes real gestures against registry elements.
class GestureDriver {
  GestureDriver(this.registry);

  final ElementRegistry registry;

  // High base so synthetic pointers never collide with real ones.
  static int _pointerId = 42000;

  static const Map<String, Offset> _swipeDirections = {
    'up': Offset(0, -1),
    'down': Offset(0, 1),
    'left': Offset(-1, 0),
    'right': Offset(1, 0),
  };

  Future<Map<String, Object?>> tap(String id) async {
    final element = registry.lookup(id);
    await _ensureVisible(element);
    final center = _centerOf(element, id);
    final pointer = ++_pointerId;
    GestureBinding.instance
        .handlePointerEvent(PointerDownEvent(pointer: pointer, position: center));
    GestureBinding.instance
        .handlePointerEvent(PointerUpEvent(pointer: pointer, position: center));
    await SchedulerBinding.instance.endOfFrame;
    return {
      'tapped': id,
      'at': {'x': center.dx.round(), 'y': center.dy.round()},
    };
  }

  Future<Map<String, Object?>> type(String id, String text) async {
    final element = registry.lookup(id);
    await _ensureVisible(element);
    final state = _editableStateOf(element);
    if (state == null) {
      throw MilliActionException(
          'not_editable', '$id is not a text field. Take a new snapshot.');
    }
    state.requestKeyboard();
    state.updateEditingValue(TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    ));
    await SchedulerBinding.instance.endOfFrame;
    return {'typed': text, 'into': id};
  }

  Future<Map<String, Object?>> scroll(String id, double dy) async {
    final element = registry.lookup(id);
    await _ensureVisible(element);
    final start = _centerOf(element, id);
    final pointer = ++_pointerId;
    final binding = GestureBinding.instance;
    binding.handlePointerEvent(
        PointerDownEvent(pointer: pointer, position: start));
    const steps = 8;
    final delta = Offset(0, -dy / steps);
    var position = start;
    for (var i = 0; i < steps; i++) {
      position += delta;
      binding.handlePointerEvent(PointerMoveEvent(
          pointer: pointer, position: position, delta: delta));
      await SchedulerBinding.instance.endOfFrame;
    }
    binding.handlePointerEvent(
        PointerUpEvent(pointer: pointer, position: position));
    await SchedulerBinding.instance.endOfFrame;
    return {'scrolled': id, 'dy': dy};
  }

  Future<Map<String, Object?>> longPress(String id, {int holdMs = 600}) async {
    final element = registry.lookup(id);
    await _ensureVisible(element);
    final center = _centerOf(element, id);
    final pointer = ++_pointerId;
    final binding = GestureBinding.instance;
    binding.handlePointerEvent(
        PointerDownEvent(pointer: pointer, position: center));
    await Future<void>.delayed(Duration(milliseconds: holdMs));
    binding.handlePointerEvent(
        PointerUpEvent(pointer: pointer, position: center));
    await SchedulerBinding.instance.endOfFrame;
    return {'longPressed': id, 'holdMs': holdMs};
  }

  Future<Map<String, Object?>> doubleTap(String id) async {
    final element = registry.lookup(id);
    await _ensureVisible(element);
    final center = _centerOf(element, id);
    final binding = GestureBinding.instance;
    void tapOnce() {
      final pointer = ++_pointerId;
      binding.handlePointerEvent(
          PointerDownEvent(pointer: pointer, position: center));
      binding.handlePointerEvent(
          PointerUpEvent(pointer: pointer, position: center));
    }

    tapOnce();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    tapOnce();
    // Wait long enough for DoubleTapGestureRecognizer's 40 ms countdown to
    // fire and confirm the gesture, then settle the frame.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await SchedulerBinding.instance.endOfFrame;
    return {'doubleTapped': id};
  }

  Future<void> _pointerDrag(Offset from, Offset to,
      {int steps = 8, int holdMs = 0}) async {
    final pointer = ++_pointerId;
    final binding = GestureBinding.instance;
    binding.handlePointerEvent(
        PointerDownEvent(pointer: pointer, position: from));
    if (holdMs > 0) {
      await Future<void>.delayed(Duration(milliseconds: holdMs));
    }
    final delta =
        Offset((to.dx - from.dx) / steps, (to.dy - from.dy) / steps);
    var position = from;
    for (var i = 0; i < steps; i++) {
      position += delta;
      binding.handlePointerEvent(
          PointerMoveEvent(pointer: pointer, position: position, delta: delta));
      await SchedulerBinding.instance.endOfFrame;
    }
    binding.handlePointerEvent(
        PointerUpEvent(pointer: pointer, position: position));
    await SchedulerBinding.instance.endOfFrame;
  }

  Future<Map<String, Object?>> drag(String id, String toId,
      {int holdMs = 0}) async {
    final source = registry.lookup(id);
    await _ensureVisible(source);
    final from = _centerOf(source, id);
    final target = registry.lookup(toId);
    final to = _centerOf(target, toId);
    await _pointerDrag(from, to, holdMs: holdMs);
    return {'dragged': id, 'to': toId, 'holdMs': holdMs};
  }

  Future<Map<String, Object?>> pinch(String id, double scale) async {
    if (scale <= 0) {
      throw MilliActionException('bad_scale', 'scale must be > 0, got $scale.');
    }
    final element = registry.lookup(id);
    await _ensureVisible(element);
    final center = _centerOf(element, id);
    const gap = 120.0;
    final binding = GestureBinding.instance;
    final p1 = ++_pointerId;
    final p2 = ++_pointerId;
    var a = center - const Offset(gap / 2, 0);
    var b = center + const Offset(gap / 2, 0);
    final endA = center - Offset(gap / 2 * scale, 0);
    final endB = center + Offset(gap / 2 * scale, 0);
    binding.handlePointerEvent(PointerDownEvent(pointer: p1, position: a));
    binding.handlePointerEvent(PointerDownEvent(pointer: p2, position: b));
    await SchedulerBinding.instance.endOfFrame;
    const steps = 8;
    final da = Offset((endA.dx - a.dx) / steps, (endA.dy - a.dy) / steps);
    final db = Offset((endB.dx - b.dx) / steps, (endB.dy - b.dy) / steps);
    for (var i = 0; i < steps; i++) {
      a += da;
      b += db;
      binding.handlePointerEvent(
          PointerMoveEvent(pointer: p1, position: a, delta: da));
      binding.handlePointerEvent(
          PointerMoveEvent(pointer: p2, position: b, delta: db));
      await SchedulerBinding.instance.endOfFrame;
    }
    binding.handlePointerEvent(PointerUpEvent(pointer: p1, position: a));
    binding.handlePointerEvent(PointerUpEvent(pointer: p2, position: b));
    await SchedulerBinding.instance.endOfFrame;
    return {'pinched': id, 'scale': scale};
  }

  Future<Map<String, Object?>> swipe(String id, String direction,
      {double distance = 200}) async {
    final unit = _swipeDirections[direction];
    if (unit == null) {
      throw MilliActionException('bad_direction',
          'direction must be up|down|left|right, got "$direction".');
    }
    final element = registry.lookup(id);
    await _ensureVisible(element);
    final from = _centerOf(element, id);
    final to = from + unit * distance;
    await _pointerDrag(from, to, steps: 6);
    return {'swiped': id, 'direction': direction, 'distance': distance};
  }

  Offset _centerOf(Element element, String id) {
    final ro = element.renderObject;
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) {
      throw MilliStaleElementException(id);
    }
    return MatrixUtils.transformPoint(
        ro.getTransformTo(null), ro.size.center(Offset.zero));
  }

  Future<void> _ensureVisible(Element element) async {
    try {
      await Scrollable.ensureVisible(element,
          alignment: 0.5, duration: const Duration(milliseconds: 100));
    } on Object {
      // No enclosing scrollable, or it is not scrollable right now — the
      // subsequent hit test will surface a real failure if there is one.
    }
  }

  EditableTextState? _editableStateOf(Element element) {
    if (element is StatefulElement && element.state is EditableTextState) {
      return element.state as EditableTextState;
    }
    EditableTextState? found;
    void walk(Element e) {
      if (found != null) return;
      if (e is StatefulElement && e.state is EditableTextState) {
        found = e.state as EditableTextState;
      } else {
        e.visitChildren(walk);
      }
    }

    element.visitChildren(walk);
    return found;
  }
}
