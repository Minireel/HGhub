import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' show lerpDouble, PathMetric;

import 'package:flutter/material.dart';
import 'package:path_drawing/path_drawing.dart';
import 'package:xml/xml.dart';

import 'package:flutter_svg/flutter_svg.dart';
import 'package:prism_ui/liquid_glass.dart' as prism;
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
part 'startup.dart';
part 'browse.dart';
part 'player.dart';
part 'mobile.dart';
part 'mobile_player.dart';

const window = MethodChannel('hghub/window');
const ink = Color(0xff101010), paper = Color(0xfff1eeeb), white = Colors.white;
const nav = [
  LucideIcons.house,
  LucideIcons.layoutGrid,
  LucideIcons.search,
  LucideIcons.puzzle,
  LucideIcons.user,
];
const titles = ['海岸慢车', '海岸灯塔', '海风列车', '雨中的车站', '深海归航', '落日海岸'];
const sources = ['云帆', '月光', '森林放映室', '星河', '山海', '海盐剧场', '青空', '日落', '浮光'];
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final theme = window.invokeMethod<bool>('readDark');
  final signature = await Signature.load();
  runApp(HubApp(dark: (await theme)!, signature: signature));
}

class HubApp extends StatefulWidget {
  const HubApp({super.key, required this.dark, required this.signature});
  final bool dark;
  final Signature signature;
  @override
  State<HubApp> createState() => _HubAppState();
}

class _HubAppState extends State<HubApp> {
  late bool dark = widget.dark;
  void toggle() {
    setState(() => dark = !dark);
    window.invokeMethod<bool>('dark', dark);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: dark ? Brightness.dark : Brightness.light,
      fontFamily: Platform.isWindows ? 'Microsoft YaHei UI' : null,
      scaffoldBackgroundColor: Colors.transparent,
      splashFactory: NoSplash.splashFactory,
    ),
    home: Startup(
      signature: widget.signature,
      child: Platform.isAndroid
          ? MobilePreview(toggle: toggle)
          : Preview(toggle: toggle),
    ),
  );
}

Widget label(String s, double size, {bool bold = false, Color? color}) => Text(
  s,
  maxLines: 1,
  overflow: TextOverflow.ellipsis,
  style: TextStyle(
    fontSize: size,
    height: 1.3,
    fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
    color: color,
  ),
);
Widget button(
  Widget child,
  VoidCallback tap, {
  String? hint,
  double pad = 0,
  double radius = 10,
  Color? fill,
}) {
  final b = Material(
    color: fill ?? Colors.transparent,
    borderRadius: BorderRadius.circular(radius),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: tap,
      hoverColor: const Color(0x22888888),
      child: Padding(padding: EdgeInsets.all(pad), child: child),
    ),
  );
  return hint == null ? b : Tooltip(message: hint, child: b);
}

Widget icon(
  IconData data,
  VoidCallback tap,
  String hint, {
  Color? color,
  double size = 23,
}) => button(
  Icon(data, color: color, size: size),
  tap,
  hint: hint,
  pad: 8,
);

class Preview extends StatefulWidget {
  const Preview({super.key, required this.toggle});
  final VoidCallback toggle;
  @override
  State<Preview> createState() => _PreviewState();
}

class _PreviewState extends State<Preview> with SingleTickerProviderStateMixin {
  late final expand = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  int page = 0, last = 2;
  int? movie;
  bool full = false;
  @override
  void dispose() {
    expand.dispose();
    super.dispose();
  }

  void go(int i) {
    setState(() {
      movie = null;
      page = i;
      if (i != 0) last = i;
    });
    if (i == 0) {
      expand.reverse();
    } else {
      expand.forward();
    }
  }

  void play(int i) => setState(() => movie = i);
  void fullscreen() {
    window.invokeMethod('fullscreen');
    setState(() => full = !full);
  }

