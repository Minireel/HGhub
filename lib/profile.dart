part of 'main.dart';

class Profile extends StatefulWidget {
  const Profile({
    super.key,
    required this.host,
    required this.rail,
    required this.toggle,
    required this.play,
    required this.playing,
  });
  final Hpp host;
  final double rail;
  final VoidCallback toggle;
  final ValueChanged<PlaybackSession> play;
  final bool playing;
  @override
  State<Profile> createState() => _ProfileState();
}

class _ProfileState extends State<Profile> {
  static const names = ['继续观看', '我的收藏', '观看历史', '偏好设置'];
  static const icons = [
    LucideIcons.play,
    LucideIcons.star,
    LucideIcons.history,
    LucideIcons.slidersHorizontal,
  ];
  int page = 0;
  final pages = <int>[];
  bool back() {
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

  Widget library(Color shade) {
    if (error != null) {
      return Center(
        child: TextButton(onPressed: reload, child: Text('$error · 重试')),
      );
    }
    if (entries == null) {
      return const Center(child: CircularProgressIndicator());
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
    return Column(
      children: [
        Row(
          children: [
            label(names[page], 22, bold: true),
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
                      : rows.where((e) => selected.contains(keyOf(e))).toList(),
                ),
                child: Text(
                  selected.isEmpty ? '清空历史' : '删除所选 (${selected.length})',
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 22),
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
              : ListView.separated(
                  key: PageStorageKey(page),
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (_, i) {
                    final e = rows[i];
                    final Json item = e['item'];
                    final Json? last = e['lastProgress'];
                    final plugin = plugins[e['pluginId']];
                    final available =
                        plugin != null && plugin.supports('media.getDetail');
                    final num duration = last?['durationSec'] ?? 0;
                    final elapsed = Duration(
                      seconds: (last?['positionSec'] ?? 0).floor(),
                    );
                    final at = elapsed.toString().split('.').first;
                    return Material(
                      color: shade,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: available ? () => open(e, plugin) : null,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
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
                                    available
                                        ? LucideIcons.film
                                        : LucideIcons.unplug,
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
                                          last['completed'] == true
                                              ? '已看完'
                                              : '已看至 $at',
                                      ].join('  ·  '),
                                      13,
                                      color: Theme.of(context).hintColor,
                                    ),
                                    if (duration > 0) ...[
                                      const SizedBox(height: 12),
                                      SizedBox(
                                        width: 180,
                                        child: LinearProgressIndicator(
                                          value:
                                              (last!['positionSec'] / duration)
                                                  .clamp(0.0, 1.0),
                                          minHeight: 3,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurface,
                                          backgroundColor: shade,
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
                                ),
                                onPressed: () async {
                                  try {
                                    await widget.host.favorite(
                                      e['pluginId'],
                                      item,
                                      !e['favorite'],
                                    );
                                    if (mounted) await reload();
                                  } catch (ex) {
                                    if (mounted) {
                                      setState(() => error = ex.toString());
                                    }
                                  }
                                },
                              ),
                              if (available)
                                const Icon(LucideIcons.chevronRight, size: 18),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? white : ink;
    final shade = fg.withValues(alpha: .06);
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
              for (final (i, name) in names.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: button(
                    Row(
                      children: [
                        Icon(icons[i], size: 19),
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
                    fill: i == page ? fg.withValues(alpha: .13) : null,
                  ),
                ),
              const Spacer(),
              icon(
                dark ? LucideIcons.moon : LucideIcons.sun,
                widget.toggle,
                '切换主题',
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
            color: dark ? const Color(0xff1c1c1e) : const Color(0xfffcfcfc),
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: page == 3
                ? SettingsPage(host: widget.host, entries: visible)
                : Padding(
                    padding: const EdgeInsets.all(28),
                    child: library(shade),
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
    child: rounded(
      FutureBuilder(
        future: url,
        builder: (_, result) {
          const fallback = Icon(LucideIcons.film);
          return result.hasData
              ? Image.network(
                  result.data!,
                  fit: BoxFit.cover,
                  cacheWidth: 160,
                  errorBuilder: (_, _, _) => fallback,
                )
              : fallback;
        },
      ),
      r: 8,
    ),
  );
}
