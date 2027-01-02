import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hpp_flutter/hpp_flutter.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'catalog_showcase.dart';

({double width, SliverGridDelegateWithFixedCrossAxisCount delegate}) posterGrid(
  double available,
  int columns, {
  required bool compact,
}) {
  final gap = compact ? 8.0 : 16.0;
  final count = columns > 0
      ? columns
      : compact
      ? (available / 115).floor().clamp(3, 12)
      : ((available + gap) / 164).round().clamp(3, 12);
  final width = math.min(220.0, (available + gap) / count - gap);
  return (
    width: (width + gap) * count - gap,
    delegate: SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: count,
      mainAxisExtent: compact ? width * 1.4 + 30 : (width - 10) * 1.4 + 48,
      crossAxisSpacing: gap,
      mainAxisSpacing: compact ? 12 : 18,
    ),
  );
}

class MediaResults {
  MediaResults(
    this.plugin, {
    this.assetField = 'cover',
    this.backdropLimit = 0,
  });
  final int backdropLimit;
  final String? assetField;
  String? failureCode;
  final Plugin plugin;
  final items = <String, Json>{};
  final covers = <String, String>{};
  final backdrops = <String, String>{};
  final sessions = <String>[];
  final used = <String>{};
  String? request, cursor, error;
  int start = 0;
  bool get initialLoading => request != null && items.isEmpty;
  void close(Hpp host) {
    if (request case final id?) host.cancel(id);
    request = null;
    for (final session in sessions) {
      host.release(session);
    }
  }

  Future<void> load(
    Hpp host,
    Future<Json> Function(String) fetch,
    VoidCallback changed, {
    int? advance,
  }) async {
    if (request != null) return;

    final id = host.requestId();
    request = id;
    error = null;
    failureCode = null;
    try {
      final result = await fetch(id);
      if (request != id) return;
      final fresh = <Json>[];
      final wide = <Json>[];
      for (final item in (result['items'] as List).cast<Json>()) {
        if (items.containsKey(item['id'])) continue;
        items[item['id']] = item;
        if (assetField != null && item[assetField] != null) fresh.add(item);
        if (cursor == null &&
            wide.length < backdropLimit &&
            item['backdrop'] != null &&
            item['backdrop'] != item[assetField]) {
          wide.add(item);
        }
      }
      if (cursor != null) used.add(cursor!);
      cursor = result['next'];
      if (used.contains(cursor)) cursor = null;
      if (advance != null && items.length > advance) start = advance;
      changed();
      // assets.prepare accepts at most 200 images per batch. Covers keep priority.
      if (fresh.length + wide.length > 200) {
        wide.length = (200 - fresh.length).clamp(0, wide.length);
      }
      if (fresh.isNotEmpty || wide.isNotEmpty) {
        final assets = await host.images(plugin.id, [
          for (final item in fresh) item[assetField],
          for (final item in wide) item['backdrop'],
        ]);
        if (request != id) {
          await host.release(assets['sessionId']);
          return;
        }
        sessions.add(assets['sessionId']);
        for (final (i, item) in fresh.indexed) {
          covers[item['id']] = assets['urls'][i];
        }
        for (final (i, item) in wide.indexed) {
          backdrops[item['id']] = assets['urls'][fresh.length + i];
        }
      }
    } catch (e) {
      if (request == id) {
        error = e.toString();
        if (e is PluginFailure) failureCode = e.code;
      }
    } finally {
      if (request == id) {
        request = null;
        changed();
      }
    }
  }

  String? _caption(Json item) {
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

  Widget shelfPoster(BuildContext context, Json item, VoidCallback open) {
    final ink = Theme.of(context).colorScheme.onSurface;
    final url = covers[item['id']] ?? backdrops[item['id']];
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
      caption: _caption(item),
      image: url == null
          ? placeholder
          : Image.network(
              url,
              cacheWidth: 400,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => placeholder,
            ),
      open: open,
    );
  }

  Widget poster(
    BuildContext context,
    Json item,
    VoidCallback onTap, {
    bool compact = false,
  }) {
    final ink = Theme.of(context).colorScheme.onSurface;
    final url = covers[item['id']];
    final fallback = ColoredBox(
      color: ink.withValues(alpha: .065),
      child: Center(
        child: Icon(
          LucideIcons.film,
          size: 28,
          color: ink.withValues(alpha: .4),
        ),
      ),
    );
    return Material(
      key: ValueKey((plugin.id, item['id'])),
      color: compact
          ? Colors.transparent
          : ink.withValues(
              alpha: Theme.of(context).brightness == Brightness.dark
                  ? 0.082
                  : 0.055,
            ),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: compact
              ? EdgeInsets.zero
              : const EdgeInsets.fromLTRB(5, 5, 5, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      url == null
                          ? fallback
                          : Image.network(
                              url,
                              fit: BoxFit.cover,
                              cacheWidth: 400,
                              errorBuilder: (_, _, _) => fallback,
                            ),

                      if (item['badge'] case final String badge)
                        Positioned(
                          top: 6,
                          right: 6,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: .72),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              child: Text(
                                badge,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: compact
                    ? const EdgeInsets.fromLTRB(1, 6, 1, 2)
                    : const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                child: Text(
                  item['title'],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
