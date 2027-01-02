part of 'main.dart';

class Profile extends StatefulWidget {
  const Profile({
    super.key,
    required this.host,
    required this.rail,
    required this.toggle,
    required this.play,
    required this.playing,
    this.compact = false,
    this.manage,
    this.replaceHost,
  });
  final Hpp host;
  final double rail;
  final VoidCallback toggle;
  final ValueChanged<PlaybackSession> play;
  final bool playing;
  final bool compact;
  final VoidCallback? manage;
  final Future<void> Function(Future<void> Function())? replaceHost;
  @override
  State<Profile> createState() => _ProfileState();
}

class _ProfileState extends State<Profile> {
  static const names = ['继续观看', '我的收藏', '观看历史', '偏好设置', '云端片库'];
  static const icons = [
    LucideIcons.play,
    LucideIcons.star,
    LucideIcons.history,
    LucideIcons.slidersHorizontal,
    LucideIcons.cloud,
  ];
  late int page = widget.compact ? 2 : 0;
  bool managing = false;
  List<Plugin> get cloudSources => plugins.values
      .where(
        (p) =>
            (preferences.complete || p.meta['mature'] != true) &&
            p.supports('library.listMedia'),
      )
      .toList();
  Widget cloud() => widget.playing || cloudSources.isEmpty
      ? const SizedBox.shrink()
      : CloudLibrary(
          host: widget.host,
          sources: cloudSources,
          manage: widget.manage,
          play: widget.play,
          onImport: reload,
        );
  final pages = <int>[];
  bool back() {
    if (managing) {
      setState(() {
        managing = false;
        selected.clear();
      });
      return true;
    }
    if (pages.isEmpty) return false;
    setState(() {
      page = pages.removeLast();
      selected.clear();
    });
    return true;
  }

  List<Json>? entries;
  Map<String, Plugin> plugins = {};
  String? error;
  final selected = <(String, String)>{};
  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void didUpdateWidget(Profile old) {
    super.didUpdateWidget(old);
    if (old.playing && !widget.playing) reload();
  }

