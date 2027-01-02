import '../../overlays.dart';
import '../../ui/ui.dart';
import 'plugin_tools.dart';
import 'plugin_groups.dart';

import 'dart:ui' show ImageFilter;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:hpp_flutter/hpp_flutter.dart';

class PluginCenter extends StatelessWidget {
  const PluginCenter({
    super.key,
    required this.hpp,
    required this.plugins,
    required this.reload,
    required this.reorder,
    required this.rail,
    required this.toggle,
    this.compact = false,
    this.onBack,
    this.onGroupsChanged,
  });
  final Hpp hpp;
  final List<Plugin> plugins;
  final Future<void> Function() reload;
  final ValueChanged<List<Plugin>> reorder;
  final double rail;
  final bool compact;
  final VoidCallback? onBack;
  final Future<void> Function()? onGroupsChanged;
  final VoidCallback toggle;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final colors = theme.colorScheme;
    final accent = colors.primary;
    final contrast = colors.onPrimary;
    final ink = colors.onSurface;
    final shade = ink.withValues(alpha: .065);
    final activeTrack = compact && accent == colors.onSurface
        ? (dark ? const Color(0xffcccac6) : const Color(0xff605e5a))
        : accent;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide.none,
    );
    return Theme(
      data: theme.copyWith(
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape: shape,
            backgroundColor: accent,
            foregroundColor: contrast,
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            shape: shape,
            foregroundColor: accent,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: shade,
          border: border,
          enabledBorder: border,
          focusedBorder: border,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 13,
          ),
        ),
        switchTheme: SwitchThemeData(
          trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
          trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? activeTrack
                : ink.withValues(alpha: .22),
          ),
          thumbColor: WidgetStatePropertyAll(contrast),
        ),
      ),
      child: _Center(this),
    );
  }
}

class _Center extends StatefulWidget {
  const _Center(this.config);
  final PluginCenter config;
  @override
  State<_Center> createState() => _CenterState();
}

class _CenterState extends State<_Center> {
  PluginCenter get config => widget.config;

  final input = TextEditingController();
  final sourceCode = TextEditingController();
  String? request;
  bool busy = false;
  String? message;

