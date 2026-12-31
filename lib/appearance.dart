part of 'main.dart';

int? _systemSeed;
const _seeds = {
  0: '经典黑白',
  -1: '系统取色',
  0xff5267ce: '靛蓝',
  0xff088c9c: '湖蓝',
  0xff238568: '松绿',
  0xff859449: '青苔',
  0xffd68629: '琥珀',
  0xffcd5840: '朱红',
  0xffb54576: '玫瑰',
  0xff8651bc: '紫藤',
};
String _seedName(int seed) => _seeds[seed] ?? '自定义';
const _styles = {
  DynamicSchemeVariant.tonalSpot: '柔和',
  DynamicSchemeVariant.neutral: '淡雅',
  DynamicSchemeVariant.vibrant: '鲜明',
  DynamicSchemeVariant.fidelity: '原色',
  DynamicSchemeVariant.expressive: '多彩',
};

ColorScheme hubColors({
  required bool dark,
  required int seed,
  required int? systemSeed,
  required String style,
  required bool pureBlack,
}) {
  final value = seed == -1 ? systemSeed ?? 0 : seed;
  final brightness = dark ? Brightness.dark : Brightness.light;
  if (value == 0) {
    final fg = dark ? white : ink;
    final bg = dark ? const Color(0xff1c1c1e) : const Color(0xfff7f5f2);
    final base = dark && pureBlack ? Colors.black : bg;
    return ColorScheme.fromSeed(
      seedColor: ink,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
    ).copyWith(
      primary: fg,
      onPrimary: base,
      secondary: fg,
      onSecondary: base,
      primaryContainer: dark
          ? const Color(0xff333335)
          : const Color(0xffebe8e3),
      onPrimaryContainer: fg,
      surface: base,
      onSurface: fg,
      surfaceContainer: Color.alphaBlend(fg.withValues(alpha: .052), base),
      surfaceContainerHigh: dark ? const Color(0xff29292c) : white,
      onSurfaceVariant: dark ? Colors.white70 : Colors.black54,
      surfaceTint: Colors.transparent,
    );
  }
  return ColorScheme.fromSeed(
    seedColor: Color(value),
    brightness: brightness,
    dynamicSchemeVariant: _styles.keys.firstWhere(
      (v) => v.name == style,
      orElse: () => DynamicSchemeVariant.tonalSpot,
    ),
    surface: dark && pureBlack ? Colors.black : null,
  );
}

class _AppearanceSheet extends StatefulWidget {
  const _AppearanceSheet();
  @override
  State<_AppearanceSheet> createState() => _AppearanceSheetState();
}

class _AppearanceSheetState extends State<_AppearanceSheet> {
  late HSVColor custom = HSVColor.fromColor(
    Color(preferences.seed > 0 ? preferences.seed : 0xff5267ce),
  );
  bool editing = false;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final seed = preferences.seed;
    void choose(int value) {
      setState(() => editing = false);
      preferences.set('seed', value);
    }

    Widget option(
      String name,
      bool selected,
      VoidCallback onTap, {
      Widget? icon,
    }) {
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
          child: Semantics(
            selected: selected,
            button: true,
            child: Material(
              color: selected
                  ? colors.primaryContainer
                  : colors.surfaceContainerHigh,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: selected ? colors.primary : Colors.transparent,
                  width: 1.5,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 46),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (icon != null) ...[icon, const SizedBox(width: 6)],
                      Flexible(
                        child: Text(
                          name,
                          style: TextStyle(
                            color: selected
                                ? colors.onPrimaryContainer
                                : colors.onSurface,
                            fontSize: 14,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget swatch(int key) => option(
      _seedName(key),
      !editing && seed == key,
      () => choose(key),
      icon: CircleAvatar(
        radius: 9,
        backgroundColor: key == 0
            ? (colors.brightness == Brightness.dark ? white : ink)
            : Color(key == -1 ? _systemSeed! : key),
      ),
    );
    final presets = _seeds.keys.where((key) => key > 0).toList();
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: label('主题色', 21, bold: true)),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('完成'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(children: [swatch(0), if (_systemSeed != null) swatch(-1)]),
            for (var i = 0; i < presets.length; i += 3)
              Row(
                children: [
                  for (final key in presets.skip(i).take(3)) swatch(key),
                  if (i + 3 > presets.length)
                    option(
                      '自定义',
                      editing || !_seeds.containsKey(seed),
                      () => setState(() {
                        if (!editing && seed > 0) {
                          custom = HSVColor.fromColor(Color(seed));
                        }
                        editing = !editing;
                      }),
                      icon: const Icon(LucideIcons.pipette, size: 16),
                    ),
                ],
              ),
            if (editing) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  CircleAvatar(radius: 16, backgroundColor: custom.toColor()),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '#${custom.toColor().toARGB32().toRadixString(16).substring(2).toUpperCase()}',
                    ),
                  ),
                  FilledButton(
                    onPressed: () => choose(custom.toColor().toARGB32()),
                    child: const Text('使用此颜色'),
                  ),
                ],
              ),
              for (final (name, value, change)
                  in <(String, double, HSVColor Function(double))>[
                    ('色相', custom.hue / 360, (v) => custom.withHue(v * 360)),
                    ('饱和度', custom.saturation, custom.withSaturation),
                    ('明度', custom.value, custom.withValue),
                  ])
                Row(
                  children: [
                    SizedBox(width: 54, child: Text(name)),
                    Expanded(
                      child: Slider(
                        value: value,
                        activeColor: custom.toColor(),
                        onChanged: (v) => setState(() => custom = change(v)),
                      ),
                    ),
                  ],
                ),
            ],
            const SizedBox(height: 16),
            label('配色风格', 15, bold: true, color: colors.primary),
            const SizedBox(height: 6),
            IgnorePointer(
              ignoring: seed == 0,
              child: Opacity(
                opacity: seed == 0 ? .4 : 1,
                child: Row(
                  children: [
                    for (final entry in _styles.entries)
                      option(
                        entry.value,
                        seed != 0 && preferences.colorStyle == entry.key.name,
                        () => setState(
                          () => preferences.set('colorStyle', entry.key.name),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('深色模式使用纯黑背景', style: TextStyle(fontSize: 15)),
              value: preferences.pureBlack,
              onChanged: (v) => setState(() => preferences.set('pureBlack', v)),
            ),
          ],
        ),
      ),
    );
  }
}
