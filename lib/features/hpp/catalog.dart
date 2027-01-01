import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hpp_flutter/hpp_flutter.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../browse_scroll.dart';
import '../../playback/session.dart';
import '../../preferences.dart';
import '../../overlays.dart';
import 'catalog_showcase.dart';
import 'media_results.dart';
import 'search.dart';

class Catalog extends StatefulWidget {
  const Catalog({
    super.key,
    required this.host,
    required this.plugin,
    required this.play,
    this.compact = false,
    this.header,
  });
  final Hpp host;
  final Plugin plugin;
  final ValueChanged<PlaybackSession> play;
  final bool compact;
  final Widget? header;
  @override
  State<Catalog> createState() => CatalogState();
}

class CatalogState extends State<Catalog> {
  final trees = <(String, Object?), List<Json>>{};
  final previews = <String, MediaResults>{};
  final overview = ScrollController();
  final grid = ScrollController(keepScrollOffset: false);
  List<Json>? categories;
  Json? parent, category, options;
  final filters = <String, List<String>>{};
  String? sort, request, error;
  MediaResults? filtered;
  Hpp get host => widget.host;
  Plugin get plugin => widget.plugin;
  (String, Object?) get identity => (plugin.id, plugin.data['revision']);

  @override
  void initState() {
    super.initState();
    readTree();
    grid.addListener(more);
  }

