import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hpp_flutter/hpp_flutter.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../playback/session.dart';
import '../../preferences.dart';
import '../../overlays.dart';
import 'media_results.dart';
import 'search.dart';

class Catalog extends StatefulWidget {
  const Catalog({
    super.key,
    required this.host,
    required this.plugin,
    required this.play,
  });
  final Hpp host;
  final Plugin plugin;
  final ValueChanged<PlaybackSession> play;
  @override
  State<Catalog> createState() => CatalogState();
}

class CatalogState extends State<Catalog> {
  final trees = <(String, Object?), List<Json>>{};
  final previews = <String, MediaResults>{};
  final pages = <String, PageController>{};
  final overview = ScrollController();
  final grid = ScrollController();
  bool showAll = false;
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
      if (overview.hasClients) overview.jumpTo(0);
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
    showAll = false;
    cancel();
    parent = category = null;
    for (final r in previews.values) {
      r.close(host);
    }
    previews.clear();
    for (final page in pages.values) {
      page.dispose();
    }
    pages.clear();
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

  MediaResults preview(String key) => previews.putIfAbsent(key, () {
    final result = MediaResults(plugin);
    load(result, key);
    return result;
  });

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
      foregroundColor: selected ? Theme.of(context).colorScheme.surface : ink,
      backgroundColor: selected ? ink : ink.withValues(alpha: .055),
      minimumSize: const Size(0, 34),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
    ),
    onPressed: tap,
    child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
  );

  Widget choices(String label, List<Widget> items) => Padding(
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
              style: TextStyle(color: ink.withValues(alpha: .62), fontSize: 13),
            ),
          ),
        ),
        Expanded(child: Wrap(spacing: 6, runSpacing: 6, children: items)),
      ],
    ),
  );

  List<Widget> controls() {
    final children = (parent!['children'] as List?)?.cast<Json>() ?? [];
    final sorts = (options?['sorts'] as List?)?.cast<Json>() ?? [];
    return [
      if (children.isNotEmpty)
        choices('分类', [
          for (final child in [parent!, ...children])
            pill(
              child == parent ? '全部' : child['label'],
              child == category,
              () => open(parent!, child),
            ),
        ]),
      if (request != null) const LinearProgressIndicator(),
      if (error != null) retry(error!, () => open(parent!, category!)),
      for (final f in options?['filters'] ?? [])
        choices(f['label'], [
          pill(
            '全部',
            !filters.containsKey(f['id']),
            () => setState(() {
              filters.remove(f['id']);
              refresh();
            }),
          ),
          for (final o in f['options'])
            pill(
              o['label'],
              filters[f['id']]?.contains(o['id']) == true,
              () => setState(() {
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
            () => setState(() {
              sort = null;
              refresh();
            }),
          ),
          for (final o in sorts)
            pill(
              o['label'],
              sort == o['id'],
              () => setState(() {
                sort = o['id'];
                refresh();
              }),
            ),
        ]),
      const SizedBox(height: 10),
    ];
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
  );

  Widget section(Json group, double width, double height, int count) {
    final String key = group['id'];
    final r = preview(key);
    final rows = r.items.values.toList();
    final page = pages.putIfAbsent(key, PageController.new);
    final pageCount = (rows.length / count).ceil();
    void go(int index) {
      final duration = hgMotion(context, 220);
      if (duration == Duration.zero) {
        page.jumpToPage(index);
      } else {
        page.animateToPage(
          index,
          duration: duration,
          curve: Curves.easeOutCubic,
        );
      }
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: ink,
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: () => open(group, group),
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(LucideIcons.chevronRight, size: 16),
                  label: Text(
                    group['label'],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
            if (rows.length > count) ...[
              IconButton(
                tooltip: '上一页',
                onPressed: r.start == 0 ? null : () => go(r.start - 1),
                icon: const Icon(LucideIcons.chevronLeft, size: 18),
              ),
              IconButton(
                tooltip: '下一页',
                onPressed: r.start + 1 >= pageCount
                    ? null
                    : () => go(r.start + 1),
                icon: const Icon(LucideIcons.chevronRight, size: 18),
              ),
            ],
            TextButton(
              style: TextButton.styleFrom(foregroundColor: ink),
              onPressed: () => open(group, group),
              child: const Text('全部'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: height,
          child: rows.isEmpty
              ? status(r, key)
              : PageView.builder(
                  key: PageStorageKey((identity, key)),
                  controller: page,
                  itemCount: pageCount,
                  onPageChanged: (i) => setState(() => r.start = i),
                  itemBuilder: (_, index) => Row(
                    spacing: 16,
                    children: [
                      for (final item in rows.skip(index * count).take(count))
                        SizedBox(width: width, child: poster(r, item)),
                      if (index == pageCount - 1 &&
                          rows.length % count != 0 &&
                          r.cursor != null)
                        SizedBox(
                          width: width,
                          child: TextButton(
                            onPressed: () => open(group, group),
                            child: const Text('查看更多'),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget fullGrid(int count, double height) {
    final r = current;
    final rows = r.items.values.toList();
    return CustomScrollView(
      controller: grid,
      slivers: [
        SliverList.list(children: controls()),
        SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: count,
            mainAxisExtent: height,
            crossAxisSpacing: 16,
            mainAxisSpacing: 18,
          ),
          itemCount: rows.length,
          itemBuilder: (_, i) => poster(r, rows[i]),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 22),
            child: status(r, category!['id']),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (categories == null) {
      return Center(
        child: error == null
            ? const CircularProgressIndicator()
            : retry(
                error!,
                () => setState(() {
                  error = null;
                  readTree();
                }),
              ),
      );
    }
    if (categories!.isEmpty) return const Center(child: Text('该来源暂无分类'));
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (parent != null)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: ink),
                  onPressed: back,
                  icon: const Icon(LucideIcons.arrowLeft, size: 17),
                  label: const Text('全部分类'),
                ),
              Expanded(
                child: Text(
                  parent?['label'] ?? plugin.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final count = preferences.columns > 0
                    ? preferences.columns
                    : ((box.maxWidth + 16) / 164).round().clamp(3, 12);
                final width = math.min(220.0, (box.maxWidth + 16) / count - 16);
                final height = (width - 10) * 1.4 + 48;
                return Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: (width + 16) * count - 16,
                    child: Stack(
                      children: [
                        Offstage(
                          offstage: parent != null,
                          child: CustomScrollView(
                            controller: overview,
                            slivers: [
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: Wrap(
                                    spacing: 7,
                                    runSpacing: 7,
                                    children: [
                                      for (final group in categories!.take(
                                        showAll ? categories!.length : 10,
                                      ))
                                        pill(
                                          group['label'],
                                          false,
                                          () => open(group, group),
                                        ),
                                      if (categories!.length > 10)
                                        TextButton.icon(
                                          style: TextButton.styleFrom(
                                            foregroundColor: ink,
                                            minimumSize: const Size(0, 34),
                                            tapTargetSize: MaterialTapTargetSize
                                                .shrinkWrap,
                                          ),
                                          onPressed: () => setState(
                                            () => showAll = !showAll,
                                          ),
                                          icon: Icon(
                                            showAll
                                                ? LucideIcons.chevronUp
                                                : LucideIcons.chevronDown,
                                            size: 15,
                                          ),
                                          label: Text(
                                            showAll
                                                ? '收起'
                                                : '全部 ${categories!.length} 个分类',
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              SliverFixedExtentList.builder(
                                itemExtent: height + 80,
                                itemCount: categories!.length,
                                itemBuilder: (_, i) => section(
                                  categories![i],
                                  width,
                                  height,
                                  count,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (parent != null) fullGrid(count, height),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
