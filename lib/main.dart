import 'dart:async';

import 'package:flutter/gestures.dart'
    show GestureBinding, PointerScrollEvent, PointerDeviceKind;

import 'dart:convert';
import 'dart:io' show File, Platform, HttpClient;
import 'dart:math' as math;
import 'dart:ui' show ImageFilter, lerpDouble, PathMetric;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:path_drawing/path_drawing.dart';
import 'package:xml/xml.dart';

import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/services.dart';
import 'package:file_selector/file_selector.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:hpp_flutter/hpp_flutter.dart';

import 'package:path_provider/path_provider.dart';
import 'package:prism_ui/liquid_glass.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_updates.dart';
import 'preferences.dart';
import 'backup.dart';
import 'skeleton.dart';
import 'browse_scroll.dart';
import 'ui/ui.dart';
import 'features/hpp/catalog_showcase.dart';
import 'overlays.dart';
import 'features/hpp/search.dart';
import 'features/hpp/catalog.dart';
import 'features/hpp/cloud_library.dart';
import 'features/hpp/live.dart';
import 'features/hpp/plugin_center.dart';
import 'features/hpp/workspace.dart';
import 'playback/session.dart';
import 'playback/local_playback.dart';
import 'playback/orientation.dart';
part 'appearance.dart';
part 'profile.dart';
part 'settings.dart';
part 'startup.dart';
part 'browse.dart';
part 'player.dart';
part 'home.dart';
part 'mobile.dart';
part 'mobile_dock.dart';
part 'mobile_player.dart';
part 'episode_slide.dart';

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
bool get mobilePlatform => Platform.isAndroid || Platform.isIOS;
bool get nativeTheme => Platform.isWindows || Platform.isAndroid;

Future<String> dataDirectory() async {
  if (Platform.isWindows) {
    return '${Platform.environment['LOCALAPPDATA']!}/HGhubFlutter';
  }
  if (Platform.isAndroid) {
    return (await window.invokeMethod<String>('dataDirectory'))!;
  }
  return (await getApplicationSupportDirectory()).path;
}

Future<Hpp> openAppHost(String directory) async {
  if (Platform.isAndroid) {
    return openPlaybackHost(
      (await window.invokeMethod<String>('openHpp'))!,
      'libhpp_flutter.so',
    );
  }
  final bin = File(Platform.resolvedExecutable).parent.path;
  final library = switch (Platform.operatingSystem) {
    'windows' => '$bin/hpp_flutter.dll',
    'linux' => '$bin/lib/libhpp_flutter.so',
    'macos' => '$bin/../Frameworks/hpp_flutter.framework/hpp_flutter',
    'ios' => '$bin/Frameworks/hpp_flutter.framework/hpp_flutter',
    _ => throw UnsupportedError(Platform.operatingSystem),
  };
  return openPlaybackHost('$directory/hpp', library);
}

Future<void> main(List<String> arguments) async {
  File? sample;
  if (!mobilePlatform &&
      arguments.length == 2 &&
      arguments.first == '--sample') {
    sample = File(arguments.last).absolute;
  }
  WidgetsFlutterBinding.ensureInitialized();
  final (directory, dark, accent, signature) = await (
    dataDirectory(),
    nativeTheme
        ? window.invokeMethod<bool>('readDark')
        : Future.value(
            WidgetsBinding.instance.platformDispatcher.platformBrightness ==
                Brightness.dark,
          ),
    nativeTheme ? window.invokeMethod<int>('accent') : Future<int?>.value(),
    Signature.load(),
  ).wait;
  preferences.open(directory);
  _systemSeed = accent;
  runApp(
    HubApp(
      dark: dark!,
      signature: signature,
      sample: sample,
      openHost: () => openAppHost(directory),
    ),
  );
}

class HubApp extends StatefulWidget {
  const HubApp({
    super.key,
    required this.dark,
    required this.signature,
    this.sample,
    this.openHost,
  });
  final File? sample;
  final Future<Hpp> Function()? openHost;
  final bool dark;
  final Signature signature;
  @override
  State<HubApp> createState() => _HubAppState();
}

