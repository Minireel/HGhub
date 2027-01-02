import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'ui/tokens.dart';

Duration hgMotion(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: ms);

Color hgSurface(BuildContext context) =>
    Theme.of(context).colorScheme.surfaceContainerHigh;

class _HGRoute<T> extends RawDialogRoute<T> {
  _HGRoute(BuildContext context, WidgetBuilder builder, bool side)
    : exit = hgMotion(context, 180),
      super(
        barrierLabel: MaterialLocalizations.of(context)
            .modalBarrierDismissLabel,
        barrierColor: Colors.black38,
        traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
        transitionDuration: hgMotion(context, 280),
        pageBuilder: (c, _, _) => SafeArea(child: Builder(builder: builder)),
        transitionBuilder: (_, a, _, child) {
          final t = a.value;
          final p = const Cubic(.2, .85, .28, 1.08).transform(t);
          return Opacity(
            opacity: Curves.easeOut.transform(t),
            child: side
                ? FractionalTranslation(
                    translation: Offset(.18 * (1 - p), 0),
                    child: child,
                  )
                : Transform.scale(scale: .94 + .06 * p, child: child),
          );
        },
      );
  final Duration exit;
  @override
  Duration get reverseTransitionDuration => exit;
}

Future<T?> showHGDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool side = false,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  return navigator.push(
    _HGRoute<T>(context, (c) => themes.wrap(Builder(builder: builder)), side),
  );
}

class HGDialog extends StatelessWidget {
  const HGDialog({
    super.key,
    this.title,
    required this.content,
    required this.actions,
    this.danger = false,
    this.width = 468,
  });
  final Widget? title;
  final Widget content;
  final List<Widget> actions;
  final bool danger;
  final double width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = theme.colorScheme.onSurface;
    final bg = hgSurface(context);
    final accent = theme.colorScheme.primary;
    final contrast = theme.colorScheme.onPrimary;
    final soft = fg.withValues(alpha: .065);
    final compact = content is Text;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide.none,
    );
    final narrow = MediaQuery.sizeOf(context).width < 440 && actions.length > 2;
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          primary: accent,
          onPrimary: contrast,
          surface: bg,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: soft,
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: BorderSide(color: fg.withValues(alpha: .32)),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 13,
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: accent,
            minimumSize: const Size(0, 44),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            backgroundColor: danger ? const Color(0xffbc3945) : accent,
            foregroundColor: danger ? Colors.white : contrast,
          ),
        ),
      ),
      child: Dialog(
        backgroundColor: bg,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(28),
        ),
        insetPadding: const EdgeInsets.all(16),
        child: SizedBox(
          width: compact ? 348 : width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (title != null) ...[
                        Semantics(
                          namesRoute: true,
                          header: true,
                          child: DefaultTextStyle(
                            textAlign: compact
                                ? TextAlign.center
                                : TextAlign.start,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                              color: fg,
                            ),
                            child: title!,
                          ),
                        ),
                        SizedBox(height: compact ? 10 : 18),
                      ],
                      Flexible(
                        child: compact
                            ? SingleChildScrollView(
                                child: DefaultTextStyle(
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 14,
                                    height: 1.55,
                                    color: fg.withValues(alpha: .7),
                                  ),
                                  child: content,
                                ),
                              )
                            : content,
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (narrow) actions.first,
                    Row(
                      spacing: 8,
                      children: [
                        for (final action in actions.skip(narrow ? 1 : 0))
                          Expanded(
                            child: TextButtonTheme(
                              data: TextButtonThemeData(
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  minimumSize: const Size(0, 44),
                                  backgroundColor: soft,
                                  foregroundColor: fg,
                                ),
                              ),
                              child: action,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<T?> showHGSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool snap = false,
}) => showModalBottomSheet<T>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  backgroundColor: hgSurface(context),
  elevation: 0,
  showDragHandle: true,
  barrierColor: Colors.black38,
  clipBehavior: Clip.antiAlias,
  shape: const RoundedSuperellipseBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
  ),
  sheetAnimationStyle: AnimationStyle(
    duration: hgMotion(context, 280),
    reverseDuration: hgMotion(context, 180),
  ),
  builder: (c) => Padding(
    padding: MediaQuery.viewInsetsOf(c),
    child: snap
        ? DraggableScrollableSheet(
            expand: false,
            snap: true,
            minChildSize: .25,
            initialChildSize: .62,
            maxChildSize: .94,
            snapSizes: const [.62],
            builder: (c, controller) => PrimaryScrollController(
              controller: controller,
              child: Builder(builder: builder),
            ),
          )
        : Builder(builder: builder),
  ),
);