  Future<void> reload() async {
    final h = widget.host;
    try {
      final list = await h.library();
      final installed = await h.list();
      if (!mounted) return;
      setState(() {
        error = null;
        plugins = {for (final p in installed) p.id: p};
        entries = list;
        if (cloudSources.isEmpty) {
          pages.removeWhere((i) => i == 4);
          if (page == 4) page = widget.compact ? 2 : 0;
        }
      });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  List<Json> get visible => [
    for (final e in entries ?? <Json>[])
      if (preferences.complete ||
          plugins[e['pluginId']]?.meta['mature'] != true)
        e,
  ];
  (String, String) keyOf(Json e) => (e['pluginId'], e['mediaId']);
  Future<void> remove(List<Json> items) async {
    final confirm = await showHGDialog<bool>(
      context: context,
      builder: (c) => HGDialog(
        danger: true,
        title: Text('删除 ${items.length} 条观看记录？'),
        content: const Text('将清除所选作品的全部分集进度，保留收藏。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('删除记录'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      for (var i = 0; i < items.length; i += 500) {
        await widget.host.removeHistory(items.skip(i).take(500).toList());
      }
      selected.clear();
      managing = false;
      if (mounted) await reload();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Future<void> open(Json e, Plugin p) async {
    final session = await showMediaPanel(
      context: context,
      builder: (_) => EpisodePicker(
        hpp: widget.host,
        plugin: p,
        item: e['item'],
        resume: e['lastProgress'],
      ),
    );
    if (session == null) return;
    if (mounted) {
      widget.play(session);
    } else {
      await session.close();
    }
  }

  static const libraryGrid = SliverGridDelegateWithMaxCrossAxisExtent(
    maxCrossAxisExtent: 128,
    crossAxisSpacing: 10,
    mainAxisSpacing: 16,
    childAspectRatio: .54,
  );

  Widget library(Color shade) {
    if (error != null) {
      return Center(
        child: TextButton(onPressed: reload, child: Text('$error · 重试')),
      );
    }
    if (entries == null) {
      return widget.compact
          ? Skeleton(
              child: GridView.builder(
                gridDelegate: libraryGrid,
                itemCount: 12,
                itemBuilder: (_, _) => const PosterSkeleton(subtitle: true),
              ),
            )
          : const SingleChildScrollView(child: SkeletonRows(large: true));
    }
    final rows = visible
        .where(
          (e) => page == 1
              ? e['favorite'] == true
              : e['lastProgress'] != null &&
                    (page == 2 || e['lastProgress']['completed'] != true),
        )
        .toList();
    int time(Json e) => page == 1 ? e['updatedAt'] : e['lastProgress']['at'];
    rows.sort((a, b) => time(b).compareTo(time(a)));
    Widget buildItem(BuildContext context, int i) {
      final e = rows[i];
      final Json item = e['item'];
      final Json? last = e['lastProgress'];
      final plugin = plugins[e['pluginId']];
      final available = plugin != null && plugin.supports('media.getDetail');
      final num duration = last?['durationSec'] ?? 0;
      final elapsed = Duration(seconds: (last?['positionSec'] ?? 0).floor());
      final at = elapsed.toString().split('.').first;
      Future<void> toggleFavorite() async {
        try {
          await widget.host.favorite(e['pluginId'], item, !e['favorite']);
          if (mounted) await reload();
        } catch (ex) {
          if (mounted) {
            setState(() => error = ex.toString());
          }
        }
      }

      if (widget.compact) {
        final checked = selected.contains(keyOf(e));
        return HGPress(
          radius: HGRadius.poster,
          pressScale: .97,
          onTap: managing
              ? () => setState(() {
                  if (checked) {
                    selected.remove(keyOf(e));
                  } else {
                    selected.add(keyOf(e));
                  }
                })
              : available
              ? () => open(e, plugin)
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ClipPath(
                  clipper: ShapeBorderClipper(
                    shape: hgShape(HGRadius.poster),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: shade),
                      if (available && item['cover'] != null)
                        _LibraryCover(
                          host: widget.host,
                          plugin: plugin.id,
                          cover: item['cover'],
                          key: ValueKey(keyOf(e)),
                        )
                      else
                        Icon(available ? LucideIcons.film : LucideIcons.unplug),
                      Positioned(
                        top: 6,
                        right: 6,
                        child: managing
                            ? Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                  color: checked
                                      ? Theme.of(context).colorScheme.primary
                                      : Colors.black.withValues(alpha: .46),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  checked
                                      ? LucideIcons.check
                                      : LucideIcons.circle,
                                  size: 15,
                                  color: checked
                                      ? Theme.of(context).colorScheme.onPrimary
                                      : white,
                                ),
                              )
                            : Tooltip(
                                message: e['favorite'] ? '取消收藏' : '收藏',
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: toggleFavorite,
                                  child: Container(
                                    width: 28,
                                    height: 28,
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(
                                        alpha: .44,
                                      ),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Colors.white.withValues(
                                          alpha: .16,
                                        ),
                                        width: .5,
                                      ),
                                    ),
                                    child: Icon(
                                      e['favorite']
                                          ? Icons.star
                                          : LucideIcons.star,
                                      size: 15,
                                      color: e['favorite']
                                          ? const Color(0xffffd166)
                                          : white,
                                    ),
                                  ),
                                ),
                              ),
                      ),
                      if (duration > 0)
                        Positioned(
                          bottom: 6,
                          left: 6,
                          right: 6,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: (last!['positionSec'] / duration).clamp(
                                0.0,
                                1.0,
                              ),
                              minHeight: 3,
                              color: white,
                              backgroundColor: Colors.black45,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              label(item['title'], 14, bold: true),
              label(
                !available
                    ? '来源不可用'
                    : last == null
                    ? plugin.name
                    : last['completed'] == true
                    ? '已看完'
                    : '已看至 $at',
                11,
                color: Theme.of(context).hintColor,
              ),
            ],
          ),
        );
      }
      return HGPress(
        radius: 14,
        fill: HGSurface.card(context),
        border: BorderSide(color: HGSurface.outline(context), width: .5),
        padding: const EdgeInsets.all(12),
        pressScale: .99,
        onTap: available ? () => open(e, plugin) : null,
        child: Row(
          children: [
            if (page == 2)
              Checkbox(
                value: selected.contains(keyOf(e)),
                onChanged: (v) => setState(() {
                  if (v!) {
                    selected.add(keyOf(e));
                  } else {
                    selected.remove(keyOf(e));
                  }
                }),
              ),
            if (available && item['cover'] != null)
              _LibraryCover(
                host: widget.host,
                plugin: plugin.id,
                cover: item['cover'],
                key: ValueKey(keyOf(e)),
              )
            else
              SizedBox(
                width: 58,
                height: 78,
                child: Icon(
                  available ? LucideIcons.film : LucideIcons.unplug,
                ),
              ),
            gap,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label(item['title'], 16, bold: true),
                  const SizedBox(height: 8),
                  label(
                    [
                      plugin?.name ?? e['pluginId'],
                      if (!available) '来源不可用',
                      if (last != null)
                        last['completed'] == true ? '已看完' : '已看至 $at',
                    ].join('  ·  '),
                    13,
                    color: Theme.of(context).hintColor,
                  ),
                  if (duration > 0) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: 180,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: (last!['positionSec'] / duration).clamp(
                            0.0,
                            1.0,
                          ),
                          minHeight: 3,
                          color: Theme.of(context).colorScheme.primary,
                          backgroundColor: shade,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            IconButton(
              tooltip: e['favorite'] ? '取消收藏' : '收藏',
              icon: Icon(
                e['favorite'] ? Icons.star : LucideIcons.star,
                size: 20,
                color: e['favorite'] ? const Color(0xffffb703) : null,
              ),
              onPressed: toggleFavorite,
            ),
            if (available) const Icon(LucideIcons.chevronRight, size: 18),
          ],
        ),
      );
    }

    return Column(
      children: [
        if (!widget.compact || managing)
          Row(
            children: [
              if (!widget.compact) label(names[page], 22, bold: true),
              const Spacer(),
              if (page == 2 && rows.isNotEmpty) ...[
                if (selected.isNotEmpty)
                  TextButton(
                    onPressed: () => setState(selected.clear),
                    child: const Text('取消选择'),
                  ),
                TextButton(
                  onPressed: () => remove(
                    selected.isEmpty
                        ? rows
                        : rows
                              .where((e) => selected.contains(keyOf(e)))
                              .toList(),
                  ),
                  child: Text(
                    selected.isEmpty ? '清空历史' : '删除所选 (${selected.length})',
                  ),
                ),
              ],
            ],
          ),
        if (!widget.compact) const SizedBox(height: 22),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icons[page],
                        size: 42,
                        color: Theme.of(context).hintColor,
                      ),
                      gap,
                      Text(['暂无未看完的影片', '暂无收藏', '暂无观看记录'][page]),
                    ],
                  ),
                )
              : widget.compact
              ? GridView.builder(
                  key: PageStorageKey(page),
                  itemCount: rows.length,
                  gridDelegate: libraryGrid,
                  itemBuilder: buildItem,
                )
              : ListView.separated(
                  key: PageStorageKey(page),
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: buildItem,
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final fg = scheme.onSurface;
    final shade = fg.withValues(alpha: .06);
    if (widget.compact) {
      final items = visible;
      final watching = items
          .where(
            (e) =>
                e['lastProgress'] != null &&
                e['lastProgress']['completed'] != true,
          )
          .length;
      final watched = items
          .where((e) => e['lastProgress']?['completed'] == true)
          .length;
      final favorites = items.where((e) => e['favorite'] == true).length;
      return Column(
        children: [
          Row(
            children: [
              Expanded(child: label('我的', 23, bold: true)),
              icon(
                dark ? LucideIcons.sun : LucideIcons.moon,
                widget.toggle,
                '切换主题',
              ),
            ],
          ),
          if (MediaQuery.orientationOf(context) == Orientation.portrait)
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 10),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: HGSurface.card(context),
                  shape: hgShape(
                    HGRadius.card,
                    side: dark
                        ? BorderSide(
                            color: HGSurface.outline(context),
                            width: .5,
                          )
                        : BorderSide.none,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 6,
                  ),
                  child: Row(
                    children: [
                      for (final (targetPage, name, count) in [
                        (2, '在看', watching),
                        (2, '看完', watched),
                        (1, '收藏', favorites),
                      ])
                        Expanded(
                          child: HGPress(
                            radius: 12,
                            haptic: true,
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            onTap: () => setState(() {
                              page = targetPage;
                              selected.clear();
                              managing = false;
                            }),
                            child: Column(
                              spacing: 3,
                              children: [
                                if (entries == null && error == null)
                                  const SizedBox(
                                    height: 30,
                                    child: Center(
                                      child: Skeleton(
                                        child: Bone(width: 32, height: 20),
                                      ),
                                    ),
                                  )
                                else
                                  label(
                                    entries == null ? '–' : '$count',
                                    22,
                                    bold: true,
                                  ),
                                label(
                                  name,
                                  12,
                                  color: fg.withValues(alpha: .6),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          if (widget.manage case final manage?)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _PluginEntry(
                count: entries == null
                    ? null
                    : plugins.values
                          .where(
                            (plugin) =>
                                plugin.enabled &&
                                (preferences.complete ||
                                    plugin.meta['mature'] != true),
                          )
                          .length,
                onTap: manage,
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final tabs = [
                        (2, '历史'),
                        (1, '收藏'),
                        if (cloudSources.isNotEmpty) (4, '云端片库'),
                        (3, '设置'),
                      ];
                      final currentLabel =
                          tabs.where((t) => t.$1 == page).firstOrNull?.$2 ??
                          tabs.first.$2;
                      return HGSegments(
                        [for (final t in tabs) t.$2],
                        currentLabel,
                        (label) {
                          final next = tabs
                              .firstWhere((t) => t.$2 == label)
                              .$1;
                          if (next == page) return;
                          HapticFeedback.selectionClick();
                          setState(() {
                            page = next;
                            selected.clear();
                            managing = false;
                          });
                        },
                        height: 36,
                      );
                    },
                  ),
                ),
                if (page == 2 && watching + watched > 0) ...[
                  const SizedBox(width: 6),
                  TextButton(
                    onPressed: () => setState(() {
                      managing = !managing;
                      selected.clear();
                    }),
                    child: Text(managing ? '完成' : '管理'),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: hgMotion(context, 180),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: KeyedSubtree(
                key: ValueKey(page),
                child: page == 3
                    ? SettingsPage(
                        host: widget.host,
                        entries: items,
                        mobile: true,
                        replaceHost: widget.replaceHost,
                      )
                    : page == 4
                    ? cloud()
                    : library(shade),
              ),
            ),
          ),
        ],
      );
    }
    return Stack(
      children: [
        Positioned(
          left: 16,
          width: widget.rail - 32,
          top: 144,
          bottom: 16,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 13, bottom: 18),
                child: label('我的', 22, bold: true),
              ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    for (final (i, name) in names.indexed)
                      if (i != 4 || cloudSources.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: button(
                            Row(
                              children: [
                                Icon(
                                  icons[i],
                                  size: 19,
                                  color: i == page ? scheme.primary : null,
                                ),
                                gap,
                                label(name, 16, bold: i == page),
                              ],
                            ),
                            () => setState(() {
                              if (page != i) pages.add(page);
                              page = i;
                              selected.clear();
                            }),
                            pad: 14,
                            fill: i == page
                                ? scheme.primary.withValues(alpha: .13)
                                : null,
                          ),
                        ),
                  ],
                ),
              ),
              icon(
                dark ? LucideIcons.sun : LucideIcons.moon,
                widget.toggle,
                dark ? '切换浅色' : '切换深色',
              ),
            ],
          ),
        ),
        Positioned(
          left: widget.rail,
          top: 51,
          right: 10,
          bottom: 10,
          child: Material(
            color: HGSurface.page(context),
            shape: hgShape(
              HGRadius.card,
              side: BorderSide(color: HGSurface.outline(context), width: .75),
            ),
            clipBehavior: Clip.antiAlias,
            child: page == 3
                ? SettingsPage(
                    host: widget.host,
                    entries: visible,
                    replaceHost: widget.replaceHost,
                  )
                : Padding(
                    padding: const EdgeInsets.all(28),
                    child: page == 4 ? cloud() : library(shade),
                  ),
          ),
        ),
      ],
    );
  }
}

