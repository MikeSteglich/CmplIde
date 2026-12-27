/// Border lines of a cell as in the Excel file.
library;

import 'package:flutter/material.dart';

import '../xls/layout.dart';
import 'theme.dart';

class CellLines extends CustomPainter {
  /// left and top only in the first column and row, else they belong to the neighbour
  final CellLine? left, top, right, bottom;
  final Color? grid; // thin line to the right and below without a border there
  final bool gridRight, gridBottom;

  /// line below to the left, whose corner with [bottom] is still open
  final CellLine? corner;
  const CellLines({
    this.left,
    this.top,
    this.right,
    this.bottom,
    this.grid,
    this.gridRight = true,
    this.gridBottom = true,
    this.corner,
  });

  static const _strength = [
    ...['hair', 'dotted', 'dashDotDot', 'dashDot', 'dashed', 'thin'],
    ...['mediumDashDotDot', 'slantDashDot', 'mediumDashDot', 'mediumDashed'],
    ...['medium', 'double', 'thick'],
  ];

  /// Two cells share an edge: the stronger line is visible.
  static CellLine? stronger(CellLine? a, CellLine? b) =>
      a == null ||
          b != null && _strength.indexOf(b.style) > _strength.indexOf(a.style)
      ? b
      : a;

  static double _width(String style) => switch (style) {
    'thick' => 3,
    'medium' || 'double' || 'slantDashDot' => 2,
    _ when style.startsWith('medium') => 2,
    _ => 1,
  };

  static List<double> _dashes(String style) => switch (style) {
    'hair' => const [1, 1],
    'dotted' => const [2, 2],
    'dashed' || 'mediumDashed' => const [5, 3],
    'dashDot' || 'mediumDashDot' || 'slantDashDot' => const [7, 3, 2, 3],
    'dashDotDot' || 'mediumDashDotDot' => const [7, 3, 2, 3, 2, 3],
    _ => const [],
  };

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final paint = Paint()..isAntiAlias = false;
    if (grid != null) {
      paint.color = grid!;
      if (gridRight) canvas.drawRect(Rect.fromLTWH(w - 1, 0, 1, h), paint);
      if (gridBottom) canvas.drawRect(Rect.fromLTWH(0, h - 1, w, 1), paint);
    }
    void line(CellLine? l, bool vertical, bool end) {
      if (l == null) return;
      paint.color = Ui.cellText(l.color == null ? null : Color(l.color!), null);
      final length = vertical ? h : w, across = vertical ? w : h;
      void bar(double at, double width, double from, double to) =>
          canvas.drawRect(
            vertical
                ? Rect.fromLTRB(at, from, at + width, to)
                : Rect.fromLTRB(from, at, to, at + width),
            paint,
          );
      if (l.style == 'double') {
        final at = end ? across - 3 : 0.0;
        final from = !vertical && end && corner?.style == 'double' ? -3.0 : 0.0;
        bar(at, 1, from, length);
        bar(at + 2, 1, from == 0 ? 0 : -1, length);
        return;
      }
      final width = _width(l.style), dashes = _dashes(l.style);
      final at = end ? across - width : 0.0;
      if (dashes.isEmpty) {
        final open = !vertical && end && corner != null;
        return bar(at, width, open ? -_width(corner!.style) : 0, length);
      }
      var x = 0.0;
      for (var i = 0; x < length; i++) {
        final d = dashes[i % dashes.length];
        if (i.isEven) bar(at, width, x, (x + d).clamp(0, length));
        x += d;
      }
    }

    line(left, true, false);
    line(top, false, false);
    line(right, true, true);
    line(bottom, false, true);
  }

  @override
  bool shouldRepaint(CellLines old) =>
      left != old.left ||
      top != old.top ||
      right != old.right ||
      bottom != old.bottom ||
      grid != old.grid ||
      gridRight != old.gridRight ||
      gridBottom != old.gridBottom ||
      corner != old.corner;
}
