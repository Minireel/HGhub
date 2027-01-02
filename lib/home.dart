part of 'main.dart';

bool canRecommend(Plugin p) =>
    (preferences.complete || p.meta['mature'] != true) &&
    p.supports('media.resolvePlayback') &&
    (p.supports('feed.list') ||
        p.supports('home.getSections') ||
        p.supports('catalog.list') && p.supports('catalog.getCategories'));

Future<bool?> chooseHomeSources(BuildContext context, List<Plugin> plugins) {
  var mode = preferences.homeMode;
  final ids = plugins.map((p) => p.id).toSet();
  if (mode != '全选') ids.retainAll(preferences.homeIds);
  return showHGDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, update) => HGDialog(
        title: const Text('首页播放片源'),
        content: SizedBox(
          width: 430,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              HGSegments(
                const ['单选', '多选', '全选'],
                mode,
                (s) => update(() {
                  mode = s;
                  if (mode == '单选' && ids.length > 1) ids.clear();
                  if (mode == '全选') ids.addAll(plugins.map((p) => p.id));
                }),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: plugins.isEmpty
                    ? const Text('暂无可播放的片源')
                    : ListView(
                        shrinkWrap: true,
                        children: [
                          for (final p in plugins)
                            CheckboxListTile(
                              title: Text(p.name),
                              value: ids.contains(p.id),
                              onChanged: (v) => update(() {
                                if (mode == '单选') {
                                  ids.clear();
                                } else {
                                  mode = '多选';
                                }
                                if (v!) {
                                  ids.add(p.id);
                                } else {
                                  ids.remove(p.id);
                                }
                              }),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => update(() {
              mode = '多选';
              ids.clear();
            }),
            child: const Text('清空选择'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              preferences.set('home', {'mode': mode, 'ids': ids.toList()});
              Navigator.pop(c, true);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    ),
  );
}

class _Channel {
  _Channel(this.plugin);
  final Plugin plugin;
  final pending = <Json>[];
  final cursors = <String>{};
  final seen = <String>{};
  String? category, cursor, request, error;
  bool done = false;
}

typedef _Work = ({Plugin plugin, Json item});

class HomeFeed extends StatefulWidget {
  const HomeFeed({
    super.key,
    required this.host,
    required this.full,
    required this.onFull,
    required this.manage,
    this.more,
    this.active = true,
    this.initialPlugins,
    this.onSearch,
    this.onClean,
    this.forcedLandscape = false,
    this.onForcedLandscapeChanged,
  });
  final Hpp host;
  final List<Plugin>? initialPlugins;
  final bool full, active, forcedLandscape;
  final VoidCallback onFull, manage;
  final VoidCallback? more;
  final VoidCallback? onSearch;
  final ValueChanged<bool>? onClean;
  final ValueChanged<bool>? onForcedLandscapeChanged;
  @override
  State<HomeFeed> createState() => _HomeFeedState();
}

class _HomeFeedState extends State<HomeFeed> {
  late final Hpp host = widget.host;
  final pages = PageController();
  final channels = <_Channel>[];
  final queue = <_Work>[];
  final cycle = <_Channel>[];
  List<Plugin>? available;
  int index = 0;
  bool started = preferences.autoplay, locked = false;
  String? failure, request;
  PlaybackSession? current;
  DateTime lastWheel = DateTime(2000);
  @override
  void initState() {
    super.initState();
    if (widget.active) load(widget.initialPlugins);
  }

  @override
  void didUpdateWidget(HomeFeed old) {
    super.didUpdateWidget(old);
    if (!old.active &&
        widget.active &&
        (available == null || channels.isEmpty)) {
      load();
    }
  }

  @override
  void dispose() {
    for (final ch in channels) {
      if (ch.request case final id?) host.cancel(id);
    }
    if (request case final id?) host.cancel(id);
    request = null;
    pages.dispose();
    super.dispose();
  }

  Future<void> load([List<Plugin>? initialPlugins]) async {
    setState(() {
      failure = null;
      available = null;
    });
    try {
      final plugins = (initialPlugins ?? await host.list())
          .where(canRecommend)
          .toList();
      if (!mounted) return;
      setState(() {
        available = plugins;
        channels.clear();
        channels.addAll(
          plugins
              .where(
                (p) =>
                    preferences.homeMode == '全选' ||
                    preferences.homeIds.contains(p.id),
              )
              .map(_Channel.new),
        );
        channels.shuffle();
      });
      if (started) fill();
    } catch (e) {
      if (mounted) setState(() => failure = e.toString());
    }
  }

  Future<void> fetch(_Channel ch) async {
    final id = host.requestId();
    ch.request = id;
    final p = ch.plugin;
    try {
      final method = p.supports('feed.list')
          ? 'feed.list'
          : p.supports('home.getSections')
          ? 'home.getSections'
          : 'catalog.list';
      if (method == 'catalog.list' && ch.category == null) {
        final groups = await host.categories(p.id, id);
        if (!mounted) return;
        final options = [
          for (final g in groups)
            if ((g['children'] as List?)?.isNotEmpty == true)
              ...g['children'] as List
            else
              g,
        ]..shuffle();
        if (options.isEmpty) {
          ch.done = true;
          return;
        }
        ch.category = options.first['id'];
      }
      final result = await host.recommendations(
        p.id,
        method,
        id,
        category: ch.category,
        cursor: ch.cursor,
      );
      if (!mounted) return;
      final rows = (result['items'] as List).cast<Json>();
      final items = method == 'home.getSections'
          ? rows.expand((s) => (s['items'] as List).cast<Json>())
          : rows;
      ch.pending.addAll(items.where((item) => ch.seen.add(item['id'])));
      ch.pending.shuffle();
      ch.cursor = result['next'];
      ch.done = ch.cursor == null || !ch.cursors.add(ch.cursor!);
    } catch (e) {
      ch.error = '${p.name} · $e';
    } finally {
      ch.request = null;
      if (mounted) fill();
    }
  }

  void fill() {
    final empty = queue.isEmpty;
    while (queue.length <= index + 1) {
      if (cycle.isEmpty) {
        cycle.addAll(channels.where((c) => c.pending.isNotEmpty));
        if (cycle.isEmpty) break;
        cycle.shuffle();
        if (queue.isNotEmpty &&
            cycle.last.plugin.id == queue.last.plugin.id &&
            cycle.length > 1) {
          cycle.insert(0, cycle.removeLast());
        }
      }
      final ch = cycle.removeLast();
      queue.add((plugin: ch.plugin, item: ch.pending.removeLast()));
    }
    final busy = channels.where((c) => c.request != null).length;
    final ready =
        channels
            .where(
              (c) =>
                  !c.done &&
                  c.request == null &&
                  c.error == null &&
                  c.pending.isEmpty,
            )
            .toList()
          ..shuffle();
    for (final ch in ready.take(4 - busy)) {
      fetch(ch);
    }
    setState(() {});
    if (empty && queue.isNotEmpty) open(0);
  }

  Future<void> open(int i) async {
    if (request case final old?) host.cancel(old);
    final id = host.requestId();
    widget.onClean?.call(false);
    setState(() {
      index = i;
      request = id;
      current = null;
      failure = null;
      locked = false;
    });
    fill();
    final work = queue[i];
    final source = work.plugin.id;
    var item = work.item;
    try {
      String? episode = item['entryEpisodeId'], playlist;
      String title = item['title'];
      if (episode == null) {
        item = await host.detail(source, item['id'], id);
        if (request != id) return;
        for (final list in item['playlists']) {
          final seen = <String>{};
          final rows = list['episodes'] as List;
          while (true) {
            final e = rows.where((e) => e['locked'] != true).firstOrNull;
            if (e != null) {
              episode = e['id'];
              playlist = list['id'];
              title += ' · ${e['label'] ?? e['index']}';
              break;
            }
            final String? next = list['next'];
            if (next == null || !seen.add(next)) break;
            final page = await host.episodes(
              source,
              item['id'],
              list['id'],
              next,
              id,
            );
            if (request != id) return;
            rows.addAll(page['items']);
            list['next'] = page['next'];
          }
          if (episode != null) break;
        }
      }
      if (episode == null) throw StateError('暂无可播放的分集');
      final key = EpisodeKey(source, item['id'], playlist, episode);
      final prior = await host.progress(key);
      if (request != id) return;
      final media = await host.prepare(key, id);
      if (request != id) {
        await host.release(media['sessionId']);
        return;
      }
      setState(
        () => current = PlaybackSession(
          host,
          key,
          item,
          media,
          prior,
          title,
          reportProgress: work.plugin.supports('progress.report'),
        ),
      );
    } catch (e) {
      if (request == id) setState(() => failure = e.toString());
    } finally {
      if (request == id) request = null;
    }
  }

  void turn(int delta) {
    if ((widget.more == null && widget.onSearch == null) ||
        locked ||
        !pages.hasClients ||
        pages.position.isScrollingNotifier.value) {
      return;
    }
    final target = index + delta;
    if (target < 0 || target >= queue.length) return;
    pages.animateToPage(
      target,
      duration: const Duration(milliseconds: 330),
      curve: Curves.easeOutCubic,
    );
  }

  Widget notice(String text, String action, VoidCallback tap) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (text.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(
              widget.onSearch == null ? 120 : 24,
              0,
              widget.onSearch == null ? 120 : 24,
              18,
            ),
            child: Text(
              text,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70),
              textAlign: TextAlign.center,
            ),
          ),
        button(
          label(action, 16, color: ink, bold: true),
          tap,
          pad: 14,
          fill: white,
          radius: 30,
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    final search = widget.onSearch;
    if (search == null) return stage();
    return Stack(
      fit: StackFit.expand,
      children: [
        stage(),
        if (current == null)
          Positioned(
            top: MediaQuery.paddingOf(context).top + 5,
            left: 17,
            right: 10,
            child: Row(
              children: [
                KeyedSubtree(key: Startup.target(context), child: _logo(white)),
                const Spacer(),
                icon(LucideIcons.search, search, '搜索', color: white),
              ],
            ),
          ),
      ],
    );
  }

  Widget stage() {
    const loading = Center(
      child: CircularProgressIndicator(color: white, strokeWidth: 2),
    );
    if (available == null) {
      return failure == null
          ? const HomeSkeleton()
          : notice(failure!, '重试', load);
    }
    if (available!.isEmpty) return notice('还没有可播放的片源', '添加片源', widget.manage);
    if (channels.isEmpty) {
      return notice('尚未选择首页片源', '选择片源', () async {
        if (await chooseHomeSources(context, available!) == true && mounted) {
          load();
        }
      });
    }
    if (!started) {
      return notice('', '开始首页播放', () {
        started = true;
        fill();
      });
    }
    final busy = channels.any((c) => c.request != null);
    final error = channels.map((c) => c.error).nonNulls.firstOrNull;
    void retry() {
      for (final c in channels) {
        c.error = null;
      }
      fill();
    }

    if (queue.isEmpty) {
      return busy
          ? const HomeSkeleton()
          : notice(error ?? '暂无推荐', '重新加载', error == null ? load : retry);
    }
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => turn(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => turn(-1),
      },
      child: Focus(
        autofocus: true,
        child: Stack(
          fit: StackFit.expand,
          children: [
            NotificationListener<ScrollEndNotification>(
              onNotification: (event) {
                if (event.depth == 0 && pages.hasClients) {
                  final page = pages.page!.round();
                  if (index != page) open(page);
                }
                return false;
              },
              child: PageView.builder(
                allowImplicitScrolling: true,
                controller: pages,
                scrollDirection: Axis.vertical,
                physics:
                    (widget.more == null && widget.onSearch == null) ||
                        locked ||
                        (widget.onSearch != null && widget.full)
                    ? const NeverScrollableScrollPhysics()
                    : null,
                scrollBehavior: ScrollConfiguration.of(context).copyWith(
                  scrollbars: false,
                  dragDevices: {
                    PointerDeviceKind.touch,
                    PointerDeviceKind.mouse,
                    PointerDeviceKind.stylus,
                  },
                ),
                itemCount: queue.length,

                itemBuilder: (context, i) {
                  final work = queue[i];
                  if (current case final session? when i == index) {
                    if (widget.onSearch != null) {
                      return EpisodeSlide(
                        enabled: widget.full,
                        child: MobilePlayer(
                          key: ObjectKey(session),
                          index: 0,
                          session: session,
                          source: work.plugin.id == session.key.plugin
                              ? work.plugin
                              : null,
                          onSearch: widget.onSearch,
                          onClean: widget.onClean,
                          onMore: widget.onFull,
                          full: widget.full,
                          forcedLandscape: widget.forcedLandscape,
                          onForcedLandscapeChanged:
                              widget.onForcedLandscapeChanged,
                          nextWork: widget.full ? null : () => turn(1),
                          advance: (s) => setState(() => current = s),
                        ),
                      );
                    }
                    return Player(
                      key: ObjectKey(current),
                      active: widget.active,
                      index: 0,
                      session: current,
                      sourceName: work.plugin.id == session.key.plugin
                          ? work.plugin.name
                          : null,
                      full: widget.full,
                      onFull: widget.onFull,
                      onLock: (v) => setState(() => locked = v),
                      more: widget.more,
                      nextWork: widget.more == null ? null : () => turn(1),
                      advance: (s) => setState(() => current = s),
                    );
                  }
                  return _WorkPreview(
                    key: ObjectKey(work.item),
                    host: host,
                    work: work,
                    child: i != index
                        ? const SizedBox()
                        : failure == null
                        ? loading
                        : notice(failure!, '重试播放', () => open(i)),
                  );
                },
              ),
            ),
            if (widget.onSearch == null)
              Listener(
                behavior: HitTestBehavior.translucent,
                onPointerSignal: (event) {
                  if (event is! PointerScrollEvent ||
                      event.scrollDelta.dy == 0) {
                    return;
                  }
                  GestureBinding.instance.pointerSignalResolver.register(
                    event,
                    (_) {
                      final now = DateTime.now();
                      final elapsed = now.difference(lastWheel);
                      lastWheel = now;
                      if (elapsed.inMilliseconds > 180) {
                        turn(event.scrollDelta.dy.sign.toInt());
                      }
                    },
                  );
                },
              ),
            if (widget.more != null && !locked && !widget.full)
              Positioned(
                right: 24,
                top: 0,
                bottom: 0,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (index > 0)
                        icon(
                          LucideIcons.chevronUp,
                          () => turn(-1),
                          '上一条',
                          color: white,
                        ),
                      const SizedBox(height: 12),
                      if (index + 1 < queue.length)
                        icon(
                          LucideIcons.chevronDown,
                          () => turn(1),
                          '下一条',
                          color: white,
                        )
                      else if (!busy && error != null)
                        icon(
                          LucideIcons.refreshCw,
                          retry,
                          '重试加载 · $error',
                          color: white,
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _WorkPreview extends StatefulWidget {
  const _WorkPreview({
    super.key,
    required this.host,
    required this.work,
    required this.child,
  });
  final Hpp host;
  final _Work work;
  final Widget child;
  @override
  State<_WorkPreview> createState() => _WorkPreviewState();
}

class _WorkPreviewState extends State<_WorkPreview> {
  String? session, url;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final host = widget.host;
    final item = widget.work.item;
    final cover = item['backdrop'] ?? item['cover'];
    if (cover == null) return;
    try {
      final assets = await host.images(widget.work.plugin.id, [cover]);
      if (!mounted) {
        await host.release(assets['sessionId']);
        return;
      }
      session = assets['sessionId'];
      setState(() => url = assets['urls'][0]);
    } on PluginFailure catch (e) {
      debugPrint('封面加载失败 · $e');
    }
  }

  @override
  void dispose() {
    if (session case final id?) widget.host.release(id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (url != null)
        Image.network(
          url!,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => const SizedBox(),
        ),
      const ColoredBox(color: Colors.black54),
      widget.child,
      Positioned(
        left: 44,
        bottom: 58,
        right: 100,
        child: label(widget.work.item['title'], 26, color: white, bold: true),
      ),
    ],
  );
}
