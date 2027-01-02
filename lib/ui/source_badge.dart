import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../overlays.dart';
import 'press.dart';
import 'tokens.dart';

class HGSourceMark extends StatelessWidget {
  const HGSourceMark(
    this.name, {
    super.key,
    this.size = 34,
    this.rss = false,
    this.tonal = true,
  });

  final String name;
  final double size;
  final bool rss;
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = tonal
        ? scheme.primaryContainer
        : scheme.primary.withValues(alpha: .08);
    final fg = tonal ? scheme.onPrimaryContainer : scheme.primary;
    final radius = (size * .28).clamp(6.0, 12.0);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(color: bg, shape: hgShape(radius)),
      child: rss
          ? Icon(LucideIcons.rss, size: size * .48, color: fg)
          : Text(
              name.characters.take(1).toString().toUpperCase(),
              style: TextStyle(
                color: fg,
                fontWeight: FontWeight.w700,
                fontSize: size * .45,
                height: 1,
              ),
            ),
    );
  }
}

/// Unified bottom sheet for choosing a single source (e.g. mobile catalog).
Future<int?> showSourcePickerSheet({
  required BuildContext context,
  required String title,
  required List<String> names,
  required int current,
}) {
  var query = '';
  return showHGSheet<int>(
    context: context,
    snap: names.length > 8,
    builder: (sheet) => StatefulBuilder(
      builder: (context, update) {
        final scheme = Theme.of(context).colorScheme;
        final needle = query.trim().toLowerCase();
        final indices = [
          for (var i = 0; i < names.length; i++)
            if (needle.isEmpty || names[i].toLowerCase().contains(needle)) i,
        ];
        final wide = MediaQuery.sizeOf(context).width >= 520;
        final columns = wide ? 3 : 2;
        return SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(18, 0, 18, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: ShapeDecoration(
                            color: HGSurface.subtle(context),
                            shape: hgShape(10),
                          ),
                          child: Text(
                            '${names.length}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton.filledTonal(
                    style: IconButton.styleFrom(
                      backgroundColor: HGSurface.subtle(context),
                      foregroundColor: scheme.onSurface,
                    ),
                    tooltip: '关闭',
                    onPressed: () => Navigator.pop(sheet),
                    icon: const Icon(LucideIcons.x, size: 18),
                  ),
                ],
              ),
              if (names.length > 6) ...[
                const SizedBox(height: 12),
                TextField(
                  onChanged: (v) => update(() => query = v),
                  decoration: InputDecoration(
                    hintText: '筛选片源',
                    isDense: true,
                    filled: true,
                    fillColor: HGSurface.subtle(context),
                    prefixIcon: const Icon(LucideIcons.search, size: 16),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(HGRadius.control),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Flexible(
                child: indices.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: Text(
                            '没有匹配的片源',
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      )
                    : GridView.builder(
                        shrinkWrap: true,
                        primary: names.length > 8,
                        padding: const EdgeInsets.only(bottom: 4),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          mainAxisExtent: 54,
                        ),
                        itemCount: indices.length,
                        itemBuilder: (_, i) {
                          final index = indices[i];
                          final name = names[index];
                          final selected = index == current;
                          return HGPress(
                            radius: 14,
                            haptic: true,
                            fill: selected
                                ? scheme.primaryContainer
                                : HGSurface.card(context),
                            border: BorderSide(
                              color: selected
                                  ? scheme.primary
                                  : HGSurface.outline(context),
                              width: selected ? 1.4 : .6,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            onTap: () => Navigator.pop(sheet, index),
                            child: Row(
                              children: [
                                HGSourceMark(
                                  name,
                                  size: 32,
                                  tonal: !selected,
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Text(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: selected
                                          ? scheme.onPrimaryContainer
                                          : scheme.onSurface,
                                    ),
                                  ),
                                ),
                                if (selected)
                                  Icon(
                                    LucideIcons.check,
                                    size: 16,
                                    color: scheme.primary,
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    ),
  );
}