class _HubAppState extends State<HubApp> with WidgetsBindingObserver {
  bool get dark => switch (preferences.theme) {
    'dark' => true,
    'light' => false,
    'system' =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness ==
          Brightness.dark,
    _ => widget.dark,
  };
  late bool? previous = widget.dark;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    preferences.addListener(changed);
    syncTheme();
  }

  void syncTheme() {
    if (!nativeTheme) return;
    final mode = Platform.isAndroid && preferences.theme == 'system'
        ? null
        : dark;
    if (previous != mode) {
      previous = mode;
      window.invokeMethod<bool>('dark', mode);
    }
  }

  void changed() {
    syncTheme();
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    if (!nativeTheme || state != AppLifecycleState.resumed) return;
    final value = await window.invokeMethod<int>('accent');
    if (mounted && value != _systemSeed) setState(() => _systemSeed = value);
  }

  @override
  void didChangePlatformBrightness() {
    if (preferences.theme == 'system') changed();
  }

  @override
  void dispose() {
    preferences.removeListener(changed);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void toggle() => preferences.set('theme', dark ? 'light' : 'dark');

  @override
  Widget build(BuildContext context) {
    final scheme = hubColors(
      dark: dark,
      seed: preferences.seed,
      systemSeed: _systemSeed,
      style: preferences.colorStyle,
      pureBlack: preferences.pureBlack,
    );
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: dark ? Brightness.dark : Brightness.light,
        colorScheme: scheme,
        fontFamily: Platform.isWindows ? 'Microsoft YaHei UI' : null,
        scaffoldBackgroundColor: Colors.transparent,
        popupMenuTheme: hgMenuTheme(dark)
            .copyWith(color: scheme.surfaceContainerHigh),
        switchTheme: SwitchThemeData(
          trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
          trackColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.onSurface.withValues(alpha: .18),
          ),
          thumbColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? scheme.onPrimary
                : scheme.surfaceContainerLowest,
          ),
        ),
        splashFactory: NoSplash.splashFactory,
      ),
      home: Startup(
        signature: widget.signature,
        child: mobilePlatform
            ? MobilePreview(toggle: toggle, openHost: widget.openHost)
            : Preview(
                toggle: toggle,
                sample: widget.sample,
                openHost: widget.openHost,
              ),
      ),
    );
  }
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
}) => HGPress(
  onTap: tap,
  tooltip: hint,
  padding: EdgeInsets.all(pad),
  radius: radius,
  shape: radius == 0 ? const RoundedRectangleBorder() : null,
  fill: fill,
  pressScale: radius == 0 ? 1 : .97,
  child: child,
);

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

Widget windowButton(
  IconData glyph,
  VoidCallback tap,
  String hint, {
  Color color = white,
  double size = 18,
}) => button(
  SizedBox(
    width: 45,
    height: 35,
    child: Icon(glyph, color: color, size: size),
  ),
  tap,
  hint: hint,
  radius: 0,
);

class Preview extends StatefulWidget {
  const Preview({super.key, required this.toggle, this.sample, this.openHost});
  final File? sample;
  final Future<Hpp> Function()? openHost;
  final VoidCallback toggle;
  @override
  State<Preview> createState() => _PreviewState();
}

mixin _PluginUpdates<T extends StatefulWidget> on State<T> {
  Timer? _tick;
  int revision = 0;

  Future<void> scheduleUpdates(
    Hpp host,
    FutureOr<void> Function() reload, {
    bool startup = true,
  }) async {
    try {
      final state = await (startup
          ? host.startupUpdates()
          : host.tickUpdates());
      if (mounted && state['changed'] == true) await reload();
    } on PluginFailure catch (e) {
      if (startup && mounted) {
        showHGDialog<void>(
          context: context,
          builder: (c) => HGDialog(
            title: const Text('插件更新失败'),
            content: Text('$e'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('关闭'),
              ),
            ],
          ),
        );
      } else {
        debugPrint('插件更新失败 $e');
      }
    }
    if (mounted) {
      _tick = Timer(
        const Duration(seconds: 5),
        () => scheduleUpdates(host, reload, startup: false),
      );
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }
}

