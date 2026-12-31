part of 'main.dart';

const _films = [
  '海岸慢车',
  '白昼',
  '深海',
  '雨中来信',
  '旷野',
  '风起时',
  '暮色',
  '夜航',
  '远山',
  '海岸灯塔',
  '海风列车',
  '落日海岸',
];
const _tabs = ['首页', '分类', '插件', '我的'];
const _providers = ['南风影院', '云帆', '星河', '月光', '森林放映室', '山海', '青空'];
const _train = Size(1263, 1246);
Widget _poster(int i) => i < 9
    ? art(
        'films',
        22 + 192.5 * (i % 3),
        222 + 302.0 * (i ~/ 3),
        179,
        249,
        board: const Size(1199, 1312),
      )
    : cover([1, 2, 5][i - 9]);
Widget _logo(Color color) => SvgPicture.asset(
  'assets/hghub.svg',
  width: 88,
  semanticsLabel: 'HGhub',
  colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
);

class MobilePreview extends StatefulWidget {
  const MobilePreview({super.key, required this.toggle, this.openHost});
  final VoidCallback toggle;
  final Future<Hpp> Function()? openHost;
  @override
  State<MobilePreview> createState() => _MobilePreviewState();
}

class _MobilePreviewState extends State<MobilePreview> {
  Hpp? host;
  String? hostError;
  List<Plugin> installedPlugins = [];
  Plugin? catalogPlugin;
  final profileKey = GlobalKey<_ProfileState>();
  final catalogKey = GlobalKey<CatalogState>();
  final searchKey = GlobalKey<SourceSearchState>();
  bool get connected => widget.openHost != null;

  @override
  void initState() {
    super.initState();
    if (connected) startHost();
  }

  Future<void> startHost() async {
    if (hostError != null) setState(() => hostError = null);
    try {
      final ready = await widget.openHost!();
      try {
        final list = await ready.list();
        if (!mounted) {
          ready.dispose();
          return;
        }
        setState(() {
          host = ready;
          installedPlugins = list;
        });
      } catch (_) {
        ready.dispose();
        rethrow;
      }
    } catch (error) {
      if (mounted) setState(() => hostError = '$error');
    }
  }

  Future<void> reloadPlugins() async {
    final list = await host!.list();
    if (!mounted) return;
    final order = {for (final (i, p) in installedPlugins.indexed) p.id: i};
    list.sort(
      (a, b) =>
          (order[a.id] ?? order.length).compareTo(order[b.id] ?? order.length),
    );
    setState(() => installedPlugins = list);
  }