  void back() {
    if (full) {
      fullscreen();
    } else if (movie != null) {
      setState(() => movie = null);
    } else {
      go(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final size = MediaQuery.sizeOf(context);
    final scale = (size.width / 1260).clamp(
      .74,
      math.max(.74, size.height / 650),
    );
    final w = size.width / scale, h = size.height / scale;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): back,
        const SingleActivator(LogicalKeyboardKey.f11): () {
          if (page == 0 || movie != null) fullscreen();
        },
      },
      child: Focus(
        autofocus: true,
        child: Material(
          type: MaterialType.transparency,
          child: Stack(
            children: [
              Positioned.fill(
                child: FittedBox(
                  child: SizedBox(
                    width: w,
                    height: h,
                    child: AnimatedBuilder(
                      animation: expand,
                      builder: (context, _) {
                        final t = Curves.easeInOutCubicEmphasized.transform(
                          expand.value,
                        );
                        final rail = (w * .213).clamp(238.0, 303.0);
                        final player = movie != null;
                        final fg = player
                            ? white
                            : Color.lerp(white, dark ? white : ink, t)!;
                        return prism.LiquidGlassHost(
                          enabled: t < 1 && !player && !full,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ColoredBox(
                                color: dark
                                    ? const Color(0x9c151516)
                                    : const Color(0x99f7f2ed),
                              ),
                              if (t > 0) ...[
                                Browse(
                                  key: ValueKey(last),
                                  page: last,
                                  toggle: widget.toggle,
                                  onPlay: play,
                                  rail: rail,
                                ),
                              ],
                              if (t < 1 && !player)
                                IgnorePointer(
                                  ignoring: page != 0,
                                  child: Opacity(
                                    opacity: 1 - t,
                                    child: Player(
                                      index: 0,
                                      full: full,
                                      onFull: fullscreen,
                                      more: () => play(0),
                                    ),
                                  ),
                                ),
                              if (player)
                                Player(
                                  key: ValueKey(movie),
                                  index: movie!,
                                  full: full,
                                  onFull: fullscreen,
                                ),
                              if (!full) ...[
                                Positioned(
                                  top: 0,
                                  left: 0,
                                  right: 135,
                                  height: 50,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onPanStart: (_) =>
                                        window.invokeMethod('drag'),
                                    onDoubleTap: player
                                        ? null
                                        : () => window.invokeMethod('maximize'),
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Padding(
                                        padding: const EdgeInsets.only(
                                          left: 20,
                                        ),
                                        child: player
                                            ? icon(
                                                LucideIcons.arrowLeft,
                                                back,
                                                '返回',
                                                color: white,
                                              )
                                            : SvgPicture.asset(
                                                'assets/hghub.svg',
                                                key: Startup.target(context),
                                                width: 108 + 10 * t,
                                                semanticsLabel: 'HGhub',
                                                colorFilter: ColorFilter.mode(
                                                  fg,
                                                  BlendMode.srcIn,
                                                ),
                                              ),
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  top: 0,
                                  right: 0,
                                  child: Row(
                                    children: [
                                      for (final (i, ic) in [
                                        LucideIcons.minus,
                                        LucideIcons.square,
                                        LucideIcons.x,
                                      ].indexed)
                                        button(
                                          SizedBox(
                                            width: 45,
                                            height: 35,
                                            child: Icon(
                                              ic,
                                              color: fg,
                                              size: i == 1 ? 16 : 20,
                                            ),
                                          ),
                                          () => window.invokeMethod(
                                            [
                                              'minimize',
                                              'maximize',
                                              'close',
                                            ][i],
                                          ),
                                          radius: 0,
                                        ),
                                    ],
                                  ),
                                ),
                                if (!player) ...navigation(t, rail, h),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
              if (!full) ...resizeEdges(),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> navigation(double t, double rail, double h) {
    double mix(double a, double b) => lerpDouble(a, b, t)!;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final mid = h * .445;
    return [
      if (t < 1)
        Positioned.fromRect(
          rect: Rect.lerp(
            Rect.fromLTWH(10, mid - 152, 60, 304),
            Rect.fromLTWH(0, 0, rail, h),
            t,
          )!,
          child: IgnorePointer(
            child: prism.LiquidGlassFade(
              opacity: AlwaysStoppedAnimation(1 - t),
              child: prism.LiquidGlass(
                style: prism.LiquidGlassStyle(
                  tint: dark
                      ? const Color(0x8015151a)
                      : const Color(0x96fff9ef),
                  blur: 9,
                  saturation: 1.35,
                  rim: .8,
                  rimWidth: 1.4,
                  hairline: .35,
                ),
                borderRadius: BorderRadius.circular(31 * (1 - t)),
                shadows: const [
                  BoxShadow(
                    color: Color(0x22000000),
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ],
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      for (final (i, ic) in nav.indexed)
        Positioned(
          left:
              mix(18, rail / 2 - 22) +
              (i - 2) * rail / 5 * math.sin(t * math.pi / 2),
          top: mix(mid - 22, 73) + (i - 2) * 55 * math.cos(t * math.pi / 2),
          child: button(
            AnimatedContainer(
              duration: const Duration(milliseconds: 210),
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: page == i ? (dark ? white : ink) : Colors.transparent,
              ),
              child: Icon(
                ic,
                color: (page == i) != dark ? white : ink,
                size: 25,
              ),
            ),
            () => go(i),
            hint: ['首页', '分类', '搜索', '插件', '我的'][i],
            radius: 25,
          ),
        ),
    ];
  }

  Iterable<Widget> resizeEdges() sync* {
    const cursors = [
      SystemMouseCursors.resizeLeftRight,
      SystemMouseCursors.resizeLeftRight,
      SystemMouseCursors.resizeUpDown,
      SystemMouseCursors.resizeUpLeftDownRight,
      SystemMouseCursors.resizeUpRightDownLeft,
      SystemMouseCursors.resizeUpDown,
      SystemMouseCursors.resizeUpRightDownLeft,
      SystemMouseCursors.resizeUpLeftDownRight,
    ];
    for (int i = 10; i < 18; i++) {
      final left = [10, 13, 16].contains(i),
          right = [11, 14, 17].contains(i),
          top = i >= 12 && i <= 14,
          bottom = i >= 15;
      yield Positioned(
        left: right ? null : 0,
        right: left ? null : 0,
        top: bottom ? null : 0,
        bottom: top ? null : 0,
        width: left || right ? 5 : null,
        height: top || bottom ? 5 : null,
        child: MouseRegion(
          cursor: cursors[i - 10],
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) => window.invokeMethod('resize', i),
          ),
        ),
      );
    }
  }
}
