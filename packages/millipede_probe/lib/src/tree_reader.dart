import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'element_registry.dart';

enum _Kind { tappable, editable, text, icon, image, toggle, scrollable, none }

/// Walks the live element tree and produces a denoised, labeled element list.
class TreeReader {
  TreeReader(this.registry);

  final ElementRegistry registry;

  Map<String, Object?> snapshot() {
    registry.beginSnapshot();
    final elements = <Map<String, Object?>>[];
    final root = WidgetsBinding.instance.rootElement;
    if (root != null) _visit(root, elements);
    final size = RendererBinding.instance.renderViews.first.size;
    return {
      'generation': registry.generation,
      'elements': elements,
      'screen': {'w': size.width.round(), 'h': size.height.round()},
    };
  }

  void _visit(Element element, List<Map<String, Object?>> out) {
    switch (_classify(element.widget)) {
      case _Kind.none:
        element.visitChildren((c) => _visit(c, out));
      case _Kind.scrollable:
        if (_isVisible(element)) {
          out.add(_info(element, 'scrollable', scrollable: true));
        }
        element.visitChildren((c) => _visit(c, out));
      case _Kind.tappable:
        if (_isVisible(element)) {
          out.add(_info(element, _tappableType(element.widget),
              tappable: true, label: _collectText(element)));
        }
        // Recurse only looking for nested toggles (Switch / Checkbox).
        // This surfaces the Switch inside a SwitchListTile whose InkWell
        // absorbs normal traversal, without duplicating text/icon children.
        element.visitChildren((c) => _visitToggleOnly(c, out));
      case _Kind.toggle:
        if (_isVisible(element)) {
          out.add(_info(element,
              element.widget is Checkbox ? 'checkbox' : 'switch',
              tappable: true));
        }
      case _Kind.editable:
        if (_isVisible(element)) {
          out.add(_info(element, 'textField',
              editable: true,
              label: _fieldLabel(element.widget),
              text: _fieldValue(element)));
        }
      case _Kind.text:
        if (_isVisible(element)) {
          final w = element.widget;
          final content = w is Text
              ? (w.data ?? w.textSpan?.toPlainText())
              : (w as RichText).text.toPlainText();
          out.add(_info(element, 'text', text: content));
        }
      case _Kind.icon:
        if (_isVisible(element)) {
          final icon = element.widget as Icon;
          out.add(_info(element, 'icon',
              label: icon.semanticLabel ?? icon.icon?.toString()));
        }
      case _Kind.image:
        if (_isVisible(element)) {
          final image = element.widget as Image;
          out.add(_info(element, 'image', label: image.semanticLabel));
        }
    }
  }

  /// Walks [element]'s subtree looking ONLY for toggle widgets (Switch /
  /// Checkbox), recursing through tappables and structural widgets but NOT
  /// emitting them. Text, icons, images, and editable elements are ignored
  /// (they are already captured by their ancestor's label / the normal pass).
  void _visitToggleOnly(Element element, List<Map<String, Object?>> out) {
    switch (_classify(element.widget)) {
      case _Kind.toggle:
        if (_isVisible(element)) {
          out.add(_info(element,
              element.widget is Checkbox ? 'checkbox' : 'switch',
              tappable: true));
        }
      case _Kind.tappable:
      case _Kind.none:
      case _Kind.scrollable:
        element.visitChildren((c) => _visitToggleOnly(c, out));
      default:
        break; // text / icon / image / editable — stop here
    }
  }

  _Kind _classify(Widget w) {
    if (w is TextField || w is CupertinoTextField || w is EditableText) {
      return _Kind.editable;
    }
    if (w is ButtonStyleButton ||
        w is IconButton ||
        w is FloatingActionButton ||
        w is CupertinoButton) {
      return _Kind.tappable;
    }
    // InkResponse covers InkWell AND material internals like
    // BottomNavigationBar tab targets.
    if (w is InkResponse && w.onTap != null) return _Kind.tappable;
    if (w is GestureDetector && w.onTap != null) return _Kind.tappable;
    if (w is Switch || w is Checkbox) return _Kind.toggle;
    if (w is Text || w is RichText) return _Kind.text;
    if (w is Icon) return _Kind.icon;
    if (w is Image) return _Kind.image;
    if (w is Scrollable) return _Kind.scrollable;
    return _Kind.none;
  }

  String _tappableType(Widget w) {
    if (w is IconButton) return 'iconButton';
    if (w is InkWell || w is GestureDetector) return 'tappable';
    return 'button';
  }

  bool _isVisible(Element element) {
    final ro = element.renderObject;
    if (ro is! RenderBox || !ro.attached || !ro.hasSize || ro.size.isEmpty) {
      return false;
    }
    final rect =
        MatrixUtils.transformRect(ro.getTransformTo(null), Offset.zero & ro.size);
    final screen = Offset.zero &
        RendererBinding.instance.renderViews.first.size;
    return rect.overlaps(screen);
  }

  Map<String, Object?> _info(
    Element element,
    String type, {
    String? label,
    String? text,
    bool tappable = false,
    bool editable = false,
    bool scrollable = false,
  }) {
    final id = registry.register(element);
    final box = element.renderObject! as RenderBox;
    final rect =
        MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
    return {
      'id': id,
      'type': type,
      if (label != null && label.isNotEmpty) 'label': label,
      'text': ?text,
      if (tappable) 'tappable': true,
      if (editable) 'editable': true,
      if (scrollable) 'scrollable': true,
      'rect': {
        'x': rect.left.round(),
        'y': rect.top.round(),
        'w': rect.width.round(),
        'h': rect.height.round(),
      },
    };
  }

  String? _collectText(Element element) {
    final parts = <String>[];
    void walk(Element e) {
      final w = e.widget;
      if (w is Text && w.data != null) {
        parts.add(w.data!);
      } else if (w is Icon && w.semanticLabel != null) {
        parts.add(w.semanticLabel!);
      } else if (w is Tooltip) {
        parts.add(w.message ?? '');
      }
      e.visitChildren(walk);
    }

    element.visitChildren(walk);
    if (parts.isEmpty && element.widget is IconButton) {
      final tooltip = (element.widget as IconButton).tooltip;
      if (tooltip != null) parts.add(tooltip);
    }
    final joined = parts.where((p) => p.isNotEmpty).join(' ');
    return joined.isEmpty ? null : joined;
  }

  String? _fieldLabel(Widget w) {
    if (w is TextField) {
      return w.decoration?.labelText ?? w.decoration?.hintText;
    }
    if (w is CupertinoTextField) return w.placeholder;
    return null;
  }

  String? _fieldValue(Element element) {
    if (element.widget case final EditableText w) return w.controller.text;
    String? value;
    void walk(Element e) {
      if (value != null) return;
      final w = e.widget;
      if (w is EditableText) {
        value = w.controller.text;
      } else {
        e.visitChildren(walk);
      }
    }

    element.visitChildren(walk);
    return value;
  }
}