class _PreviewState extends State<Preview>
    with SingleTickerProviderStateMixin, _PluginUpdates {
  late final expand = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  int page = 0, last = 2;
  final history = <int>[];
  final profileKey = GlobalKey<_ProfileState>();
  final catalogKey = GlobalKey<CatalogState>();
  final searchKey = GlobalKey<SourceSearchState>();
  final visited = <int>{};
  int? movie;
  PlaybackSession? session;
  Hpp? host;
  String? hostError;

  @override
  void initState() {
    super.initState();
    if (Platform.isMacOS || Platform.isLinux) {
      window.setMethodCallHandler((call) async {
        if (call.method == 'fullscreenChanged') {
          setState(() => full = call.arguments as bool);
        }
      });
    }
    if (widget.openHost != null) {
      if (preferences.start != 0 && widget.sample == null) {
        page = last = preferences.start;
        expand.value = 1;
      }
      startHost();
    }
    visited.add(page);
  }

  Future<void> startHost() async {
    setState(() => hostError = null);
    try {
      final ready = await widget.openHost!();
      if (!mounted) {
        ready.dispose();
        return;
      }
      setState(() => host = ready);
      scheduleUpdates(ready, () => setState(() => revision++));
    } catch (e) {
      if (mounted) setState(() => hostError = e.toString());
    }
  }

  Future<void> replaceHost(Future<void> Function() operation) async {
    _tick?.cancel();
    final old = host;
    if (session case final current?) {
      await current.close();
    }
    session = null;
    old?.dispose();
    if (mounted) setState(() => host = null);
    try {
      await operation();
    } finally {
      if (mounted) await startHost();
    }
  }

  void watch(PlaybackSession value) => setState(() => session = value);
  Future<void> groupsChanged() async {
    final plugins = await host!.list();
    if (!mounted) return;
    final available = {
      for (final plugin in plugins)
        if (const ['ready', 'unloaded'].contains(plugin.data['status'])) plugin.id,
    };
    setState(() {
      revision++;
      final current = session;
      if (current != null &&
          (!available.contains(current.key.plugin) ||
              !available.contains(current.media['providerId']))) {
        session = null;
      }
    });
    await profileKey.currentState?.reload();
  }
  bool full = false, mini = false, pinned = false;
  void togglePin() {
    setState(() => pinned = !pinned);
    window.invokeMethod('pin', pinned);
  }

  void toggleMini() {
    if (full) fullscreen();
    setState(() {
      if (page == 0) movie = 0;
      mini = !mini;
    });
    window.invokeMethod('mini', mini);
  }

  @override
  void dispose() {
    if (Platform.isMacOS || Platform.isLinux) window.setMethodCallHandler(null);
    expand.dispose();
    super.dispose();
  }

  void go(int i, {bool returning = false}) {
    if (i == page) return;
    if (!returning) history.add(page);
    visited.add(i);
    FocusManager.instance.primaryFocus?.unfocus();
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
    if (mini) toggleMini();
    window.invokeMethod('fullscreen', !full);
    setState(() => full = !full);
  }

  void back() {
    if (mini) {
      toggleMini();
      return;
    }
    if (full) {
      fullscreen();
    } else if (movie != null || session != null) {
      if (pinned) togglePin();
      setState(() {
        movie = null;
        session = null;
      });
    } else {
      if (page == 1 && catalogKey.currentState?.back() == true) return;
      if (page == 2 && searchKey.currentState?.closeExpanded() == true) return;
      if (page == 4 && profileKey.currentState?.back() == true) return;
      if (history.isNotEmpty) go(history.removeLast(), returning: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final size = MediaQuery.sizeOf(context);
    final w = size.width, h = size.height;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): back,
        const SingleActivator(LogicalKeyboardKey.f11): () {
          if (page == 0 || movie != null || session != null) fullscreen();
        },
      },
      child: Focus(
        skipTraversal: true,
        child: Material(
          type: MaterialType.transparency,
          child: Stack(
            children: [
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: expand,
                  builder: (context, _) {
                    final t = Curves.easeInOutCubicEmphasized.transform(
                      expand.value,
                    );
                    final rail = (w * .213).clamp(238.0, 303.0);
                    final player = movie != null || session != null;
                    final fg = player
                        ? white
                        : Color.lerp(white, colors.onSurface, t)!;
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(
                          color: dark && preferences.pureBlack
                              ? Colors.black
                              : colors.surface.withValues(
                                  alpha: Platform.isWindows
                                      ? (dark ? .61 : .60)
                                      : 1,
                                ),
                        ),
                        for (final section in visited.where((i) => i != 0))
                          Offstage(
                            key: ValueKey(section),
                            offstage: section != last || t == 0 || player,
                            child: AnimatedOpacity(
                              opacity: page == section && !player ? 1 : 0,
                              duration: hgMotion(context, 160),
                              curve: Curves.easeOutCubic,
                              child: ExcludeFocus(
                                excluding: page != section || player,
                                child: TickerMode(
                                  enabled: page == section && !player,
                                child: OverflowBox(
                                  minWidth: math.max(850, w),
                                  maxWidth: math.max(850, w),
                                  minHeight: math.max(550, h),
                                  maxHeight: math.max(550, h),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      if (widget.openHost != null &&
                                          (section == 1 ||
                                              section == 2 ||
                                              section == 3 ||
                                              section == 4))
                                        if (host == null)
                                          Center(
                                            child: hostError == null
                                                ? Padding(
                                                    padding: EdgeInsets.only(
                                                      left: rail,
                                                      top: 52,
                                                    ),
                                                    child:
                                                        section == 1 ||
                                                            section == 2
                                                        ? BrowseSkeleton(
                                                            compact: false,
                                                            banner:
                                                                section == 1,
                                                          )
                                                        : const SingleChildScrollView(
                                                            child:
                                                                SkeletonRows(),
                                                          ),
                                                  )
                                                : TextButton(
                                                    onPressed: startHost,
                                                    child: Text(
                                                      '$hostError · 重试',
                                                    ),
                                                  ),
                                          )
                                        else if (section == 4)
                                          Profile(
                                            key: profileKey,
                                            host: host!,
                                            rail: rail,
                                            toggle: widget.toggle,
                                            play: watch,
                                            manage: () => go(3),
                                            playing:
                                                page != 4 || session != null,
                                            replaceHost: replaceHost,
                                          )
                                        else
                                          HppWorkspace(
                                            catalogKey: section == 1
                                                ? catalogKey
                                                : null,
                                            searchKey: section == 2
                                                ? searchKey
                                                : null,
                                            key: ValueKey((
                                              section,
                                              revision,
                                              preferences.complete,
                                            )),
                                            active: page == section,
                                            host: host!,
                                            rail: rail,
                                            search: section == 2,
                                            toggle: widget.toggle,
                                            play: watch,
                                            manage: () => go(3),
                                            onGroupsChanged: groupsChanged,
                                          )
                                      else
                                        Browse(
                                          key: ValueKey(section),
                                          page: section,
                                          toggle: widget.toggle,
                                          onPlay: play,
                                          rail: rail,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (visited.contains(0))
                          Offstage(
                            key: const ValueKey('home'),
                            offstage: t == 1 || page != 0 && player,
                            child: ExcludeFocus(
                              excluding: page != 0,
                              child: IgnorePointer(
                                ignoring: page != 0,
                                child: Opacity(
                                  opacity: 1 - t,
                                  child:
                                      widget.openHost != null &&
                                          widget.sample == null
                                      ? ColoredBox(
                                          color: Colors.black,
                                          child: host == null
                                              ? Center(
                                                  child: hostError == null
                                                      ? const HomeSkeleton()
                                                      : TextButton(
                                                          onPressed: startHost,
                                                          child: Text(
                                                            '$hostError · 重试',
                                                          ),
                                                        ),
                                                )
                                              : HomeFeed(
                                                  key: ValueKey((
                                                    revision,
                                                    preferences.complete,
                                                    preferences.homeMode,
                                                    preferences.homeIds.join(
                                                      ',',
                                                    ),
                                                    preferences.autoplay,
                                                  )),
                                                  active: page == 0,
                                                  host: host!,
                                                  full: page == 0 && full,
                                                  onFull: fullscreen,
                                                  more: page == 0 && player
                                                      ? null
                                                      : () => play(0),
                                                  manage: () {
                                                    if (full) fullscreen();
                                                    go(3);
                                                  },
                                                ),
                                        )
                                      : Player(
                                          index: 0,
                                          active: page == 0,
                                          sample: widget.sample,
                                          full: page == 0 && full,
                                          onFull: fullscreen,
                                          more: page == 0 && player
                                              ? null
                                              : () => play(0),
                                        ),
                                ),
                              ),
                            ),
                          ),
                        if (player && page != 0)
                          Player(
                            key: ObjectKey(session ?? movie),
                            session: session,
                            index: movie ?? 0,
                            advance: watch,
                            full: full,
                            onFull: fullscreen,
                          ),
                        if (!full) ...[
                          if (!player)
                            Positioned(
                              top: 0,
                              left: 0,
                              right: 135,
                              height: 50,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onPanStart: Platform.isWindows
                                    ? (_) => window.invokeMethod('drag')
                                    : null,
                                onDoubleTap: player || !Platform.isWindows
                                    ? null
                                    : () => window.invokeMethod('maximize'),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 20),
                                    child: SvgPicture.asset(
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
                          if (Platform.isWindows && !player)
                            Positioned(
                              top: 0,
                              right: 0,
                              child: Row(
                                children: [
                                  windowButton(
                                    LucideIcons.minus,
                                    () => window.invokeMethod('minimize'),
                                    '最小化',
                                    color: fg,
                                    size: 20,
                                  ),
                                  windowButton(
                                    LucideIcons.square,
                                    () => window.invokeMethod('maximize'),
                                    '最大化',
                                    color: fg,
                                    size: 16,
                                  ),
                                  windowButton(
                                    LucideIcons.x,
                                    () => window.invokeMethod('close'),
                                    '关闭窗口',
                                    color: fg,
                                    size: 20,
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ],
                    );
                  },
                ),
              ),
              if (Platform.isWindows && !full) ...resizeEdges(),
              if (!full && movie == null && session == null)
                Positioned.fill(
                  child: _DesktopNavigation(page: page, expand: expand, go: go),
                ),
            ],
          ),
        ),
      ),
    );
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

class _DesktopNavigation extends StatefulWidget {
  const _DesktopNavigation({
    required this.page,
    required this.expand,
    required this.go,
  });

  final int page;
  final Animation<double> expand;
  final ValueChanged<int> go;

  @override
  State<_DesktopNavigation> createState() => _DesktopNavigationState();
}

class _DesktopNavigationState extends State<_DesktopNavigation>
    with SingleTickerProviderStateMixin {
  late final reveal = AnimationController.unbounded(vsync: this, value: 1);
  Timer? hide;
  bool hovering = false;
  bool focused = false;

  @override
  void initState() {
    super.initState();
    scheduleHide();
  }

  @override
  void didUpdateWidget(_DesktopNavigation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page) {
      hide?.cancel();
      hovering = false;
      reveal.value = 1;
      if (widget.page == 0) scheduleHide();
    }
  }

  void _animateReveal(double target) {
    if (MediaQuery.disableAnimationsOf(context)) {
      reveal.value = target;
      return;
    }
    reveal.animateWith(
      SpringSimulation(
        HGSpring.gentle,
        reveal.value,
        target,
        reveal.velocity,
      ),
    );
  }

  void scheduleHide([int milliseconds = 1800]) {
    hide?.cancel();
    if (widget.page != 0 || hovering || focused) return;
    hide = Timer(Duration(milliseconds: milliseconds), () {
      if (mounted) _animateReveal(0);
    });
  }

  void show() {
    hide?.cancel();
    _animateReveal(1);
  }

  @override
  void dispose() {
    hide?.cancel();
    reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Size(:width, :height) = MediaQuery.sizeOf(context);
    final rail = (width * .213).clamp(238.0, 303.0);
    final colors = Theme.of(context).colorScheme;
    return Focus(
      canRequestFocus: false,
      onFocusChange: (value) {
        focused = value;
        if (value) {
          show();
        } else {
          scheduleHide(350);
        }
      },
      child: AnimatedBuilder(
        animation: Listenable.merge([widget.expand, reveal]),
        builder: (context, _) {
          final t = Curves.easeInOutCubicEmphasized.transform(
            widget.expand.value,
          );
          double mix(double a, double b) => lerpDouble(a, b, t)!;
          final progress = reveal.value.clamp(0.0, 1.0);
          final stretch = progress;
          final spread = reveal.value.clamp(0.0, 1.06);
          final icons = const Interval(
            .31,
            .83,
            curve: Curves.easeOut,
          ).transform(progress);
          final mid = height * (.5 - .055 * stretch);
          final left = 10 * stretch.clamp(0.0, 1.0);
          final w = 6 + 50 * spread;
          final h = 36 + 252 * stretch;
          final selected = Color.lerp(white, colors.primary, t)!;
          final foreground = Color.lerp(ink, colors.onPrimary, t)!;
          return Stack(
            children: [
              if (t < 1)
                Positioned.fromRect(
                  rect: Rect.lerp(
                    Rect.fromLTWH(left, mid - h / 2, w, h),
                    Rect.fromLTWH(0, 0, rail, height),
                    t,
                  )!,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Color.lerp(
                          const Color(0xff39393e),
                          Colors.black,
                          icons,
                        )!.withValues(alpha: 1 - t),
                        borderRadius: BorderRadius.circular(w / 2 * (1 - t)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: .16 * (1 - t),
                            ),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              for (final (i, ic) in nav.indexed)
                Positioned(
                  left:
                      mix(left + w / 2 - 22, rail / 2 - 22) +
                      (i - 2) * rail / 5 * math.sin(t * math.pi / 2),
                  top:
                      mix(mid - 22, 73) +
                      (i - 2) * 52 * stretch * math.cos(t * math.pi / 2),
                  child: IgnorePointer(
                    ignoring: progress < .65,
                    child: Opacity(
                      opacity: icons,
                      child: Transform.scale(
                        scale: spread,
                        child: button(
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 210),
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: widget.page == i
                                  ? selected
                                  : Colors.transparent,
                            ),
                            child: Icon(
                              ic,
                              color: widget.page == i
                                  ? foreground
                                  : Color.lerp(white, colors.onSurface, t),
                              size: mix(23, 25),
                            ),
                          ),
                          () => widget.go(i),
                          hint: ['首页', '分类', '搜索', '插件', '我的'][i],
                          radius: 25,
                        ),
                      ),
                    ),
                  ),
                ),
              if (widget.page == 0 && icons == 0)
                Positioned(
                  left: 5,
                  top: mid - 24,
                  width: 32,
                  height: 48,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      show();
                      scheduleHide(2600);
                    },
                    child: Semantics(label: '展开导航', button: true),
                  ),
                ),
              if (widget.page == 0)
                Positioned(
                  left: 0,
                  top: mid - 156,
                  width: left + w + 16,
                  height: 312,
                  child: MouseRegion(
                    opaque: false,
                    hitTestBehavior: HitTestBehavior.translucent,
                    onEnter: (_) {
                      hovering = true;
                      show();
                    },
                    onExit: (_) {
                      hovering = false;
                      scheduleHide(350);
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
