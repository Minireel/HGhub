import 'package:flutter/material.dart';
import 'package:hpp_flutter/hpp_flutter.dart';

import '../../playback/session.dart';

class SourceSearch extends StatefulWidget {
  const SourceSearch({
    super.key,
    required this.hpp,
    required this.plugin,
    required this.play,
  });
  final Hpp hpp;
  final Plugin plugin;
  final ValueChanged<PlaybackSession> play;
  @override
  State<SourceSearch> createState() => _SearchState();
}

class _SearchState extends State<SourceSearch> {
  final input = TextEditingController();
  final items = <String, Json>{};
  final covers = <String, String>{};
  final sessions = <String>[];
  final used = <String>{};
  String? request, cursor, error;
  String query = '';
  Hpp get hpp => widget.hpp;
  void reset() {
    if (request case final id?) hpp.cancel(id);
    request = null;
    for (final s in sessions) {
      hpp.release(s);
    }
    sessions.clear();
    used.clear();
    items.clear();
    covers.clear();
    cursor = null;
    error = null;
  }

  @override
  void dispose() {
    input.dispose();
    reset();
    super.dispose();
  }

  Future<void> search([String? value]) async {
    if (value != null) {
      reset();
      query = value.trim();
    }
    if (query.isEmpty) {
      setState(() {});
      return;
    }
    final h = hpp;
    final id = h.requestId();
    final source = widget.plugin.id;
    setState(() {
      request = id;
      error = null;
    });
    try {
      final result = await h.search(source, query, id, cursor: cursor);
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
      setState(() {});
      if (fresh.isNotEmpty) {
        final assets = await h.images(source, [
          for (final i in fresh) i['cover'],
        ]);
        if (request != id) {
          await h.release(assets['sessionId']);
          return;
        }
        sessions.add(assets['sessionId']);
        for (final (n, i) in fresh.indexed) {
          covers[i['id']] = assets['urls'][n];
        }
      }
    } catch (e) {
      if (request == id) error = e.toString();
    } finally {
      if (request == id) setState(() => request = null);
    }
  }

