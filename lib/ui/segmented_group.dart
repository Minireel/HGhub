import 'package:flutter/material.dart';

import 'tokens.dart';

/// Material 3 Expressive segmented card group: large outer corners, small inner
/// corners, and subtle breathing gaps between rows.
class HGSegmentedGroup extends StatelessWidget {
  const HGSegmentedGroup({
    super.key,
    required this.children,
    this.gap = 2,
    this.outerRadius = HGRadius.groupOuter,
    this.innerRadius = HGRadius.groupInner,
    this.color,
  });

  final List<Widget> children;
  final double gap;
  final double outerRadius;
  final double innerRadius;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = color ?? HGSurface.card(context);
    final side = dark
        ? BorderSide(color: HGSurface.outline(context), width: .5)
        : BorderSide.none;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, child) in children.indexed) ...[
          if (i > 0) SizedBox(height: gap),
          Material(
            color: fill,
            shape: hgGroupShape(
              i,
              children.length,
              outer: outerRadius,
              inner: innerRadius,
              side: side,
            ),
            clipBehavior: Clip.antiAlias,
            child: child,
          ),
        ],
      ],
    );
  }
}
