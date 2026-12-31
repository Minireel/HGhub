import 'package:flutter/material.dart';
import 'package:hpp_flutter/hpp_flutter.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class MediaResults {
  MediaResults(this.plugin);
  final Plugin plugin;
  final items = <String, Json>{};
  final covers = <String, String>{};
  final sessions = <String>[];
  final used = <String>{};
  String? request, cursor, error;
  int start = 0;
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
    try {
      final result = await fetch(id);
      if (request != id) return;
      final fresh = <Json>[];
      for (final item in (result['items'] as List).cast<Json>()) {
        if (items.containsKey(item['id'])) continue;
        items[item['id']] = item;
        if (item['cover'] != null) fresh.add(item);
      }
      if (cursor != null) used.add(cursor!);
      cursor = result['next'];
      if (used.contains(cursor)) cursor = null;
      if (advance != null && items.length > advance) start = advance;
      changed();
      if (fresh.isNotEmpty) {
        final assets = await host.images(plugin.id, [
          for (final item in fresh) item['cover'],
        ]);
        if (request != id) {
          await host.release(assets['sessionId']);
          return;
        }
        sessions.add(assets['sessionId']);
        for (final (i, item) in fresh.indexed) {
          covers[item['id']] = assets['urls'][i];
        }
      }
    } catch (e) {
      if (request == id) error = e.toString();
    } finally {
      if (request == id) {
        request = null;
        changed();
      }
    }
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
