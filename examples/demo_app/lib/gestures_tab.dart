import 'package:flutter/material.dart';

/// A single screen exercising every millipede gesture for manual e2e on the
/// iOS Simulator: long-press, double-tap, swipe-to-dismiss, reorder, pinch.
class GesturesTab extends StatefulWidget {
  const GesturesTab({super.key});

  @override
  State<GesturesTab> createState() => _GesturesTabState();
}

class _GesturesTabState extends State<GesturesTab> {
  int _taps = 0;
  String _lastGesture = 'none';
  final _rows = ['Alpha', 'Beta', 'Gamma'];
  final _reorderable = ['One', 'Two', 'Three'];

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        ListTile(title: Text('Last gesture: $_lastGesture')),
        GestureDetector(
          onTap: () {},
          onDoubleTap: () =>
              setState(() => _lastGesture = 'double-tap #${++_taps}'),
          child: Container(
            height: 80,
            color: const Color(0xFFBBDEFB),
            alignment: Alignment.center,
            child: const Text('Double-tap me'),
          ),
        ),
        ElevatedButton(
          onPressed: () {},
          onLongPress: () => setState(() => _lastGesture = 'long-press'),
          child: const Text('Long-press me'),
        ),
        for (final row in List<String>.from(_rows))
          Dismissible(
            key: ValueKey(row),
            onDismissed: (_) => setState(() {
              _rows.remove(row);
              _lastGesture = 'dismissed $row';
            }),
            child: SizedBox(height: 56, child: Text('Swipe away: $row')),
          ),
        SizedBox(
          height: 220,
          child: ReorderableListView(
            onReorder: (oldIndex, newIndex) => setState(() {
              if (newIndex > oldIndex) newIndex -= 1;
              _reorderable.insert(newIndex, _reorderable.removeAt(oldIndex));
              _lastGesture = 'reordered';
            }),
            children: [
              for (final label in _reorderable)
                SizedBox(
                    key: ValueKey(label), height: 64, child: Text(label)),
            ],
          ),
        ),
        GestureDetector(
          onTap: () {},
          onScaleUpdate: (d) =>
              setState(() => _lastGesture = 'pinch ${d.scale.toStringAsFixed(2)}'),
          child: Container(
            height: 160,
            color: const Color(0xFFC8E6C9),
            alignment: Alignment.center,
            child: const Text('Pinch me'),
          ),
        ),
      ],
    );
  }
}
