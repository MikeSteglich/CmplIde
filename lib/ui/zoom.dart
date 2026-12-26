import 'dart:math';

import 'package:flutter/widgets.dart';

/// Shows [child] enlarged by [zoom] - text, tables, menus and dialogs alike.
class Zoom extends StatelessWidget {
  final double zoom;
  final Widget child;
  const Zoom({super.key, required this.zoom, required this.child});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final media = MediaQuery.of(context);
      // in a small window not so large that the bars no longer fit
      final z = max(
        0.5,
        min(zoom, min(box.maxWidth / 640, box.maxHeight / 430)),
      );
      final size = Size(box.maxWidth / z, box.maxHeight / z);
      return FittedBox(
        fit: BoxFit.fill,
        child: SizedBox.fromSize(
          size: size,
          child: MediaQuery(
            data: media.copyWith(
              size: size,
              devicePixelRatio: media.devicePixelRatio * z,
            ),
            child: child,
          ),
        ),
      );
    },
  );
}