  @override
  void didUpdateWidget(Catalog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identity != (oldWidget.plugin.id, oldWidget.plugin.data['revision'])) {
      reset();
      readTree();
    }
  }

  void cancel() {
    if (request case final id?) host.cancel(id);
    request = null;
    error = null;
    filtered?.close(host);
    filtered = null;
    options = null;
    sort = null;
    filters.clear();
  }

  void reset() {
    cancel();
    parent = category = null;
    for (final r in previews.values) {
      r.close(host);
    }
    previews.clear();
  }

  @override
  void dispose() {
    reset();
    overview.dispose();
    grid.dispose();
    super.dispose();
  }

  Future<void> readTree() async {
    categories = trees[identity];
    if (categories != null) return;
    final id = request = host.requestId();
    try {
      final result = await host.categories(plugin.id, id);
      if (request != id) return;
      trees.removeWhere((key, _) => key.$1 == plugin.id);
      categories = trees[identity] = result;
    } catch (e) {
      if (request == id) error = e.toString();
    } finally {
      if (request == id) setState(() => request = null);
    }
  }

  bool back() {
    if (parent == null) return false;
    setState(() {
      cancel();
      parent = category = null;
    });
    // Offstage keeps the old viewport and offset, so Flutter emits no
    // dimension change when the shelf becomes visible again.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || parent != null || !overview.hasClients) return;
      final position = overview.position;
      final source = position.context.notificationContext;
      if (source != null) {
        ScrollMetricsNotification(
          metrics: position.copyWith(),
          context: source,
        ).dispatch(source);
      }
    });
    return true;
  }

  Future<void> open(Json group, Json selected) async {
    setState(() {
      cancel();
      parent = group;
      category = selected;
      refresh();
    });
    if (!plugin.supports('catalog.getFilters')) {
      options = selected;
      return;
    }
    final id = request = host.requestId();
    try {
      final data = await host.catalogFilters(plugin.id, selected['id'], id);
      if (request == id) options = data;
    } catch (e) {
      if (request == id) error = e.toString();
    } finally {
      if (request == id) setState(() => request = null);
    }
  }

  void load(MediaResults result, String key, {bool apply = false}) {
    result.load(
      host,
      (id) => host.catalogPage(
        plugin.id,
        key,
        id,
        cursor: result.cursor,
        sort: apply ? sort : null,
        filters: apply ? Map.of(filters) : const {},
      ),
      () => setState(() {}),
    );
  }

  MediaResults preview(String key) {
    final previous = previews.remove(key);
    if (previous != null) return previews[key] = previous;
    final heroGroups = categories!.take(3).map((group) => group['id']).toSet();
    // Each prepared page owns a Core image session. Keep recent shelves and
    // the carousel, leaving room for playback even with very long trees.
    if (previews.length >= 16) {
      final oldest = previews.keys.firstWhere((id) => !heroGroups.contains(id));
      previews.remove(oldest)!.close(host);
    }
    final result = MediaResults(
      plugin,
      backdropLimit: heroGroups.contains(key) ? 5 : 0,
    );
    load(result, key);
    return previews[key] = result;
  }

  MediaResults get current => filtered ?? preview(category!['id']);

  void refresh() {
    filtered?.close(host);
    filtered = null;
    if (grid.hasClients && grid.offset != 0) {
      grid.removeListener(more);
      grid.jumpTo(0);
      grid.addListener(more);
    }
    if (filters.isNotEmpty || sort != null) {
      filtered = MediaResults(plugin);
      load(filtered!, category!['id'], apply: true);
    }
  }

  void more() {
    if (category == null || grid.position.extentAfter > 300) return;
    final result = current;
    if (result.cursor != null &&
        result.error == null &&
        result.request == null) {
      setState(() => load(result, category!['id'], apply: true));
    }
  }

  Color get ink => Theme.of(context).colorScheme.onSurface;
  Widget pill(String title, bool selected, VoidCallback tap) => TextButton(
    style: TextButton.styleFrom(
      foregroundColor: selected ? Theme.of(context).colorScheme.onPrimary : ink,
      backgroundColor: selected
          ? Theme.of(context).colorScheme.primary
          : ink.withValues(alpha: .055),
      shape: widget.compact
          ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))
          : null,
      textStyle: widget.compact
          ? const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)
          : null,
      minimumSize: const Size(0, 34),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: EdgeInsets.symmetric(
        horizontal: widget.compact ? 12 : 15,
        vertical: 8,
      ),
    ),
    onPressed: tap,
    child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
  );

  Widget choices(String label, List<Widget> items) => widget.compact
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 10),
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Wrap(spacing: 7, runSpacing: 8, children: items),
          ],
        )
      : Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 74,
                child: Padding(
                  padding: const EdgeInsets.only(top: 7, right: 8),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: ink.withValues(alpha: .62),
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
              Expanded(child: Wrap(spacing: 6, runSpacing: 6, children: items)),
            ],
          ),
        );

  List<Widget> controls({StateSetter? updateSheet}) {
    void change(VoidCallback apply) {
      setState(apply);
      updateSheet?.call(() {});
    }

    final children = (parent!['children'] as List?)?.cast<Json>() ?? [];
    final sorts = (options?['sorts'] as List?)?.cast<Json>() ?? [];
    return [
      if (!widget.compact && children.isNotEmpty)
        choices('分类', [
          for (final child in [parent!, ...children])
            pill(
              child == parent ? '全部' : child['label'],
              child == category,
              () => open(parent!, child),
            ),
        ]),
      if (!widget.compact && request != null) const LinearProgressIndicator(),
      if (!widget.compact && error != null)
        retry(error!, () => open(parent!, category!)),
      for (final f in options?['filters'] ?? [])
        choices(f['label'], [
          pill(
            '全部',
            !filters.containsKey(f['id']),
            () => change(() {
              filters.remove(f['id']);
              refresh();
            }),
          ),
          for (final o in f['options'])
            pill(
              o['label'],
              filters[f['id']]?.contains(o['id']) == true,
              () => change(() {
                final String key = f['id'], value = o['id'];
                final next = [...?filters[key]];
                if (!next.remove(value)) {
                  if (f['multiple'] != true) next.clear();
                  next.add(value);
                }
                if (next.isEmpty) {
                  filters.remove(key);
                } else {
                  filters[key] = next;
                }
                refresh();
              }),
            ),
        ]),
      if (sorts.isNotEmpty)
        choices('排序', [
          pill(
            '默认',
            sort == null,
            () => change(() {
              sort = null;
              refresh();
            }),
          ),
          for (final o in sorts)
            pill(
              o['label'],
              sort == o['id'],
              () => change(() {
                sort = o['id'];
                refresh();
              }),
            ),
        ]),
      const SizedBox(height: 10),
    ];
  }

  void showFilters([int first = 0]) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => StatefulBuilder(
        builder: (_, update) {
          final sections = controls(updateSheet: update);
          return SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(sheet).height * .78,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 8, 0),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '筛选',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: filters.isEmpty && sort == null
                              ? null
                              : () {
                                  setState(() {
                                    filters.clear();
                                    sort = null;
                                    refresh();
                                  });
                                  update(() {});
                                },
                          child: const Text('重置'),
                        ),
                        IconButton(
                          tooltip: '完成',
                          onPressed: () => Navigator.pop(sheet),
                          icon: const Icon(LucideIcons.check),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [sections.removeAt(first), ...sections],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget quickFilters() {
    final children = (parent!['children'] as List?)?.cast<Json>() ?? [];
    final groups = (options?['filters'] as List?)?.cast<Json>() ?? [];
    final sorts = (options?['sorts'] as List?)?.cast<Json>() ?? [];
    final labels = [
      for (final group in groups)
        [
              for (final o in group['options'])
                if (filters[group['id']]?.contains(o['id']) == true) o['label'],
            ].firstOrNull ??
            group['label'],
      if (sorts.isNotEmpty)
        sorts.where((o) => sort == o['id']).firstOrNull?['label'] ?? '排序',
    ];
    return Column(
      children: [
        if (children.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: SingleChildScrollView(
              key: PageStorageKey((identity, parent!['id'], 'children')),
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 6,
                children: [
                  for (final child in [parent!, ...children])
                    if (categories!.length == 1)
                      pill(
                        child == parent ? '全部' : child['label'],
                        child == category,
                        () {
                          if (category != child) open(parent!, child);
                        },
                      )
                    else
                      TextButton(
                        onPressed: () => open(parent!, child),
                        child: Text(
                          child == parent ? '全部' : child['label'],
                          style: TextStyle(
                            color: child == category
                                ? ink
                                : ink.withValues(alpha: .56),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
        if (request != null) const LinearProgressIndicator(),
        if (error != null) retry(error!, () => open(parent!, category!)),
        if (labels.isNotEmpty)
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  key: PageStorageKey((identity, category!['id'], 'filters')),
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final (index, label) in labels.indexed)
                        TextButton(
                          onPressed: () => showFilters(index),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 7),
                            minimumSize: const Size(0, 42),
                          ),
                          child: Row(
                            children: [
                              Text(
                                label,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: ink.withValues(alpha: .72),
                                ),
                              ),
                              const Icon(LucideIcons.chevronDown, size: 13),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: '筛选',
                onPressed: showFilters,
                icon: Badge(
                  isLabelVisible: filters.isNotEmpty || sort != null,
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  child: const Icon(LucideIcons.slidersHorizontal, size: 18),
                ),
              ),
            ],
          )
        else
          const SizedBox(height: 10),
      ],
    );
  }

  Widget retry(String text, VoidCallback action) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Flexible(child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis)),
      TextButton.icon(
        onPressed: action,
        icon: const Icon(LucideIcons.rotateCw, size: 16),
        label: const Text('重试'),
      ),
    ],
  );

  Widget status(MediaResults result, String key) {
    void next() => setState(() => load(result, key, apply: filtered == result));
    if (result.request != null) {
      return const Center(
        child: SizedBox.square(
          dimension: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (result.error != null) return retry(result.error!, next);
    if (result.cursor != null) {
      return Center(
        child: TextButton(onPressed: next, child: const Text('加载更多')),
      );
    }
    if (result.items.isEmpty) return const Center(child: Text('暂无内容'));
    return const SizedBox.shrink();
  }

  Widget poster(MediaResults r, Json item) => r.poster(
    context,
    item,
    () => selectMedia(context, host, plugin, item, widget.play),
    compact: widget.compact,
  );

  List<CatalogSlide> get slides {
    final wide = <String, CatalogSlide>{};
    final portraits = <String, CatalogSlide>{};
    for (final group in categories!.take(3)) {
      final result = previews[group['id']];
      if (result == null) continue;
      for (final item in result.items.values) {
        final String id = item['id'];
        final backdrop = result.backdrops[id];
        final cover = result.covers[id];
        final url = backdrop ?? cover;
        if (url == null || wide.containsKey(id)) continue;
        if (backdrop != null) portraits.remove(id);
        final target = backdrop == null ? portraits : wide;
        if (target.length >= 5) continue;
        target[id] = CatalogSlide(
          title: item['title'],
          image: ResizeImage.resizeIfNeeded(
            backdrop == null ? 560 : (widget.compact ? 880 : 1280),
            null,
            NetworkImage(url),
          ),
          fallback: backdrop != null && cover != null
              ? ResizeImage(NetworkImage(cover), width: 400)
              : null,
          open: () => selectMedia(context, host, plugin, item, widget.play),
        );
      }
    }
    return [...wide.values, ...portraits.values].take(5).toList();
  }

  String? caption(Json item) {
    final total = item['totalEpisodes'], aired = item['episodeCount'];
    if (aired is num && aired > 0 && item['status'] == 'ongoing') {
      return '更新至${aired.toInt()}集';
    }
    if (total is num && total > 1) return '全${total.toInt()}集';
    if (aired is num && aired > 1) {
      return item['status'] == 'finished'
          ? '全${aired.toInt()}集'
          : '更新至${aired.toInt()}集';
    }
    if (item['year'] case final num year) return '${year.toInt()}';
    return item['badge'] ?? (item['tags'] as List?)?.firstOrNull;
  }

  Widget section(Json group) {
    final String key = group['id'];
    final result = preview(key);
    final rows = result.items.values.take(20).toList();
    return CatalogShelf(
      key: ValueKey((identity, key)),
      compact: widget.compact,
      title: group['label'],
      open: () => open(group, group),
      length: rows.length,
      empty: status(result, key),
      builder: (_, i) {
        final item = rows[i];
        final url = result.covers[item['id']] ?? result.backdrops[item['id']];
        final placeholder = ColoredBox(
          color: ink.withValues(alpha: .07),
          child: Icon(
            LucideIcons.film,
            size: 26,
            color: ink.withValues(alpha: .34),
          ),
        );
        return CatalogPoster(
          title: item['title'],
          caption: caption(item),
          image: url == null
              ? placeholder
              : Image.network(
                  url,
                  cacheWidth: 400,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => placeholder,
                ),
          open: () => selectMedia(context, host, plugin, item, widget.play),
        );
      },
    );
  }

  Widget fullGrid(int count, double height) {
    final r = current;
    final rows = r.items.values.toList();
    return CustomScrollView(
      key: ValueKey((identity, category!['id'])),
      controller: grid,
      slivers: [
        if (widget.compact)
          SliverToBoxAdapter(child: quickFilters())
        else
          SliverList.list(children: controls()),
        SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: count,
            mainAxisExtent: height,
            crossAxisSpacing: widget.compact ? 8 : 16,
            mainAxisSpacing: widget.compact ? 12 : 18,
          ),
          itemCount: rows.length,
          itemBuilder: (_, i) => poster(r, rows[i]),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(
              top: 22,
              bottom:
                  22 +
                  (widget.compact ? MediaQuery.paddingOf(context).bottom : 0.0),
            ),
            child: status(r, category!['id']),
          ),
        ),
      ],
    );
  }

  Widget get heading => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ?widget.header,
      if (!widget.compact)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 14),
          child: Text(
            plugin.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
          ),
        ),
    ],
  );

  Widget browse() => CustomScrollView(
    key: PageStorageKey((identity, 'overview')),
    controller: overview,
    slivers: [
      SliverToBoxAdapter(
        child: CatalogShowcase(
          key: ValueKey(identity),
          header: heading,
          compact: widget.compact,
          slides: slides,
        ),
      ),
      SliverList.builder(
        itemCount: categories!.length,
        itemBuilder: (_, i) => section(categories![i]),
      ),
      SliverToBoxAdapter(
        child: SizedBox(
          height: widget.compact
              ? MediaQuery.paddingOf(context).bottom + 8
              : 28,
        ),
      ),
    ],
  );

  Widget results() => Padding(
    padding: EdgeInsets.fromLTRB(
      widget.compact ? 14 : 24,
      widget.compact ? 2 : 14,
      widget.compact ? 14 : 24,
      0,
    ),
    child: Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: '全部分类',
              onPressed: back,
              icon: const Icon(LucideIcons.arrowLeft, size: 20),
            ),
            Expanded(
              child: Text(
                parent!['label'],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (categories!.length > 1)
              PopupMenuButton<int>(
                tooltip: '切换分类',
                icon: const Icon(LucideIcons.layoutGrid, size: 20),
                popUpAnimationStyle: hgMenuMotion(context),
                onSelected: (i) => open(categories![i], categories![i]),
                itemBuilder: (_) => [
                  for (final (i, group) in categories!.indexed)
                    hgMenuItem(i, group['label'], selected: group == parent),
                ],
              ),
          ],
        ),
        if (!widget.compact) const SizedBox(height: 12),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final compact = widget.compact;
              final gap = compact ? 8.0 : 16.0;
              final count = preferences.columns > 0
                  ? preferences.columns
                  : compact
                  ? (box.maxWidth / 115).floor().clamp(3, 12)
                  : ((box.maxWidth + gap) / 164).round().clamp(3, 12);
              final width = math.min(220.0, (box.maxWidth + gap) / count - gap);
              return Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: (width + gap) * count - gap,
                  child: fullGrid(
                    count,
                    compact ? width * 1.4 + 30 : (width - 10) * 1.4 + 48,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (categories == null || categories!.isEmpty) {
      return Column(
        children: [
          heading,
          Expanded(
            child: Center(
              child: error != null
                  ? retry(
                      error!,
                      () => setState(() {
                        error = null;
                        readTree();
                      }),
                    )
                  : categories == null
                  ? const CircularProgressIndicator()
                  : const Text('该来源暂无分类'),
            ),
          ),
        ],
      );
    }
    final content = Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: parent != null,
          child: TickerMode(enabled: parent == null, child: browse()),
        ),
        if (parent != null) results(),
      ],
    );
    if (widget.compact) return content;
    return BrowseScroll(page: (identity, category?['id']), child: content);
  }
}