  Future<void> select(Json item) async {
    final session = await showDialog<PlaybackSession>(
      context: context,
      builder: (_) => _Episodes(hpp: hpp, plugin: widget.plugin, item: item),
    );
    if (session == null) return;
    if (mounted) {
      widget.play(session);
    } else {
      await session.close();
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(22),
        child: TextField(
          controller: input,
          autofocus: true,
          onSubmitted: search,
          onChanged: (v) {
            if (v.isEmpty) search('');
          },
          decoration: InputDecoration(
            hintText: '搜索 ${widget.plugin.name}',
            prefixIcon: const Icon(Icons.search),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
            suffixIcon: IconButton(
              tooltip: '搜索影片',
              icon: const Icon(Icons.arrow_forward),
              onPressed: () => search(input.text),
            ),
          ),
        ),
      ),
      if (request != null) const LinearProgressIndicator(),
      if (error != null)
        TextButton(onPressed: () => search(), child: Text('$error  ·  重试')),
      Expanded(
        child: items.isEmpty
            ? Center(
                child: Text(
                  query.isEmpty
                      ? '输入片名，按回车搜索'
                      : request == null && error == null
                      ? '没有搜索结果'
                      : '',
                ),
              )
            : LayoutBuilder(
                builder: (_, bounds) {
                  final results = items.values.toList();
                  return GridView.builder(
                    padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: bounds.maxWidth >= 890 ? 4 : 3,
                      mainAxisSpacing: 18,
                      crossAxisSpacing: 16,
                      childAspectRatio: .69,
                    ),
                    itemCount: results.length + (cursor == null ? 0 : 1),
                    itemBuilder: (_, i) {
                      if (i == results.length) {
                        return Center(
                          child: TextButton(
                            onPressed: request == null ? () => search() : null,
                            child: const Text('加载更多'),
                          ),
                        );
                      }
                      final item = results[i];
                      final url = covers[item['id']];
                      const fallback = Center(
                        child: Icon(Icons.movie_outlined, size: 42),
                      );
                      return InkWell(
                        onTap: () => select(item),
                        borderRadius: BorderRadius.circular(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: ColoredBox(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .surfaceContainer,
                                  child: url == null
                                      ? fallback
                                      : Image.network(
                                          url,
                                          fit: BoxFit.cover,
                                          cacheWidth: 450,
                                          errorBuilder: (_, _, _) => fallback,
                                        ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              item['title'],
                              style: Theme.of(context).textTheme.titleMedium,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              [
                                widget.plugin.name,
                                if (item['year'] != null) item['year'],
                                if (item['badge'] != null) item['badge'],
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
      ),
    ],
  );
}

class _Episodes extends StatefulWidget {
  const _Episodes({
    required this.hpp,
    required this.plugin,
    required this.item,
  });
  final Hpp hpp;
  final Plugin plugin;
  final Json item;
  @override
  State<_Episodes> createState() => _EpisodesState();
}

class _EpisodesState extends State<_Episodes> {
  String? request, error;
  Json? detail, choices;
  int index = 0;
  Json? selected;
  final used = <(int, String)>{};
  Hpp get hpp => widget.hpp;
  String get source => widget.plugin.id;
  List<Json> get lists => (detail!['playlists'] as List).cast<Json>();
  Json get playlist => lists[index];
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    if (request case final id?) hpp.cancel(id);
    request = null;
    super.dispose();
  }

  Future<void> load({Json? episode, int? stream, String? resolver}) async {
    if (request != null) return;
    final h = hpp;
    final id = h.requestId();
    setState(() {
      request = id;
      error = null;
      selected = episode;
    });
    try {
      if (detail == null) {
        detail = await h.detail(source, widget.item['id'], id);
      } else if (episode == null) {
        final String cursor = playlist['next'];
        final page = await h.episodes(
          source,
          detail!['id'],
          playlist['id'],
          cursor,
          id,
        );
        if (request != id) return;
        used.add((index, cursor));
        final List rows = playlist['episodes'];
        final ids = rows.map((e) => e['id']).toSet();
        rows.addAll((page['items'] as List).where((e) => ids.add(e['id'])));
        playlist['next'] = used.contains((index, page['next']))
            ? null
            : page['next'];
      } else {
        final key = EpisodeKey(
          source,
          detail!['id'],
          playlist['id'],
          episode['id'],
        );
        final prior = await h.progress(key);
        if (request != id) return;
        final media = await h.prepare(
          key,
          id,
          stream: stream,
          resolver: resolver,
          host: choices?['resolverRoute']?['host'],
        );
        if (request != id || !mounted) {
          await h.release(media['sessionId']);
          return;
        }
        final label = episode['label'] ?? episode['index'];
        final session = PlaybackSession(
          h,
          key,
          detail!,
          media,
          prior,
          '${detail!['title']} · $label',
        );
        request = null;
        Navigator.pop(context, session);
      }
    } catch (e) {
      error = e.toString();
      choices = e is PluginFailure ? e.fields['playbackChoices'] : null;
    } finally {
      if (request == id) setState(() => request = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = request != null;
    final rows = detail == null
        ? <Json>[]
        : (playlist['episodes'] as List).cast<Json>();
    final seasons = <int?, List<Json>>{};
    for (final e in rows) {
      (seasons[e['season']] ??= []).add(e);
    }
    return AlertDialog(
      title: Text(
        widget.item['title'],
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy) const LinearProgressIndicator(),
              if (error != null) ...[
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                if (detail == null)
                  TextButton(onPressed: () => load(), child: const Text('重试')),
                if (selected != null)
                  Wrap(
                    children: [
                      for (final r
                          in choices?['resolverRoute']?['resolvers'] ?? [])
                        TextButton(
                          onPressed: busy
                              ? null
                              : () =>
                                    load(episode: selected, resolver: r['id']),
                          child: Text(r['name']),
                        ),
                      for (final s in choices?['source']?['streams'] ?? [])
                        TextButton(
                          onPressed: busy
                              ? null
                              : () =>
                                    load(episode: selected, stream: s['index']),
                          child: Text(s['label'] ?? '流 ${s['index'] + 1}'),
                        ),
                    ],
                  ),
              ],
              if (detail != null) ...[
                if (detail!['description'] case final String text)
                  Text(text, maxLines: 4, overflow: TextOverflow.ellipsis),
                if (lists.length > 1)
                  DropdownButton<int>(
                    isExpanded: true,
                    value: index,
                    items: [
                      for (final (i, p) in lists.indexed)
                        DropdownMenuItem(
                          value: i,
                          child: Text(p['label'] ?? '播放列表 ${i + 1}'),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (v) => setState(() {
                            index = v!;
                            error = null;
                            choices = null;
                          }),
                  ),
                for (final group in seasons.entries) ...[
                  if (group.key != null) Text('第 ${group.key} 季'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final e in group.value)
                        Tooltip(
                          message: e['lockReason'] ?? e['title'] ?? '',
                          child: OutlinedButton(
                            onPressed: busy || e['locked'] == true
                                ? null
                                : () {
                                    choices = null;
                                    load(episode: e);
                                  },
                            child: Text('${e['label'] ?? e['index']}'),
                          ),
                        ),
                    ],
                  ),
                ],
                if (playlist['next'] != null &&
                    widget.plugin.supports('media.listEpisodes'))
                  TextButton(
                    onPressed: busy ? null : () => load(),
                    child: const Text('加载更多分集'),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('返回'),
        ),
      ],
    );
  }
}
