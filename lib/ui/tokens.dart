import 'package:flutter/material.dart';

abstract final class HGRadius {
  static const double poster = 12;
  static const double control = 12;
  static const double card = 16;
  static const double groupOuter = 18;
  static const double groupInner = 5;
  static const double dialog = 28;
  static const double sheet = 30;
}

abstract final class HGSpring {
  static const SpringDescription snappy = SpringDescription(
    mass: 1,
    stiffness: 420,
    damping: 32,
  );
  static const SpringDescription gentle = SpringDescription(
    mass: 1,
    stiffness: 320,
    damping: 30,
  );
}

RoundedSuperellipseBorder hgShape(
  double radius, {
  BorderSide side = BorderSide.none,
}) => RoundedSuperellipseBorder(
  borderRadius: BorderRadius.circular(radius),
  side: side,
);

RoundedSuperellipseBorder hgGroupShape(
  int index,
  int length, {
  double outer = HGRadius.groupOuter,
  double inner = HGRadius.groupInner,
  BorderSide side = BorderSide.none,
}) {
  final first = index == 0;
  final last = index == length - 1;
  final top = Radius.circular(first ? outer : inner);
  final bottom = Radius.circular(last ? outer : inner);
  return RoundedSuperellipseBorder(
    borderRadius: BorderRadius.vertical(top: top, bottom: bottom),
    side: side,
  );
}

abstract final class HGSurface {
  static bool _dark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  /// Page canvas: soft tinted gray in light mode so white cards lift cleanly.
  static Color page(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _dark(context) ? scheme.surface : scheme.surfaceContainerLow;
  }

  /// Primary elevated card / segmented list item surface.
  static Color card(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _dark(context)
        ? scheme.surfaceContainer
        : scheme.surfaceContainerLowest;
  }

  /// Secondary nested control / input surface inside cards or pages.
  static Color subtle(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _dark(context)
        ? scheme.surfaceContainerHigh
        : scheme.surfaceContainer;
  }

  /// Hairline outline for desktop panels and cards.
  static Color outline(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return scheme.outlineVariant.withValues(alpha: _dark(context) ? .28 : .45);
  }
}
