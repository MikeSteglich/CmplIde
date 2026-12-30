/// Lines between areas of the window.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'theme.dart';

/// Line between two areas that can be moved, with a grip; a double click restores the standard size.
class Splitter extends StatefulWidget {
  final Axis axis;

  /// size of the area whose size is changed, [after]: it follows the line
  final double size;
  final bool after;
  final ValueChanged<double> onMove;
  final VoidCallback onReset;
  const Splitter(
    this.axis, {
    super.key,
    required this.size,
    this.after = false,
    required this.onMove,
    required this.onReset,
  });

  static const width = 12.0;

  @override
  State<Splitter> createState() => _SplitterState();
}

class _SplitterState extends State<Splitter> {
  bool _hover = false, _drag = false;
  double _size = 0;
  Offset _from = Offset.zero;

  @override
  Widget build(BuildContext context) {
    final v = widget.axis == Axis.vertical;
    return MouseRegion(
      cursor: v
          ? SystemMouseCursors.resizeColumn
          : SystemMouseCursors.resizeRow,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onDoubleTap: widget.onReset,
        onPanStart: (d) => setState(() {
          _drag = true;
          _size = widget.size;
          _from = d.globalPosition;
        }),
        // from the start: beyond the limits the line waits for the pointer
        onPanUpdate: (d) {
          final by = d.globalPosition - _from;
          final move = v ? by.dx : by.dy;
          widget.onMove(_size + (widget.after ? -move : move));
        },
        onPanEnd: (_) => setState(() => _drag = false),
        onPanCancel: () => setState(() => _drag = false),
        child: SizedBox(
          width: v ? Splitter.width : null,
          height: v ? null : Splitter.width,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (v) const VerticalDivider(width: 1) else const Divider(),
              Container(
                width: v ? 6 : 36,
                height: v ? 36 : 6,
                decoration: BoxDecoration(
                  color: _hover || _drag ? Ui.accent : Ui.inputBorder,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