  @override
  void dispose() {
    clearCatalog();
    input.dispose();
    sourceCode.dispose();
    if (request case final id?) config.hpp.cancel(id);
    super.dispose();
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await task();
    } catch (e) {
      message = e.toString();
    } finally {
      request = null;
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> selectFiles() async {
    final files = await openFiles(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'HPP',
          extensions: ['js', 'json'],
          uniformTypeIdentifiers: [
            'com.netscape.javascript-source',
            'public.json',
          ],
        ),
      ],
    );
    if (mounted && files.isNotEmpty) {
      await run(() => import(files.map((f) => f.path).toList()));
    }
  }

  List<Json> feeds = [];
  final updates = <String, Json>{};
  Json? catalog;
  String? pluginId, feedId;
  bool subscribed = false;
  String query = '';
  bool searching = false;
  late final Hpp host = config.hpp;
  Json? get feed =>
      feeds.where((s) => s['id'] == feedId).firstOrNull ?? feeds.firstOrNull;

  @override
  void initState() {
    super.initState();
    run(readFeeds);
  }

  Future<void> readFeeds() async {
    final state = await host.updateState();
    feeds = (state['subscriptions'] as List).cast<Json>();
    updates.clear();
    for (final Json row in state['items']) {
      if (const ['available', 'deferred', 'failed'].contains(row['status'])) {
        updates[row['id']] = row;
      }
    }
  }

  void clearCatalog() {
    if (catalog case final data?) host.discard(data['token']);
    catalog = null;
  }

  Future<void> refresh() async {
    clearCatalog();
    if (feed == null) return;
    final result = await host.refreshSubscription(
      feed!['id'],
      request = host.requestId(),
    );
    if (!mounted) {
      await host.discard(result['token']);
      return;
    }
    catalog = result;
  }

  void chooseFeed(String? id) {
    if (busy) return;
    setState(() {
      marked.clear();
      feedId = id;
      query = '';
      subscribed = true;
    });
    run(refresh);
  }

  Future<void> tools(Plugin p, PluginTool tool) async {
    await showHGDialog<void>(
      context: context,
      builder: (_) => PluginTools(host: host, plugin: p, tool: tool),
    );
    if (mounted && tool == PluginTool.endpoints) await run(config.reload);
  }

  Future<void> add() async {
    bool code = false, only = false;
    final action = await showHGDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => HGDialog(
          title: const Text('添加插件或订阅'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                HGSegments(
                  const ['地址', '粘贴代码'],
                  code ? '粘贴代码' : '地址',
                  (tab) => update(() => code = tab == '粘贴代码'),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: code ? sourceCode : input,
                  autofocus: true,
                  minLines: code ? 5 : 1,
                  maxLines: code ? 10 : 1,
                  decoration: InputDecoration(
                    hintText: code ? '粘贴完整插件源码' : '粘贴插件或订阅地址',
                  ),
                  onSubmitted: code
                      ? null
                      : (v) {
                          if (v.trim().isNotEmpty) Navigator.pop(c, 'url');
                        },
                ),
                if (code)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('仅安装，不启用'),
                    value: only,
                    onChanged: (v) => update(() => only = v!),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: () => Navigator.pop(c, 'file'),
              icon: const Icon(LucideIcons.folderOpen, size: 16),
              label: const Text('选择文件'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            ValueListenableBuilder(
              valueListenable: code ? sourceCode : input,
              builder: (_, v, _) => FilledButton(
                onPressed: v.text.trim().isEmpty
                    ? null
                    : () => Navigator.pop(c, code ? 'code' : 'url'),
                child: Text(code ? '安装代码' : '预览'),
              ),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'file') await selectFiles();
    if (action == 'url') await run(() => import([input.text.trim()]));
    if (action == 'code') {
      await run(() async {
        final plugin = await host.importCode(
          sourceCode.text,
          installOnly: only,
        );
        if (!mounted) return;
        sourceCode.clear();
        pluginId = plugin.id;
        subscribed = false;
        query = '';
        message = plugin.data['error']?['message'] ?? '已安装 ${plugin.name}';
        await config.reload();
      });
    }
  }

  Future<void> apply(
    String token,
    List<String> keys, {
    bool only = false,
    bool downgrade = false,
  }) async {
    final results = await host.install(
      token,
      keys,
      request = host.requestId(),
      installOnly: only,
      downgrade: downgrade,
    );
    final failed = results.where((r) => r['error'] != null);
    message = [
      '已安装 ${results.length - failed.length} 项',
      for (final r in failed) "${r['id']} · ${r['error']['message']}",
      for (final r in results)
        if (r['plugin']?['error'] != null)
          "${r['id']} 初始化失败 · ${r['plugin']['error']['message']}",
    ].join('\n');
    if (!mounted) return;
    if (failed.isEmpty) input.clear();
    if (!subscribed && results.isNotEmpty) {
      pluginId = results.first['id'];
    }
    await config.reload();
    await readFeeds();
  }

  Future<void> updatePlugin(Plugin p) async {
    final result = await host.checkUpdate(p.id, request = host.requestId());
    final Json preview = result['preview'];
    if ((preview['items'] as List).isEmpty) {
      await host.discard(preview['token']);
      final status = result['statuses'].first;
      message = status['error']?['message'] ?? '已是最新版本';
      return;
    }
    await confirmImport(preview);
  }

  Future<bool> confirm(String title, String body, String action) async =>
      await showHGDialog<bool>(
        context: context,
        builder: (c) => HGDialog(
          danger: true,
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('返回'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(action),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> removeFeed() async {
    final current = feed!;
    if (!await confirm('取消订阅 ${current['name']}？', '已安装的插件会保留。', '取消订阅') ||
        !mounted) {
      return;
    }
    await host.unsubscribe(current['id']);
    await readFeeds();
    if (mounted) await refresh();
  }

  Future<void> import(List<String> paths) async {
    final preview = await host.preview(paths, request = host.requestId());
    await confirmImport(preview);
  }

  Future<void> confirmImport(Json preview) async {
    final hpp = host;
    final String token = preview['token'];
    try {
      if (!mounted) return;
      final rows = (preview['items'] as List).cast<Json>();
      final selected = {
        for (final r in rows)
          if (r['error'] == null) r['key'] as String,
      };
      bool only = false, downgrade = false;
      final sources = (preview['subscriptions'] as List).cast<Json>();
      final ok = await showHGDialog<String>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, update) => HGDialog(
            width: 564,
            title: Text(preview['name']),
            content: SizedBox(
              width: 520,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final source in sources)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        icon: const Icon(LucideIcons.rss, size: 16),
                        onPressed: () =>
                            Navigator.pop(context, source['location']),
                        label: Text(
                          '保存订阅 · ${source['name']}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final row in rows)
                          CheckboxListTile(
                            title: Text("${row['name']}  ${row['version']}"),
                            subtitle: Text(
                              [
                                if (row['installedVersion'] != null)
                                  "已安装 ${row['installedVersion']}",
                                row['error']?['message'] ?? row['description'],
                              ].join('  '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            value: selected.contains(row['key']),
                            onChanged: row['error'] != null
                                ? null
                                : (v) => update(() {
                                    if (v!) {
                                      selected.add(row['key']);
                                    } else {
                                      selected.remove(row['key']);
                                    }
                                  }),
                          ),
                      ],
                    ),
                  ),
                  CheckboxListTile(
                    title: const Text('仅安装，不启用'),
                    value: only,
                    onChanged: (v) => update(() => only = v!),
                  ),
                  if (rows.any((r) => r['installedVersion'] != null))
                    CheckboxListTile(
                      title: const Text('允许降级覆盖'),
                      value: downgrade,
                      onChanged: (v) => update(() => downgrade = v!),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: selected.isEmpty
                    ? null
                    : () => Navigator.pop(context, "install"),
                child: Text('安装 ${selected.length} 项'),
              ),
            ],
          ),
        ),
      );
      if (!mounted || ok == null) return;
      if (ok != 'install') {
        await host.subscribe(token, ok);
        await readFeeds();
        if (!mounted) return;
        feedId = feeds.firstWhere(
          (s) => s['location'] == Uri.parse(ok).removeFragment().toString(),
        )['id'];
        subscribed = true;
        query = '';
        input.clear();
        clearCatalog();
        catalog = preview;
        return;
      }
      await apply(token, selected.toList(), only: only, downgrade: downgrade);
      if (mounted && subscribed) await refresh();
    } finally {
      if (!identical(catalog, preview)) await hpp.discard(token);
    }
  }

  Future<void> settings(Plugin p) async {
    final values = await config.hpp.settings(p.id);
    if (!mounted) return;
    final changes = <String, Object>{};
    final form = GlobalKey<FormState>();
    final ok = await showHGDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => HGDialog(
          title: Text(p.name),
          content: SizedBox(
            width: 450,
            child: SingleChildScrollView(
              child: Form(
                key: form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final field
                        in (p.meta['settings'] as List).cast<Json>())
                      Builder(
                        builder: (_) {
                          final String key = field['key'];
                          final value =
                              changes[key] ?? values[key] ?? field['default'];
                          final String label = field['label'];
                          final type = field['type'];
                          if (type == 'switch') {
                            return SwitchListTile(
                              title: Text(label),
                              value: value == true,
                              onChanged: (v) => update(() => changes[key] = v),
                            );
                          }
                          final decoration = InputDecoration(
                            labelText: label,
                            hintText: field['placeholder'],
                            helperText: field['description'],
                            helperMaxLines: 3,
                          );
                          if (type == 'select') {
                            return DropdownButtonFormField<String>(
                              borderRadius: BorderRadius.circular(18),
                              decoration: decoration,
                              initialValue: value,
                              items: [
                                for (final o in field['options'])
                                  DropdownMenuItem<String>(
                                    value: o['value'],
                                    child: Text(o['label']),
                                  ),
                              ],
                              onChanged: (v) => changes[key] = v!,
                            );
                          }
                          return TextFormField(
                            initialValue: value?.toString(),
                            decoration: decoration,
                            obscureText: type == 'password',
                            validator: (v) {
                              if (type != 'number') return null;
                              final n = num.tryParse(v!);
                              if (n == null ||
                                  !n.isFinite ||
                                  field['min'] != null && n < field['min'] ||
                                  field['max'] != null && n > field['max']) {
                                return '请输入范围内的数字';
                              }
                              return null;
                            },
                            onSaved: (v) {
                              final val = type == 'number' ? num.parse(v!) : v!;
                              if (val != value &&
                                  (value != null || v.isNotEmpty)) {
                                changes[key] = val;
                              }
                            },
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                if (form.currentState!.validate()) {
                  form.currentState!.save();
                  Navigator.pop(context, true);
                }
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      for (final e in changes.entries) {
        if (e.value != values[e.key]) {
          await config.hpp.set(p.id, e.key, e.value);
        }
      }
    }
  }

  Color get ink => Theme.of(context).colorScheme.primary;
  Color get muted =>
      Theme.of(context).colorScheme.onSurface.withValues(alpha: .60);
  Color get wash => ink.withValues(alpha: .06);
  BorderRadius get radius => BorderRadius.circular(10);
  Widget title(String text, [double size = 16]) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(fontSize: size, fontWeight: FontWeight.w600),
  );
  Widget note(String text) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(color: muted, fontSize: 12),
  );
  Widget mark(String name, {double size = 34, bool rss = false}) => HGSourceMark(
    name,
    size: size,
    rss: rss,
    tonal: config.compact,
  );
  Widget item(
    String name,
    String sub,
    bool active,
    VoidCallback tap, {
    bool rss = false,
    Widget? trailing,
    Widget? leading,
    VoidCallback? hold,
  }) => Padding(
    padding: EdgeInsets.only(bottom: config.compact ? 7 : 4),
    child: Material(
      color: active ? ink.withValues(alpha: .13) : Colors.transparent,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: busy ? null : tap,
        onLongPress: busy ? null : hold,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: config.compact ? 2 : 9,
            vertical: 8,
          ),
          child: Row(
            children: [
              ?leading,
              mark(name, rss: rss, size: config.compact ? 38 : 34),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [title(name, config.compact ? 15 : 14), note(sub)],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    ),
  );
  void switchTab(bool sub) {
    if (sub == subscribed) return;
    searching = false;
    if (sub) {
      chooseFeed(feedId);
    } else {
      clearCatalog();
      setState(() {
        subscribed = false;
        message = null;
        query = '';
      });
    }
  }

  Widget tabs() {
    final installedLabel = '已安装  ${config.plugins.length}';
    final subscribedLabel = '订阅  ${feeds.length}';
    if (config.compact) {
      return Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 10),
        child: HGSegments(
          [installedLabel, subscribedLabel],
          subscribed ? subscribedLabel : installedLabel,
          busy ? null : (v) => switchTab(v == subscribedLabel),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          height: 42,
          color: wash,
          padding: const EdgeInsets.all(4),
          child: Stack(
            children: [
              AnimatedAlign(
                alignment: subscribed
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                duration: Duration(
                  milliseconds: MediaQuery.disableAnimationsOf(context)
                      ? 0
                      : 190,
                ),
                curve: Curves.easeOutCubic,
                child: FractionallySizedBox(
                  widthFactor: .5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: ink,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final sub in [false, true])
                    Expanded(
                      child: TextButton(
                        onPressed: busy ? null : () => switchTab(sub),
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          foregroundColor: subscribed == sub
                              ? Theme.of(context).colorScheme.onPrimary
                              : ink,
                          disabledForegroundColor: subscribed == sub
                              ? Theme.of(context).colorScheme.onPrimary
                              : ink,
                        ),
                        child: Text(
                          sub
                              ? '订阅  ${feeds.length}'
                              : '已安装  ${config.plugins.length}',
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String status(Plugin p) => switch (p.data['status']) {
    'ready' => '运行中',
    'disabled' => '已停用',
    'outOfGroup' => '未在当前组',
    'unloaded' => '待加载',
    'incompatible' => '不兼容',
    'failed' => '加载失败',
    _ => '初始化中',
  };
  final marked = <String>{};
  void markPlugin(Plugin plugin) {
    setState(() {
      if (!marked.add(plugin.id)) marked.remove(plugin.id);
    });
  }

  Future<void> deleteMarked() async {
    final targets = config.plugins.where((p) => marked.contains(p.id)).toList();
    final names = targets.take(5).map((p) => p.name).join('、');
    if (!await confirm(
          '移除 ${targets.length} 个插件？',
          '$names${targets.length > 5 ? ' 等' : ''}\n将清除这些插件的设置、登录和存储，保留本地片库。',
          '确认移除',
        ) ||
        !mounted) {
      return;
    }
    final failed = <String>[];
    try {
      for (final p in targets) {
        try {
          await host.remove(p.id);
          marked.remove(p.id);
        } on PluginFailure catch (e) {
          failed.add('${p.name} · $e');
        }
      }
      if (failed.isNotEmpty) message = failed.join('\n');
    } finally {
      if (mounted) await config.reload();
    }
  }

  Widget installedGroup(List<Plugin> group, Plugin? current) {
    return ReorderableListView.builder(
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      primary: false,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: group.length,
      onReorderItem: (from, to) {
        group.insert(to, group.removeAt(from));
        config.reorder(group);
      },
      proxyDecorator: (child, index, animation) => Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: radius,
        elevation: 4,
        child: child,
      ),
      itemBuilder: (_, index) {
        final p = group[index];
        final selecting = marked.isNotEmpty;
        final chosen = marked.contains(p.id);
        return KeyedSubtree(
          key: ValueKey(p.id),
          child: item(
            p.name,
            'v${p.meta['version']}',
            selecting ? chosen : p == current,
            () => selecting
                ? markPlugin(p)
                : setState(() {
                    pluginId = p.id;
                    message = null;
                  }),
            hold: () => markPlugin(p),
            leading: selecting
                ? null
                : ReorderableDragStartListener(
                    index: index,
                    enabled: !busy,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.grab,
                      child: Container(
                        color: Colors.transparent,
                        width: 23,
                        height: 34,
                        alignment: Alignment.centerLeft,
                        child: Icon(
                          LucideIcons.gripVertical,
                          size: 16,
                          color: config.compact
                              ? ink.withValues(alpha: .38)
                              : muted,
                        ),
                      ),
                    ),
                  ),
            trailing: selecting
                ? Icon(
                    chosen ? LucideIcons.squareCheck : LucideIcons.square,
                    size: 17,
                  )
                : config.compact && p.data['error'] == null
                ? Transform.scale(
                    scale: .84,
                    child: Switch(
                      value: p.enabled,
                      onChanged: busy ? null : (value) => setEnabled(p, value),
                    ),
                  )
                : Tooltip(
                    message: status(p),
                    child: Icon(
                      p.data['error'] != null
                          ? LucideIcons.circleAlert
                          : p.enabled
                          ? LucideIcons.circleCheck
                          : LucideIcons.circle,
                      size: 15,
                      color: p.enabled ? ink : muted,
                    ),
                  ),
          ),
        );
      },
    );
  }

  Widget rail(Plugin? current) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      tabs(),
      if (!config.compact) const SizedBox(height: 14),
      if (!subscribed &&
          config.plugins.isNotEmpty &&
          (!config.compact || searching))
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextFormField(
            initialValue: query,
            autofocus: config.compact,
            style: config.compact ? const TextStyle(fontSize: 14) : null,
            onChanged: (v) => setState(() => query = v),
            decoration: const InputDecoration(
              hintText: '搜索插件',
              prefixIcon: Icon(LucideIcons.search, size: 15),
              isDense: true,
            ),
          ),
        ),
      Expanded(
        child: ListView(
          key: ValueKey(subscribed),
          padding: config.compact ? null : EdgeInsets.zero,
          children: [
            if (subscribed) ...[
              for (final s in feeds)
                item(
                  s['name'],
                  Uri.parse(s['location']).host,
                  !config.compact && s == feed,
                  () => chooseFeed(s['id']),
                  rss: true,
                ),
            ] else ...[
              for (final kind in ['source', 'resolver'])
                if (matches.any((p) => p.meta['kind'] == kind)) ...[
                  if (!config.compact ||
                      matches.any((p) => p.meta["kind"] != "source"))
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                      child: note(kind == 'source' ? '数据源' : '解析器'),
                    ),
                  installedGroup(
                    matches.where((p) => p.meta["kind"] == kind).toList(),
                    current,
                  ),
                ],
            ],
          ],
        ),
      ),
      if (!config.compact)
        IconButton(
          tooltip: Theme.of(context).brightness == Brightness.dark
              ? '切换浅色'
              : '切换深色',
          onPressed: config.toggle,
          icon: Icon(
            Theme.of(context).brightness == Brightness.dark
                ? LucideIcons.sun
                : LucideIcons.moon,
            size: 19,
          ),
        ),
    ],
  );
  Iterable<Plugin> get matches => config.plugins.where(
    (p) =>
        '${p.name} ${p.id}'.toLowerCase().contains(query.trim().toLowerCase()),
  );
  void setEnabled(Plugin plugin, bool enabled) => run(() async {
    await host.enable(plugin.id, enabled);
    await config.reload();
  });
  Widget action(IconData icon, String text, VoidCallback tap) =>
      TextButton.icon(
        style: TextButton.styleFrom(backgroundColor: wash),
        onPressed: busy ? null : tap,
        icon: Icon(icon, size: 16),
        label: Text(text),
      );
  Widget detail(Plugin p) {
    final meta = p.meta;
    final source = p.data['origin']?['manifestName'] ?? p.data['source'];
    final update = updates[p.id];
    final capabilities = {
      for (final method in p.data['methods']) method.split('.').first,
    };
    return ListView(
      key: ValueKey(p.id),
      padding: EdgeInsets.only(
        top: 18,
        bottom:
            18 + (config.compact ? MediaQuery.paddingOf(context).bottom : 0.0),
      ),
      children: [
        Row(
          children: [
            mark(p.name, size: 60),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title(p.name, 23),
                  note(
                    [
                      'v${meta['version']}',
                      if (meta['author'] != '') meta['author'],
                      status(p),
                    ].join('  ·  '),
                  ),
                ],
              ),
            ),
            Switch(
              value: p.enabled,
              onChanged: busy ? null : (value) => setEnabled(p, value),
            ),
          ],
        ),
        if (meta['description'] != '')
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Text(
              meta['description'],
              style: TextStyle(color: muted, height: 1.7),
            ),
          ),
        if (p.data['error'] != null)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: SelectableText(p.data['error']['message']),
          ),
        const SizedBox(height: 22),
        Builder(
          builder: (context) {
            final primaryActions = <Widget>[
              if (p.supports('auth.getMethods') && p.supports('auth.submit'))
                action(
                  LucideIcons.userRound,
                  '插件账号',
                  () => tools(p, PluginTool.auth),
                ),
              if (p.supports('endpoints.list'))
                action(
                  LucideIcons.route,
                  '站点线路',
                  () => tools(p, PluginTool.endpoints),
                ),
              if ((meta['settings'] as List?)?.isNotEmpty == true)
                action(
                  LucideIcons.slidersHorizontal,
                  '插件设置',
                  () => run(() async {
                    await settings(p);
                    if (mounted) await config.reload();
                  }),
                ),
              if (p.supports('ui.getActions') && p.supports('ui.submit'))
                action(
                  LucideIcons.panelsTopLeft,
                  '插件操作',
                  () => tools(p, PluginTool.ui),
                ),
              if (p.data['error'] != null)
                action(
                  LucideIcons.refreshCw,
                  '重新加载',
                  () => run(() async {
                    await host.retry(p.id);
                    await config.reload();
                  }),
                ),
            ];
            Widget maintenanceRow(
              IconData icon,
              String label,
              VoidCallback tap,
            ) => HGPress(
              radius: 0,
              shape: const RoundedRectangleBorder(),
              pressScale: 1,
              onTap: busy ? null : tap,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  Icon(icon, size: 17, color: ink),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Icon(LucideIcons.chevronRight, size: 15, color: muted),
                ],
              ),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (primaryActions.isNotEmpty) ...[
                  Wrap(spacing: 8, runSpacing: 8, children: primaryActions),
                  const SizedBox(height: 16),
                ],
                HGSegmentedGroup(
                  children: [
                    maintenanceRow(
                      LucideIcons.arrowDownToLine,
                      '检查更新',
                      () => run(() => updatePlugin(p)),
                    ),
                    maintenanceRow(
                      LucideIcons.clipboardCheck,
                      '插件自检',
                      () => showHGDialog<void>(
                        context: context,
                        builder: (_) => PluginSelfTest(host: host, plugin: p),
                      ),
                    ),
                    maintenanceRow(
                      LucideIcons.scrollText,
                      '运行日志',
                      () => tools(p, PluginTool.logs),
                    ),
                    if (meta['homepage'] case final String link
                        when link.isNotEmpty)
                      maintenanceRow(
                        LucideIcons.externalLink,
                        '主页',
                        () => run(() => openPluginLink(link)),
                      ),
                    if (p.data['canRestore'] == true)
                      maintenanceRow(
                        LucideIcons.undo2,
                        '恢复上一版',
                        () => run(() async {
                          if (await confirm(
                                '恢复 ${p.name} 的上一版？',
                                '将替换当前插件文件，保留本地数据。',
                                '恢复上一版',
                              ) &&
                              mounted) {
                            await host.restore(p.id);
                            await config.reload();
                            await readFeeds();
                          }
                        }),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
        if (update != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              update['error']?['message'] ?? "可更新至 ${update['version']}",
            ),
            subtitle: update['status'] == 'deferred'
                ? const Text('播放结束后可安装')
                : null,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: busy
                      ? null
                      : () => run(() async {
                          await host.dismissUpdate(p.id);
                          await readFeeds();
                        }),
                  child: const Text('忽略'),
                ),
                if (update['status'] != 'failed')
                  FilledButton(
                    onPressed: busy
                        ? null
                        : () => run(() async {
                            final state = await host.installUpdate(
                              p.id,
                              request = host.requestId(),
                            );
                            if (state['changed'] == true) await config.reload();
                            await readFeeds();
                          }),
                    child: const Text('安装更新'),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 28),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: ShapeDecoration(
            color: HGSurface.card(context),
            shape: hgShape(
              HGRadius.card,
              side: BorderSide(color: HGSurface.outline(context), width: .5),
            ),
          ),
          child: Column(
            children: [
              info('标识', p.id),
              if (meta['protocol'] != null)
                info('协议', "HPP ${meta['protocol']}"),
              if (p.data['endpoint'] case final Json e) info('当前线路', e['url']),
              if ((meta['features'] as List?)?.isNotEmpty == true)
                info('特性', meta['features'].join(' · ')),
              if (source != null) info('来源', source),
              if (capabilities.isNotEmpty)
                info(
                  '能力',
                  capabilities
                      .map(
                        (m) =>
                            const {
                              'search': '搜索',
                              'media': '媒体',
                              'catalog': '分类',
                              'feed': '信息流',
                              'interact': '互动',
                              'library': '云片库',
                              'progress': '进度',
                              'updates': '追更',
                              'auth': '登录',
                              'resolver': '解析',
                              'home': '推荐',
                              'ui': '操作',
                              'endpoints': '线路',
                              'comments': '评论',
                              'live': '直播',
                            }[m] ??
                            m,
                      )
                      .join('   '),
                ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: busy
                ? null
                : () => run(() async {
                    if (await confirm(
                          '移除 ${p.name}？',
                          '会清除插件设置、登录和存储，保留本地片库。',
                          '移除',
                        ) &&
                        mounted) {
                      await host.remove(p.id);
                      await config.reload();
                    }
                  }),
            icon: const Icon(LucideIcons.trash2, size: 15),
            label: const Text('移除插件'),
          ),
        ),
      ],
    );
  }

  Widget info(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 72, child: note(label)),
        Expanded(
          child: SelectableText(value, style: const TextStyle(fontSize: 13)),
        ),
      ],
    ),
  );
  Future<void> installRow(Json row) async {
    final token = catalog!['token'];
    try {
      await apply(token, [row['key']]);
    } finally {
      if (mounted) await refresh();
    }
  }

  bool isOlder(String incoming, String installed) {
    final a = incoming.split('.'), b = installed.split('.');
    for (var i = 0; i < 3; i++) {
      final diff = int.parse(a[i]) - int.parse(b[i]);
      if (diff != 0) return diff < 0;
    }
    return false;
  }

  Widget feedView() {
    final rows = (catalog?['items'] as List?)?.cast<Json>() ?? [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 14),
        Row(
          children: [
            mark('', rss: true, size: 46),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title(catalog?['name'] ?? feed!['name'], 19),
                  note(
                    [
                      Uri.parse(feed!['location']).host,
                      if (catalog != null) '${rows.length} 个插件',
                    ].join('  ·  '),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '刷新订阅',
              onPressed: busy ? null : () => run(refresh),
              icon: const Icon(LucideIcons.refreshCw, size: 17),
            ),
            TextButton(
              onPressed: busy ? null : () => run(removeFeed),
              child: const Text('取消订阅'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Expanded(
          child: ListView.builder(
            key: ValueKey(feed!['id']),
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final row = rows[i];
              final installed = row['installedVersion'];
              final same = installed == row['version'];
              return Container(
                margin: const EdgeInsets.only(bottom: 7),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                decoration: BoxDecoration(color: wash, borderRadius: radius),
                child: Row(
                  children: [
                    mark(row['name']),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          title(row['name'], 15),
                          note(
                            row['error']?['message'] ??
                                [
                                  if (installed != null && !same)
                                    'v$installed →',
                                  'v${row['version']}',
                                  row['description'],
                                ].join('  '),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (row['error'] != null)
                      note('不可用')
                    else if (same)
                      note('已安装')
                    else if (installed != null &&
                        isOlder(row['version'], installed))
                      note('已装更高版本')
                    else
                      FilledButton(
                        onPressed: busy
                            ? null
                            : () => run(() => installRow(row)),
                        child: Text(installed == null ? '安装' : '更新'),
                      ),
                  ],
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
    final current =
        matches.where((p) => p.id == pluginId).firstOrNull ??
        matches.firstOrNull;
    final empty = subscribed ? feed == null : current == null && marked.isEmpty;
    final compactList =
        config.compact && (subscribed ? feedId == null : pluginId == null);
    final content = Material(
      color: config.compact ? Colors.transparent : HGSurface.page(context),
      shape: config.compact
          ? null
          : hgShape(
              HGRadius.card,
              side: BorderSide(color: HGSurface.outline(context), width: .75),
            ),
      clipBehavior: config.compact ? Clip.none : Clip.antiAlias,
      child: Padding(
        padding: config.compact
            ? const EdgeInsets.fromLTRB(0, 4, 0, 0)
            : const EdgeInsets.fromLTRB(28, 22, 28, 14),
        child: Column(
          children: [
            Row(
              children: [
                if (compactList && config.onBack != null && marked.isEmpty)
                  IconButton(
                    tooltip: '返回',
                    onPressed: config.onBack,
                    icon: const Icon(LucideIcons.chevronLeft),
                  ),
                if (config.compact && !compactList)
                  IconButton(
                    tooltip: '返回插件列表',
                    onPressed: () => setState(() {
                      pluginId = feedId = null;
                      message = null;
                    }),
                    icon: const Icon(LucideIcons.chevronLeft),
                  ),
                Expanded(
                  child: title(
                    marked.isEmpty
                        ? (config.compact ? '插件管理' : '插件中心')
                        : '已选 ${marked.length} 项',
                    config.compact ? 23 : 20,
                  ),
                ),
                if (busy)
                  Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(
                        color: ink,
                        strokeWidth: 2,
                      ),
                    ),
                  ),
                if (marked.isNotEmpty) ...[
                  TextButton(
                    onPressed: busy ? null : () => setState(marked.clear),
                    child: const Text('取消'),
                  ),
                  FilledButton.icon(
                    onPressed: busy ? null : () => run(deleteMarked),
                    icon: const Icon(LucideIcons.trash2, size: 16),
                    label: const Text('批量移除'),
                  ),
                ] else if (config.compact) ...[
                  if (compactList && !subscribed && config.plugins.isNotEmpty)
                    IconButton(
                      tooltip: searching ? '关闭搜索' : '搜索插件',
                      color: ink,
                      onPressed: () => setState(() {
                        searching = !searching;
                        if (!searching) query = '';
                      }),
                      icon: Icon(
                        searching ? LucideIcons.x : LucideIcons.search,
                        size: 21,
                      ),
                    ),
                  IconButton.filled(
                    tooltip: '添加',
                    onPressed: busy ? null : add,
                    icon: const Icon(LucideIcons.plus, size: 22),
                  ),
                ] else
                  FilledButton.icon(
                    onPressed: busy ? null : add,
                    icon: const Icon(LucideIcons.plus, size: 17),
                    label: const Text('添加'),
                  ),
              ],
            ),
            PluginGroupBar(
              host: host,
              plugins: config.plugins,
              enabled: !busy,
              onChanged: () async {
                await config.reload();
                await config.onGroupsChanged?.call();
              },
            ),
            if (message != null)
              Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.only(left: 12),
                decoration: BoxDecoration(color: wash, borderRadius: radius),
                child: Row(
                  children: [
                    Expanded(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 85),
                        child: SingleChildScrollView(
                          child: SelectableText(message!),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => setState(() => message = null),
                      icon: const Icon(LucideIcons.x, size: 16),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: compactList
                  ? rail(null)
                  : AnimatedSwitcher(
                      duration: Duration(
                        milliseconds: MediaQuery.disableAnimationsOf(context)
                            ? 0
                            : 150,
                      ),
                      reverseDuration: Duration(
                        milliseconds: MediaQuery.disableAnimationsOf(context)
                            ? 0
                            : 80,
                      ),
                      child: empty
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    subscribed
                                        ? LucideIcons.rss
                                        : LucideIcons.puzzle,
                                    size: 48,
                                    color: ink.withValues(alpha: .25),
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    subscribed
                                        ? '暂无订阅'
                                        : query.isEmpty
                                        ? '尚未安装插件'
                                        : '没有匹配的插件',
                                    style: TextStyle(color: muted),
                                  ),
                                ],
                              ),
                            )
                          : subscribed
                          ? feedView()
                          : marked.isNotEmpty
                          ? ListView(
                              children: [
                                for (final p in config.plugins)
                                  if (marked.contains(p.id))
                                    item(
                                      p.name,
                                      'v${p.meta['version']}',
                                      false,
                                      () => markPlugin(p),
                                      trailing: const Icon(
                                        LucideIcons.x,
                                        size: 16,
                                      ),
                                    ),
                              ],
                            )
                          : detail(current!),
                    ),
            ),
          ],
        ),
      ),
    );
    if (config.compact) return content;
    return Stack(
      children: [
        Positioned(
          left: 15,
          top: 136,
          width: config.rail - 30,
          bottom: 14,
          child: rail(current),
        ),
        Positioned(
          left: config.rail,
          top: 51,
          right: 10,
          bottom: 10,
          child: content,
        ),
      ],
    );
  }
}