class _LibraryCover extends StatefulWidget {
  const _LibraryCover({
    super.key,
    required this.host,
    required this.plugin,
    required this.cover,
  });
  final Hpp host;
  final String plugin;
  final Object cover;
  @override
  State<_LibraryCover> createState() => _LibraryCoverState();
}

class _LibraryCoverState extends State<_LibraryCover> {
  late final host = widget.host;
  late final Future<String> url = prepare();
  String? session;
  Future<String> prepare() async {
    final assets = await host.images(widget.plugin, [widget.cover]);
    if (!mounted) {
      await host.release(assets['sessionId']);
    } else {
      session = assets['sessionId'];
    }
    return assets['urls'].first;
  }

  @override
  void dispose() {
    if (session case final id?) host.release(id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 58,
    height: 78,
    child: ClipPath(
      clipper: ShapeBorderClipper(shape: hgShape(8)),
      child: FutureBuilder(
        future: url,
        builder: (_, result) {
          const fallback = Center(child: Icon(LucideIcons.film));
          return result.hasData
              ? HGCoverImage(
                  url: result.data!,
                  placeholder: fallback,
                  cacheWidth: 320,
                )
              : fallback;
        },
      ),
    ),
  );
}

class _PluginEntry extends StatelessWidget {
  const _PluginEntry({required this.count, required this.onTap});
  final int? count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return HGPress(
      radius: HGRadius.card,
      haptic: true,
      fill: HGSurface.card(context),
      border: dark
          ? BorderSide(color: HGSurface.outline(context), width: .5)
          : null,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: scheme.primaryContainer,
              shape: hgShape(10),
            ),
            child: Icon(
              LucideIcons.puzzle,
              size: 18,
              color: scheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: label('插件管理', 15, bold: true)),
          if (count != null)
            label('已启用 $count 个', 13, color: scheme.onSurfaceVariant),
          const SizedBox(width: 4),
          Icon(
            LucideIcons.chevronRight,
            size: 16,
            color: scheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}