class HGSegments extends StatelessWidget {
  const HGSegments(
    this.labels,
    this.selected,
    this.onChanged, {
    super.key,
    this.height = 36,
  });
  final List<String> labels;
  final String selected;
  final ValueChanged<String>? onChanged;
  final double height;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = scheme.onSurface;
    final dark = scheme.brightness == Brightness.dark;
    final index = labels.indexOf(selected).clamp(0, labels.length - 1);
    final denominator = labels.length > 1 ? labels.length - 1 : 1;
    return Material(
      color: HGSurface.subtle(context),
      shape: hgShape(15),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Stack(
          children: [
            Positioned.fill(
              child: TweenAnimationBuilder<double>(
                duration: hgMotion(context, 220),
                curve: Curves.easeOutBack,
                tween: Tween(end: index.toDouble()),
                builder: (_, position, child) => Align(
                  alignment: Alignment(
                    labels.length > 1 ? -1 + 2 * position / denominator : 0,
                    0,
                  ),
                  child: FractionallySizedBox(
                    widthFactor: 1 / labels.length,
                    heightFactor: 1,
                    child: Transform.scale(
                      scaleX: 1 + .16 * (position - position.round()).abs(),
                      child: child,
                    ),
                  ),
                ),
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: dark ? const Color(0xff47484f) : Colors.white,
                    shape: hgShape(
                      11,
                      side: BorderSide(
                        color: dark
                            ? Colors.white.withValues(alpha: .08)
                            : Colors.black.withValues(alpha: .05),
                        width: .5,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                for (final label in labels)
                  Expanded(
                    child: Semantics(
                      selected: label == selected,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: Size(0, height),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 8,
                          ),
                          foregroundColor: label == selected
                              ? fg
                              : fg.withValues(alpha: .65),
                        ),
                        onPressed: onChanged == null
                            ? null
                            : () => onChanged!(label),
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: label == selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

PopupMenuThemeData hgMenuTheme(bool dark) => PopupMenuThemeData(
  color: dark ? const Color(0xff202126) : const Color(0xfffaf9fd),
  surfaceTintColor: Colors.transparent,
  elevation: 3,
  shadowColor: Colors.black26,
  menuPadding: const EdgeInsets.all(5),
  shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(18)),
);

class _MenuItem<T> extends PopupMenuItem<T> {
  const _MenuItem({required super.value, required super.child})
    : super(height: 44, padding: EdgeInsets.zero);
  @override
  PopupMenuItemState<T, _MenuItem<T>> createState() => _MenuItemState<T>();
}

class _MenuItemState<T> extends PopupMenuItemState<T, _MenuItem<T>> {
  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    clipBehavior: Clip.antiAlias,
    borderRadius: BorderRadius.circular(12),
    child: super.build(context),
  );
}

AnimationStyle hgMenuMotion(BuildContext context) => AnimationStyle(
  duration: hgMotion(context, 250),
  reverseDuration: hgMotion(context, 160),
  curve: Curves.easeOutCubic,
);

PopupMenuItem<T> hgMenuItem<T>(
  T value,
  String label, {
  bool selected = false,
  IconData? icon,
}) => _MenuItem<T>(
  value: value,
  child: Builder(
    builder: (context) {
      final fg = Theme.of(context).colorScheme.onSurface;
      return Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: selected ? fg.withValues(alpha: .08) : null,
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18),
              const SizedBox(width: 10),
            ],
            Expanded(child: Text(label)),
            if (selected) const Icon(LucideIcons.check, size: 17),
          ],
        ),
      );
    },
  ),
);
