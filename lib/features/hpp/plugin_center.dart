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
    required this.rail,
    required this.toggle,
  });
  final Hpp hpp;
  final List<Plugin> plugins;
  final Future<void> Function() reload;
  final double rail;
  final VoidCallback toggle;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final ink = dark ? Colors.white : const Color(0xff191919);
    final paper = dark ? const Color(0xff1c1c1e) : const Color(0xfffcfcfc);
    final shade = ink.withValues(alpha: .065);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide.none,
    );
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          primary: ink,
          onPrimary: paper,
          surface: paper,
          onSurface: ink,
          secondary: ink,
          secondaryContainer: shade,
          onSecondaryContainer: ink,
          surfaceTint: Colors.transparent,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape: shape,
            backgroundColor: ink,
            foregroundColor: paper,
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            shape: shape,
            foregroundColor: ink,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
        ),
        dialogTheme: DialogThemeData(
          shape: shape,
          backgroundColor: paper,
          titleTextStyle: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w600,
            color: ink,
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
                ? ink
                : ink.withValues(alpha: .22),
          ),
          thumbColor: WidgetStatePropertyAll(paper),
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
  String? request;
  bool busy = false;
  String? message;

  @override
  void dispose() {
    clearCatalog();
    input.dispose();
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
        XTypeGroup(label: 'HPP', extensions: ['js', 'json']),
      ],
    );
    if (mounted && files.isNotEmpty) {
      await run(() => import(files.map((f) => f.path).toList()));
    }
  }

  List<Json> feeds = [];
  Json? catalog;
  String? pluginId, feedId;
  bool subscribed = false;
  String query = '';
  late final Hpp host = config.hpp;
  Json? get feed =>
      feeds.where((s) => s['id'] == feedId).firstOrNull ?? feeds.firstOrNull;

  @override
  void initState() {
    super.initState();
    run(readFeeds);
  }

  Future<void> readFeeds() async {
    feeds = await host.subscriptions();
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
      feedId = id;
      query = '';
      subscribed = true;
    });
    run(refresh);
  }

  Future<void> add() async {
    final action = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('添加插件或订阅'),
        content: SizedBox(
          width: 430,
          child: TextField(
            controller: input,
            autofocus: true,
            decoration: InputDecoration(
              hintText: '粘贴插件或订阅地址',
              prefixIcon: const Icon(LucideIcons.link, size: 17),
            ),
            onSubmitted: (v) {
              if (v.trim().isNotEmpty) Navigator.pop(c, 'url');
            },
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
            valueListenable: input,
            builder: (_, v, _) => FilledButton(
              onPressed: v.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(c, 'url'),
              child: const Text('预览'),
            ),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (action == 'file') await selectFiles();
    if (action == 'url') await run(() => import([input.text.trim()]));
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
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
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
      final ok = await showDialog<String>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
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
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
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
  Color get muted => ink.withValues(alpha: .60);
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
  Widget mark(String name, {double size = 34, bool rss = false}) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: wash, borderRadius: radius),
    child: rss
        ? Icon(LucideIcons.rss, size: size * .48)
        : Text(
            name.characters.take(1).toString().toUpperCase(),
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: size * .46),
          ),
  );
  Widget item(
    String name,
    String sub,
    bool active,
    VoidCallback tap, {
    bool rss = false,
    Widget? trailing,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Material(
      color: active ? ink.withValues(alpha: .13) : Colors.transparent,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: busy ? null : tap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          child: Row(
            children: [
              mark(name, rss: rss),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [title(name, 14), note(sub)],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    ),
  );
  Widget tabs() {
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
                        onPressed: busy
                            ? null
                            : () {
                                if (sub == subscribed) return;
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
                              },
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
    'unloaded' => '待加载',
    'incompatible' => '不兼容',
    'failed' => '加载失败',
    _ => '初始化中',
  };
  Widget rail(Plugin? current) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      tabs(),
      const SizedBox(height: 14),
      if (!subscribed && config.plugins.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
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
          padding: EdgeInsets.zero,
          children: [
            if (subscribed) ...[
              for (final s in feeds)
                item(
                  s['name'],
                  Uri.parse(s['location']).host,
                  s == feed,
                  () => chooseFeed(s['id']),
                  rss: true,
                ),
            ] else ...[
              for (final kind in ['source', 'resolver'])
                if (matches.any((p) => p.meta['kind'] == kind)) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                    child: note(kind == 'source' ? '数据源' : '解析器'),
                  ),
                  for (final p in matches.where((p) => p.meta['kind'] == kind))
                    item(
                      p.name,
                      'v${p.meta['version']}',
                      p == current,
                      () => setState(() {
                        pluginId = p.id;
                        message = null;
                      }),
                      trailing: Tooltip(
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
                ],
            ],
          ],
        ),
      ),
      IconButton(
        tooltip: '切换明暗',
        onPressed: config.toggle,
        icon: Icon(
          Theme.of(context).brightness == Brightness.dark
              ? LucideIcons.moon
              : LucideIcons.sun,
          size: 19,
        ),
      ),
    ],
  );
  Iterable<Plugin> get matches => config.plugins.where(
    (p) =>
        '${p.name} ${p.id}'.toLowerCase().contains(query.trim().toLowerCase()),
  );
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
    final capabilities = {
      for (final method in p.data['methods']) method.split('.').first,
    };
    return ListView(
      key: ValueKey(p.id),
      padding: const EdgeInsets.symmetric(vertical: 18),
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
              onChanged: busy
                  ? null
                  : (v) => run(() async {
                      await host.enable(p.id, v);
                      await config.reload();
                    }),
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
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if ((meta['settings'] as List?)?.isNotEmpty == true)
              action(
                LucideIcons.slidersHorizontal,
                '插件设置',
                () => run(() async {
                  await settings(p);
                  if (mounted) await config.reload();
                }),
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
            action(
              LucideIcons.arrowDownToLine,
              '检查更新',
              () => run(() => updatePlugin(p)),
            ),
          ],
        ),
        const SizedBox(height: 28),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: wash, borderRadius: radius),
          child: Column(
            children: [
              info('标识', p.id),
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
                              'browse': '分类',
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
    final empty = subscribed ? feed == null : current == null;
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
          child: Material(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 22, 28, 14),
              child: Column(
                children: [
                  Row(
                    children: [
                      title('插件中心', 20),
                      const Spacer(),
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
                      FilledButton.icon(
                        onPressed: busy ? null : add,
                        icon: const Icon(LucideIcons.plus, size: 17),
                        label: const Text('添加'),
                      ),
                    ],
                  ),
                  if (message != null)
                    Container(
                      margin: const EdgeInsets.only(top: 12),
                      padding: const EdgeInsets.only(left: 12),
                      decoration: BoxDecoration(
                        color: wash,
                        borderRadius: radius,
                      ),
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
                    child: AnimatedSwitcher(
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
                          : detail(current!),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