  Future<void> watchSession(PlaybackSession session) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => _MobilePlaybackRoute(session)),
    );
    if (mounted) profileKey.currentState?.reload();
  }

  int tab = const [0, 1, 1, 2, 3][preferences.start],
      source = 0,
      genre = 0,
      filter = 0;
  bool clean = false;
  bool homeFull = false;
  bool searching = preferences.start == 2,
      subscriptions = false,
      findPlugin = false;
  final query = TextEditingController(text: _films.first);
  final pluginQuery = TextEditingController();
  final selected = {..._providers};
  final disabled = {6, 8},
      updates = {0, 1, 3},
      installed = {0, 1, 2, 3, 4, 5, 6, 7, 8};
  bool get dark => Theme.of(context).brightness == Brightness.dark;
  ColorScheme get colors => Theme.of(context).colorScheme;
  Color get bg => colors.surface;
  Color get card => colors.surfaceContainer;
  Color get fg => colors.onSurface;
  Color get muted => colors.onSurfaceVariant;
  @override
  void dispose() {
    query.dispose();
    pluginQuery.dispose();
    host?.dispose();
    super.dispose();
  }

  final history = <int>[];
  void go(int i, {bool returning = false}) {
    if (tab != i && !returning) history.add(tab);
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      tab = i;
      searching = false;
      findPlugin = false;
      clean = homeFull = false;
    });
  }

  void openSearch() => setState(() => searching = true);
  void play(int i) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => MobilePlayer(index: i)));
  void back() {
    if (homeFull) {
      if (MediaQuery.orientationOf(context) == Orientation.portrait) {
        setState(() => homeFull = clean = false);
      }
      return;
    }
    if (searching && (searchKey.currentState?.closeExpanded() ?? false)) return;
    if (!searching && tab == 1 && (catalogKey.currentState?.back() ?? false)) {
      return;
    }
    if (tab == 3 && (profileKey.currentState?.back() ?? false)) return;
    if (searching || findPlugin) {
      go(tab);
    } else {
      if (history.isNotEmpty) go(history.removeLast(), returning: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final home = tab == 0 && !searching;
    final safe = MediaQuery.viewPaddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final light = home || dark;
    return PopScope(
      canPop:
          history.isEmpty &&
          !searching &&
          !homeFull &&
          !findPlugin &&
          !(connected && (tab == 1 || tab == 3)),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) back();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: (light ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent,
              systemNavigationBarContrastEnforced: false,
              systemNavigationBarIconBrightness: light
                  ? Brightness.light
                  : Brightness.dark,
            ),
        child: Material(
          color: home ? Colors.black : bg,
          child: prism.LiquidGlassHost(
            enabled: true,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  bottom:
                      home &&
                          !clean &&
                          (!connected || (!homeFull && keyboard == 0))
                      ? safe.bottom + 48
                      : keyboard,
                  child: AnimatedSwitcher(
                    transitionBuilder: (child, animation) => SlideTransition(
                      position:
                          Tween(
                            begin: const Offset(0, .06),
                            end: Offset.zero,
                          ).animate(
                            CurvedAnimation(
                              parent: animation,
                              curve: Curves.easeOutCubic,
                            ),
                          ),
                      child: child,
                    ),
                    duration: Duration(milliseconds: connected ? 0 : 260),
                    child: KeyedSubtree(
                      key: PageStorageKey((tab, searching)),
                      child: connected
                          ? livePage(home)
                          : home
                          ? PageView.builder(
                              scrollDirection: Axis.vertical,
                              itemCount: _films.length,
                              onPageChanged: (_) =>
                                  setState(() => clean = false),
                              itemBuilder: (_, i) => MobilePlayer(
                                index: i,
                                onMore: () => play(i),
                                onSearch: openSearch,
                                onClean: (v) => setState(() => clean = v),
                              ),
                            )
                          : SafeArea(
                              bottom: false,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                child: switch (tab) {
                                  0 || 1 => catalog(),
                                  2 => plugins(),
                                  _ => library(),
                                },
                              ),
                            ),
                    ),
                  ),
                ),
                if (keyboard == 0 &&
                    !searching &&
                    !(home && (clean || homeFull)))
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: safe.bottom,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: dock(),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget livePage(bool home) {
    final ready = host;
    if (ready == null) {
      return Center(
        child: hostError == null
            ? CircularProgressIndicator(color: home ? white : fg)
            : Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      hostError!,
                      style: TextStyle(color: home ? white : fg),
                    ),
                    TextButton(onPressed: startHost, child: const Text('重试')),
                  ],
                ),
              ),
      );
    }
    final visible = [
      for (final plugin in installedPlugins)
        if (preferences.complete || plugin.meta['mature'] != true) plugin,
    ];
    if (home) {
      return HomeFeed(
        host: ready,
        initialPlugins: installedPlugins,
        manage: () => go(2),
        full: homeFull,
        onFull: () => setState(() => homeFull = !homeFull),
        onSearch: openSearch,
        onClean: (value) => setState(() => clean = value),
      );
    }
    if (searching) {
      return SafeArea(
        bottom: false,
        child: SourceSearch(
          key: searchKey,
          hpp: ready,
          plugins: visible
              .where(
                (p) =>
                    p.supports('search.search') &&
                    p.supports('media.getDetail'),
              )
              .toList(),
          play: watchSession,
          onBack: back,
        ),
      );
    }
    final catalogs = visible
        .where(
          (p) =>
              p.supports('catalog.getCategories') && p.supports('catalog.list'),
        )
        .toList();
    final selected =
        catalogs.where((p) => p.id == catalogPlugin?.id).firstOrNull ??
        catalogs.firstOrNull;
    final media = MediaQuery.of(context);
    final dockInset = media.viewInsets.bottom == 0
        ? media.viewPadding.bottom + 80
        : 0.0;
    return MediaQuery(
      data: media.copyWith(padding: media.padding.copyWith(bottom: dockInset)),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: switch (tab) {
            2 => PluginCenter(
              compact: true,
              hpp: ready,
              plugins: visible,
              reload: reloadPlugins,
              reorder: (group) {
                final ids = group.map((p) => p.id).toSet();
                var index = 0;
                setState(
                  () => installedPlugins = [
                    for (final p in installedPlugins)
                      if (ids.contains(p.id)) group[index++] else p,
                  ],
                );
              },
              rail: 0,
              toggle: widget.toggle,
            ),
            3 => Profile(
              key: profileKey,
              compact: true,
              host: ready,
              rail: 0,
              toggle: widget.toggle,
              play: watchSession,
              playing: false,
              manage: () => go(2),
            ),
            _ => Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: selected == null
                          ? const Text(
                              '分类',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                              ),
                            )
                          : tabs(
                              catalogs.map((p) => p.name).toList(),
                              catalogs.indexOf(selected),
                              (index) => setState(
                                () => catalogPlugin = catalogs[index],
                              ),
                              16,
                            ),
                    ),
                    IconButton(
                      tooltip: '搜索',
                      onPressed: openSearch,
                      icon: const Icon(LucideIcons.search),
                    ),
                  ],
                ),
                Expanded(
                  child: selected == null
                      ? const Center(child: Text('暂无支持分类的片源'))
                      : Catalog(
                          key: catalogKey,
                          host: ready,
                          plugin: selected,
                          play: watchSession,
                          compact: true,
                        ),
                ),
              ],
            ),
          },
        ),
      ),
    );
  }

  Widget dock() => TweenAnimationBuilder<double>(
    tween: Tween(end: tab == 0 ? 0 : 1),
    duration: const Duration(milliseconds: 460),
    curve: Curves.easeInOutCubicEmphasized,
    builder: (context, t, _) {
      final height = 48 + 20 * t;
      return Padding(
        padding: EdgeInsets.fromLTRB(6 + 5 * t, 0, 6 + 5 * t, 6 * t),
        child: SizedBox(
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (t > 0)
                prism.LiquidGlassFade(
                  opacity: AlwaysStoppedAnimation(t),
                  child: prism.LiquidGlass(
                    style: prism.LiquidGlassStyle(
                      tint: colors.surfaceContainer.withValues(
                        alpha: dark ? .59 : .72,
                      ),
                      blur: 9,
                      haze: .35,
                      hazeBlur: 19,
                      rim: .65,
                      hairline: .2,
                      refraction: 34,
                      bevel: 14,
                    ),
                    borderRadius: BorderRadius.circular(20 + 12 * t),
                    shadows: const [
                      BoxShadow(
                        color: Colors.black12,
                        blurRadius: 16,
                        offset: Offset(0, 4),
                      ),
                    ],
                    child: const SizedBox.expand(),
                  ),
                ),
              Padding(
                padding: EdgeInsets.all(7 * t),
                child: LayoutBuilder(
                  builder: (context, c) => Stack(
                    fit: StackFit.expand,
                    children: [
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 320),
                        curve: Curves.easeOutCubic,
                        left: c.maxWidth * tab / 4 + 3,
                        right: c.maxWidth * (3 - tab) / 4 + 3,
                        top: 0,
                        bottom: 0,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.primary.withValues(alpha: t),
                            borderRadius: BorderRadius.circular(23),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          for (final (i, text) in _tabs.indexed)
                            Expanded(
                              child: Semantics(
                                selected: i == tab,
                                button: true,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => go(i),
                                  child: Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SizedBox(
                                          height: preferences.tabIcons
                                              ? 24 * t
                                              : 0,
                                          child: Transform.scale(
                                            scale: preferences.tabIcons ? t : 0,
                                            child: Icon(
                                              nav[[0, 1, 3, 4][i]],
                                              size: 20,
                                              color:
                                                  (i == tab
                                                          ? colors.onPrimary
                                                          : fg)
                                                      .withValues(alpha: t),
                                            ),
                                          ),
                                        ),
                                        label(
                                          text,
                                          preferences.tabIcons
                                              ? 16 - 5 * t
                                              : 14,
                                          bold: i == tab,
                                          color: Color.lerp(
                                            i == tab ? white : Colors.white70,
                                            i == tab ? colors.onPrimary : fg,
                                            t,
                                          ),
                                        ),
                                      ],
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
              ),
            ],
          ),
        ),
      );
    },
  );
  Widget tabs(
    List<String> names,
    int active,
    ValueChanged<int> change,
    double size, {
    bool line = true,
  }) => SizedBox(
    height: size + 26,
    child: ListView(
      key: const PageStorageKey('source-tabs'),
      scrollDirection: Axis.horizontal,
      children: [
        for (final (i, s) in names.indexed)
          button(
            Container(
              alignment: Alignment.center,
              margin: const EdgeInsets.symmetric(horizontal: 9),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    width: 2.5,
                    color: line && active == i
                        ? colors.primary
                        : Colors.transparent,
                  ),
                ),
              ),
              child: label(
                s,
                active == i ? size : size - 1,
                bold: active == i,
                color: active == i ? colors.primary : muted,
              ),
            ),
            () => change(i),
          ),
      ],
    ),
  );
  Widget field(TextEditingController controller, String hint) => TextField(
    controller: controller,
    onChanged: (_) => setState(() {}),
    decoration: InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: card,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide.none,
      ),
      suffixIcon: icon(
        LucideIcons.x,
        () => setState(controller.clear),
        '清空',
        size: 17,
      ),
    ),
  );
  Widget catalog() {
    final list = [
      for (int n = 0; n < _films.length; n++) (n + source) % _films.length,
    ];
    if (searching) {
      return Column(
        children: [
          Row(
            children: [
              icon(LucideIcons.chevronLeft, back, '返回'),
              Expanded(child: field(query, '搜索影片')),
            ],
          ),
          gap,
          Row(
            children: [
              label('搜索结果', 19, bold: true),
              const Spacer(),
              button(
                Row(
                  children: [
                    label('来源 (${selected.length})  ', 14),
                    const Icon(LucideIcons.slidersHorizontal, size: 19),
                  ],
                ),
                chooseSources,
                pad: 8,
              ),
            ],
          ),
          Expanded(
            child: ListView(
              children: [
                if (selected.isEmpty)
                  const Center(child: Text('请选择搜索来源'))
                else if (!_films.any((s) => s.contains(query.text.trim())))
                  const Center(child: Text('没有匹配的影片'))
                else
                  for (final i in list)
                    if (_films[i].contains(query.text.trim()))
                      button(
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 102,
                                height: 142,
                                child: rounded(_poster(i)),
                              ),
                              gap,
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    label(_films[i], 18, bold: true),
                                    label(
                                      '电影  ·  ${selected.first}',
                                      14,
                                      color: muted,
                                    ),
                                    gap,
                                    Text(
                                      '一趟沿海而行的慢车，载着告别、重逢与未完成的夏天。',
                                      style: TextStyle(color: muted),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        () => play(i),
                      ),
              ],
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: tabs(
                _providers,
                source,
                (i) => setState(() => source = i),
                17,
                line: false,
              ),
            ),
            icon(LucideIcons.search, openSearch, '搜索'),
          ],
        ),
        tabs(
          ['全部', '电影', '剧集', '动漫', '综艺', '纪录片', '短剧'],
          genre,
          (i) => setState(() => genre = i),
          15,
        ),
        const SizedBox(height: 10),
        Expanded(
          child: GridView.count(
            padding: const EdgeInsets.only(bottom: 120),
            crossAxisCount: math.max(
              3,
              MediaQuery.sizeOf(context).width ~/ 135,
            ),
            childAspectRatio: .625,
            crossAxisSpacing: 7,
            mainAxisSpacing: 9,
            children: [
              for (final i in list)
                if (genre == 0 || i % 6 == genre - 1)
                  button(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: rounded(
                            SizedBox.expand(child: _poster(i)),
                            r: 9,
                          ),
                        ),
                        const SizedBox(height: 4),
                        label(_films[i], 14),
                      ],
                    ),
                    () => play(i),
                  ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> chooseSources() async {
    final draft = {...selected};
    final result = await showHGSheet<bool>(
      context: context,
      snap: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),

            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    label('搜索来源', 22, bold: true),
                    const Spacer(),
                    Checkbox(
                      activeColor: fg,
                      checkColor: bg,
                      value: draft.length == _providers.length,
                      onChanged: (all) => update(
                        () => all! ? draft.addAll(_providers) : draft.clear(),
                      ),
                    ),
                    const Text('全选'),
                  ],
                ),
                Expanded(
                  child: ListView(
                    primary: true,
                    padding: EdgeInsets.zero,
                    children: [
                      for (final s in _providers)
                        CheckboxListTile(
                          value: draft.contains(s),
                          activeColor: fg,
                          checkColor: bg,
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: label(s, 16),
                          secondary: CircleAvatar(
                            backgroundColor: bg,
                            foregroundColor: fg,
                            radius: 16,
                            child: Text(s[0]),
                          ),
                          onChanged: (yes) => update(() {
                            if (yes!) {
                              draft.add(s);
                            } else {
                              draft.remove(s);
                            }
                          }),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    label('已选 ${draft.length} 项', 16),
                    const Spacer(),
                    button(
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 22,
                          vertical: 10,
                        ),
                        child: label('完成', 16, color: bg),
                      ),
                      () => Navigator.pop(ctx, true),
                      fill: fg,
                      radius: 16,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result == true && mounted) {
      setState(() {
        selected
          ..clear()
          ..addAll(draft);
      });
    }
  }

  Widget plugins() {
    const feeds = ['南风片库', '星河精选', '光影社'];
    Widget entry(int i, {bool sub = false}) {
      final name = sources[i];
      return ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        leading: Container(
          width: sub ? 36 : 50,
          height: sub ? 36 : 50,
          decoration: BoxDecoration(
            color: paper,
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(
            [..._BrowseState.marks, LucideIcons.film][i],
            color: ink,
            size: sub ? 23 : 29,
          ),
        ),
        title: label(name, sub ? 15 : 17, bold: true),
        subtitle: sub
            ? null
            : label('v2.${i + 1}.0 · ${feeds[i % 3]}', 12, color: muted),
        trailing: sub || updates.contains(i)
            ? button(
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  child: label(
                    sub ? (installed.contains(i) ? '已安装' : '＋ 安装') : '更新',
                    13,
                    bold: true,
                    color: bg,
                  ),
                ),
                () => setState(() {
                  if (sub) {
                    installed.add(i);
                  } else {
                    updates.remove(i);
                  }
                }),
                fill: sub && installed.contains(i) ? muted : fg,
                radius: 24,
              )
            : Switch(
                value: !disabled.contains(i),
                activeThumbColor: bg,
                activeTrackColor: fg,
                onChanged: (on) => setState(() {
                  if (on) {
                    disabled.remove(i);
                  } else {
                    disabled.add(i);
                  }
                }),
              ),
      );
    }

    return ListView(
      padding: const EdgeInsets.only(top: 12, bottom: 116),
      children: [
        Align(alignment: Alignment.centerLeft, child: _logo(fg)),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: tabs(
                ['安装', '订阅'],
                subscriptions ? 1 : 0,
                (i) => setState(() => subscriptions = i == 1),
                23,
              ),
            ),
            icon(
              LucideIcons.search,
              () => setState(() => findPlugin = !findPlugin),
              '查找插件',
            ),
            icon(
              LucideIcons.plus,
              () => showHGSheet<void>(
                context: context,
                builder: (ctx) => SafeArea(
                  child: ListTile(
                    leading: const Icon(LucideIcons.link),
                    title: const Text('添加订阅'),
                    onTap: () => Navigator.pop(ctx),
                  ),
                ),
              ),
              '添加',
            ),
          ],
        ),
        if (findPlugin) field(pluginQuery, '查找插件'),
        const SizedBox(height: 12),
        if (!subscriptions) ...[
          Row(
            children: [
              for (final (i, s) in [
                '全部 ${installed.length}',
                '可更新 ${updates.length}',
                '已停用 ${disabled.length}',
              ].indexed)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: button(
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      child: label(s, 13, color: filter == i ? bg : fg),
                    ),
                    () => setState(() => filter = i),
                    fill: filter == i ? fg : card,
                    radius: 24,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          for (final i in installed)
            if ((!findPlugin || sources[i].contains(pluginQuery.text)) &&
                (filter == 0 || (filter == 1 ? updates : disabled).contains(i)))
              entry(i),
        ] else ...[
          Row(
            children: [
              label('3 个订阅', 17, bold: true),
              const Spacer(),
              const Icon(LucideIcons.refreshCw, size: 17),
              label('  全部同步', 14),
            ],
          ),
          gap,
          for (final (i, s) in feeds.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: rounded(
                Material(
                  color: card,
                  child: ExpansionTile(
                    key: PageStorageKey(s),
                    initiallyExpanded: i == 0,
                    shape: const Border(),
                    leading: Icon(
                      [
                        LucideIcons.layers,
                        LucideIcons.sparkles,
                        LucideIcons.film,
                      ][i],
                      size: 28,
                    ),
                    title: label(s, 18, bold: true),
                    subtitle: label('4 个插件 · 刚刚同步', 13, color: muted),
                    childrenPadding: const EdgeInsets.all(9),
                    children: [
                      rounded(
                        Material(
                          color: bg,
                          child: Column(
                            children: [
                              for (int j = 0; j < 4; j++)
                                if (!findPlugin ||
                                    sources[(i * 3 + j) % 9].contains(
                                      pluginQuery.text,
                                    ))
                                  entry((i * 3 + j) % 9, sub: true),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget library() => ListView(
    padding: const EdgeInsets.only(top: 12, bottom: 114),
    children: [
      Row(
        children: [
          label('我的', 30, bold: true),
          const Spacer(),
          icon(
            dark ? LucideIcons.sun : LucideIcons.moon,
            widget.toggle,
            '切换主题',
          ),
        ],
      ),
      gap,
      label('继续观看', 18, bold: true),
      const SizedBox(height: 10),
      button(
        AspectRatio(
          aspectRatio: 2.4,
          child: Stack(
            fit: StackFit.expand,
            children: [
              art('train', 670, 235, 540, 120, board: _train),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black87],
                  ),
                ),
              ),
              Positioned(
                bottom: 22,
                left: 15,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    label(_films.first, 18, bold: true, color: white),
                    label('第 3 集 · 08:24', 14, color: white),
                  ],
                ),
              ),
              const Positioned(
                right: 14,
                bottom: 22,
                child: CircleAvatar(
                  radius: 17,
                  backgroundColor: white,
                  child: Icon(Icons.play_arrow, color: ink),
                ),
              ),
              const Positioned(
                bottom: 11,
                left: 15,
                right: 15,
                child: LinearProgressIndicator(
                  value: .28,
                  color: white,
                  backgroundColor: Colors.white30,
                  minHeight: 3,
                ),
              ),
            ],
          ),
        ),
        () => play(0),
        radius: 15,
      ),
      gap,
      rounded(
        Material(
          color: card,
          child: Row(
            children: [
              for (final (i, s) in ['观看历史', '我的收藏', '偏好设置'].indexed)
                Expanded(
                  child: button(
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Column(
                        children: [
                          Icon(
                            [
                              LucideIcons.history,
                              LucideIcons.star,
                              LucideIcons.slidersHorizontal,
                            ][i],
                          ),
                          const SizedBox(height: 6),
                          label(s, 14),
                        ],
                      ),
                    ),
                    () => i == 2
                        ? Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (context) => Scaffold(
                                backgroundColor: Theme.of(context)
                                    .colorScheme
                                    .surface,
                                appBar: AppBar(title: const Text('偏好设置')),
                                body: const SafeArea(
                                  child: SettingsPage(mobile: true),
                                ),
                              ),
                            ),
                          )
                        : showHGSheet<void>(
                            context: context,
                            builder: (ctx) => SafeArea(
                              child: ListTile(
                                title: Text(s),
                                subtitle: Text(_films.first),
                                trailing: const Icon(LucideIcons.play),
                                onTap: () {
                                  Navigator.pop(ctx);
                                  play(0);
                                },
                              ),
                            ),
                          ),
                  ),
                ),
            ],
          ),
        ),
      ),
      gap,
      ListTile(
        leading: const Icon(LucideIcons.puzzle),
        title: label('插件管理', 16),
        trailing: const Icon(LucideIcons.chevronRight),
        onTap: () => go(2),
      ),
    ],
  );
}
