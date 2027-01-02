part of 'search.dart';

typedef _Filters = Map<String, List<String>>;

class _SearchExtras {
  _SearchExtras(this.host, this.plugins, this.changed);
  final Hpp host;
  final List<Plugin> plugins;
  final VoidCallback changed;
  final trending = <String, List<String>>{};
  List<String> suggestions = [];
  List<Json> groups = [];
  final pending = <String, String>{};
  final errors = <String, String>{};
  Timer? _timer;

  Plugin? get single => plugins.singleOrNull;

  void start() {
    for (final p in plugins) {
      if (p.supports('search.trending') && !trending.containsKey(p.id)) {
        loadTrends(p);
      }
    }
    if (single?.supports('search.getFilters') == true && groups.isEmpty) {
      loadFilters();
    }
  }

  void cancel() {
    stopSuggestions();
    for (final id in pending.values) {
      host.cancel(id);
    }
    pending.clear();
  }

  void stopSuggestions() {
    _timer?.cancel();
    if (pending.remove('suggest') case final id?) host.cancel(id);
    suggestions = [];
    errors.remove('suggest');
  }

  void suggest(String term) {
    stopSuggestions();
    final p = single;
    if (term.isEmpty || p == null || !p.supports('search.suggest')) return;
    _timer = Timer(const Duration(milliseconds: 300), () {
      _read(
        'suggest',
        (id) => host.searchSuggestions(p.id, term, id),
        (words) => suggestions = _words(words),
      );
    });
  }

  List<String> _words(List<String> words) =>
      words.map((s) => s.trim()).where((s) => s.isNotEmpty).toSet().toList();

  void loadTrends(Plugin p) => _read(
    'trending/${p.id}',
    (id) => host.searchTrending(p.id, id),
    (words) => trending[p.id] = _words(words),
  );

  void loadFilters() => _read(
    'filters',
    (id) => host.searchFilters(single!.id, id),
    (filters) => groups = filters
        .where((f) => (f['options'] as List).isNotEmpty)
        .toList(),
  );

  Future<void> _read<T>(
    String slot,
    Future<T> Function(String) read,
    ValueChanged<T> apply,
  ) async {
    if (pending.containsKey(slot)) return;
    final id = pending[slot] = host.requestId();
    errors.remove(slot);
    try {
      final value = await read(id);
      if (pending[slot] == id) apply(value);
    } on PluginFailure catch (e) {
      if (pending[slot] == id && e.code != 'CANCELLED') {
        errors[slot] = e.toString();
      }
    } finally {
      if (pending[slot] == id) {
        pending.remove(slot);
        changed();
      }
    }
  }
}

Future<_Filters?> _chooseFilters(
  BuildContext context,
  List<Json> groups,
  _Filters values,
) {
  final draft = {...values};
  return showHGDialog<_Filters>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, update) {
        Widget group(Json group) {
          final String id = group['id'];
          final chosen = draft[id] ?? const <String>[];
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  group['label'],
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('全部'),
                      selected: chosen.isEmpty,
                      onSelected: (_) => update(() => draft.remove(id)),
                    ),
                    for (final option in group['options'])
                      FilterChip(
                        label: Text(
                          option['label'],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        selected: chosen.contains(option['id']),
                        onSelected: (select) => update(() {
                          final String value = option['id'];
                          final next = group['multiple'] == true
                              ? [...chosen]
                              : <String>[];
                          if (select) {
                            next.add(value);
                          } else {
                            next.remove(value);
                          }
                          if (next.isEmpty) {
                            draft.remove(id);
                          } else {
                            draft[id] = next;
                          }
                        }),
                      ),
                  ],
                ),
              ],
            ),
          );
        }

        return HGDialog(
          width: 560,
          title: const Text('搜索筛选'),
          content: ListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: groups.length,
            itemBuilder: (_, i) => group(groups[i]),
          ),
          actions: [
            TextButton(
              onPressed: draft.isEmpty ? null : () => update(draft.clear),
              child: const Text('重置'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, draft),
              child: const Text('应用'),
            ),
          ],
        );
      },
    ),
  );
}
