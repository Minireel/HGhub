import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hpp_flutter/hpp_flutter.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../overlays.dart';

Future<void> openPluginLink(String address) async {
  final uri = Uri.parse(address);
  if (!const {'https', 'http'}.contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    throw const FormatException('无效的网页地址');
  }
  if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
    throw StateError('无法打开浏览器');
  }
}

enum PluginTool {
  endpoints('站点线路'),
  auth('插件账号'),
  ui('插件操作'),
  logs('运行日志');

  const PluginTool(this.label);
  final String label;
}

class PluginTools extends StatefulWidget {
  const PluginTools({
    super.key,
    required this.host,
    required this.plugin,
    required this.tool,
  });
  final Hpp host;
  final Plugin plugin;
  final PluginTool tool;
  @override
  State<PluginTools> createState() => _PluginToolsState();
}

class _PluginToolsState extends State<PluginTools> {
  Hpp get host => widget.host;
  String get id => widget.plugin.id;
  PluginTool get tool => widget.tool;
  String? request, error, notice;
  List<Json> rows = [];
  final probes = <(String, String), Json>{};
  String? selected, register;
  Json? user, action, form;
  final values = <String, String>{};
  String? session;
  final images = <String, String>{};

  @override
  void initState() {
    super.initState();
    run(read);
  }

  void release() {
    if (session case final s?) host.release(s);
    session = null;
    images.clear();
  }

  @override
  void dispose() {
    if (request case final key?) host.cancel(key);
    release();
    values.clear();
    super.dispose();
  }

  Future<void> run(Future<void> Function() task) async {
    if (request != null) return;
    setState(() {
      request = host.requestId();
      error = notice = null;
    });
    try {
      await task();
    } on PluginFailure catch (e) {
      if (e.code == 'AUTH_EXPIRED') {
        user = null;
        error = '登录已过期，请重新登录';
      } else if (e.code == 'AUTH_REQUIRED') {
        error = '请先在插件账号中登录';
      } else {
        error = e.toString();
      }
    } catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => request = null);
    }
  }

  Future<void> read({bool refresh = false}) async {
    switch (tool) {
      case PluginTool.endpoints:
        final list = await host.endpoints(id, request!, refresh: refresh);
        if (!mounted) return;
        final current = (await host.list()).firstWhere((p) => p.id == id);
        rows = list;
        selected = current.data['endpoint']?['id'];
        probes.clear();
        if (current.data['error'] case final Json e) throw PluginFailure(e);
      case PluginTool.auth:
        if (widget.plugin.supports('auth.getProfile')) {
          try {
            user = await host.profile(id, request!);
          } on PluginFailure catch (e) {
            if (!const {'AUTH_EXPIRED', 'AUTH_REQUIRED'}.contains(e.code)) {
              rethrow;
            }
            user = null;
            if (e.code == 'AUTH_EXPIRED') notice = '登录已过期，请重新登录';
          }
          if (!mounted) return;
          if (user != null) {
            await avatar();
            return;
          }
          request = host.requestId();
        }
        final data = await host.authMethods(id, request!);
        rows = (data['methods'] as List).cast<Json>();
        register = data['registerUrl'];
      case PluginTool.ui:
        rows = await host.actions(id, request!);
      case PluginTool.logs:
        rows = await host.logs(id);
    }
  }

  Future<void> probe() async {
    final result = await host.probe(id, request!);
    probes.clear();
    for (final row in result) {
      probes[(row['id'], row['url'])] = row;
    }
  }

  Future<void> choose(Json row) async {
    final current = await host.setEndpoint(id, row['id']);
    selected = current.data['endpoint']?['id'];
    if (current.data['error'] case final Json e) throw PluginFailure(e);
    notice = '已切换至 ${row['label'] ?? row['url']}';
  }

  List<Json> get fields => (form!['fields'] as List).cast<Json>();
  bool get valid => fields.every(
    (f) => f['required'] != true || (values[f['key']] ?? '').trim().isNotEmpty,
  );

  Future<void> step(Json next) async {
    release();
    form = next;
    for (final field in fields) {
      if (field['value'] case final String value) values[field['key']] = value;
    }
    final pictures = fields.where((f) => f['image'] != null).toList();
    await loadPictures(pictures);
  }

  Future<void> loadPictures(List<Json> pictures) async {
    if (pictures.isEmpty) return;
    final h = host;
    final data = await h.images(id, [for (final f in pictures) f['image']]);
    if (!mounted) {
      await h.release(data['sessionId']);
      return;
    }
    session = data['sessionId'];
    for (final (i, f) in pictures.indexed) {
      images[f['key']] = data['urls'][i];
    }
  }

  void clearForm() {
    release();
    values.clear();
    action = form = null;
    error = null;
  }

  Future<void> submit() async {
    final result = await host.submit(
      id,
      tool.name,
      action!['id'],
      Map.of(values),
      request!,
    );
    if (!mounted) return;
    if (result['status'] == 'next') {
      await step(result['form']);
      return;
    }
    clearForm();
    if (tool == PluginTool.auth) {
      user = result['user'];
      await avatar();
    } else {
      notice = result['message'] ?? '已完成';
    }
  }

  Future<void> avatar() async {
    if (user?['avatar'] case final Object ref) {
      await loadPictures([
        {'key': 'avatar', 'image': ref},
      ]);
    }
  }

  Future<void> start(Json item) async {
    action = item;
    if (item['form'] == null) {
      try {
        await submit();
      } finally {
        if (form == null) action = null;
      }
    } else {
      await step(item['form']);
    }
  }

  Future<void> logout() async {
    try {
      await host.logout(id, request!);
    } on PluginFailure catch (e) {
      notice = e.toString();
    }
    if (!mounted) return;
    user = null;
    release();
    request = host.requestId();
    await read();
  }

  Widget field(Json f) {
    final String key = f['key'], type = f['type'];
    final label = f['label'] ?? key;
    final decoration = InputDecoration(
      labelText: f['required'] == true ? '$label *' : label,
      hintText: f['placeholder'],
    );
    final disabled = request != null;
    void change(String? value) => setState(() => values[key] = value!);
    if (type == 'select') {
      final options = (f['options'] as List).cast<Json>();
      return DropdownButtonFormField<String>(
        isExpanded: true,
        borderRadius: BorderRadius.circular(16),
        decoration: decoration,
        initialValue: options.any((o) => o['value'] == values[key])
            ? values[key]
            : null,
        items: [
          for (final o in options)
            DropdownMenuItem(
              value: o['value'],
              child: Text(o['label'], overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: disabled ? null : change,
      );
    }
    return TextFormField(
      initialValue: values[key],
      enabled: !disabled,
      decoration: decoration,
      obscureText: type == 'password',
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: switch (type) {
        'email' => TextInputType.emailAddress,
        'number' => TextInputType.number,
        _ => TextInputType.text,
      },
      onChanged: change,
    );
  }

  Widget endpoint(Json row) {
    final result = probes[(row['id'], row['url'])];
    final active = row['id'] == selected;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        active ? LucideIcons.circleCheck : LucideIcons.circle,
        size: 19,
      ),
      title: Text(row['label'] ?? row['url']),
      subtitle: Text(
        [
          if (row['label'] != null) row['url'],
          if (result != null)
            "${result['error'] ?? 'HTTP ${result['status']}'} · ${result['latencyMs']} ms",
        ].join('\n'),
        style: TextStyle(
          color: result?['ok'] == false
              ? Theme.of(context).colorScheme.error
              : null,
        ),
      ),
      trailing: active ? const Text('当前') : null,
      onTap: request != null || active ? null : () => run(() => choose(row)),
    );
  }

  String get logText => rows.map(jsonEncode).join('\n');

  Future<void> export() async {
    final path = await getSaveLocation(suggestedName: '$id.log');
    if (path == null) return;
    await File(path.path).writeAsString(logText);
    notice = '已导出日志';
  }

  Widget picture(Json field, String url) {
    final ref = field['image'];
    final String original = ref is String ? ref : ref['url'];
    if (Uri.parse(original).path.toLowerCase().endsWith('.svg')) {
      return SvgPicture.network(
        url,
        height: 64,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => const Text('图片加载失败'),
      );
    }
    return Image.network(
      url,
      height: 64,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => const Text('图片加载失败'),
    );
  }

  Widget body() {
    if (tool == PluginTool.logs) {
      return ListView.builder(
        shrinkWrap: true,
        itemCount: rows.length,
        itemBuilder: (_, i) {
          final row = rows[rows.length - i - 1];
          final time = DateTime.fromMillisecondsSinceEpoch(row['at'])
              .toString()
              .split('.')
              .first;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "$time · ${row['level']}",
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                SelectableText(
                  [
                    row['text'],
                    if (row['details'] != null) jsonEncode(row['details']),
                  ].join('\n'),
                ),
              ],
            ),
          );
        },
      );
    }
    return SingleChildScrollView(
      key: ObjectKey(form),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (tool == PluginTool.endpoints)
            for (final row in rows) endpoint(row)
          else if (user != null) ...[
            if (images['avatar'] case final String url)
              Align(
                alignment: Alignment.centerLeft,
                child: ClipOval(
                  child: SizedBox.square(
                    dimension: 64,
                    child: picture({'image': user!['avatar']}, url),
                  ),
                ),
              ),
            Text(
              user!['name'],
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
            ),
            if (user!['description'] case final String bio?) Text(bio),
            if (user!['stats'] case final Json stats)
              Wrap(
                spacing: 14,
                children: [
                  for (final e in stats.entries) Text('${e.key} · ${e.value}'),
                ],
              ),
          ] else if (form != null) ...[
            if (form!['description'] case final String description)
              Text(description),
            for (final f in fields)
              if (f['type'] != 'hidden') ...[
                const SizedBox(height: 12),
                if (images[f['key']] case final String url) picture(f, url),
                field(f),
              ],
          ] else ...[
            for (final row in rows)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(row['label']),
                subtitle: row['description'] == null
                    ? null
                    : Text(row['description']),
                trailing: const Icon(LucideIcons.chevronRight, size: 18),
                onTap: request == null ? () => run(() => start(row)) : null,
              ),
            if (register != null)
              TextButton(
                onPressed: request == null
                    ? () => run(() => openPluginLink(register!))
                    : null,
                child: const Text('注册账号'),
              ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final busy = request != null;
    return HGDialog(
      width: tool == PluginTool.logs ? 620 : 490,
      title: Text(
        form?['title'] ??
            action?['label'] ??
            '${widget.plugin.name} · ${tool.label}',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (busy) const LinearProgressIndicator(),
          if (error != null || notice != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                error ?? notice!,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: error == null
                      ? null
                      : Theme.of(context).colorScheme.error,
                ),
              ),
            ),
          if (!busy &&
              error == null &&
              form == null &&
              user == null &&
              rows.isEmpty)
            const Text('暂无内容'),
          Flexible(child: body()),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(busy ? '取消' : '关闭'),
        ),
        if (!busy) ...[
          if (form != null) ...[
            TextButton(
              onPressed: () => setState(clearForm),
              child: const Text('返回'),
            ),
            FilledButton(
              onPressed: valid ? () => run(submit) : null,
              child: Text(form!['submitLabel'] ?? '提交'),
            ),
          ] else if (tool == PluginTool.endpoints) ...[
            TextButton(
              onPressed: () => run(() => read(refresh: true)),
              child: const Text('刷新线路'),
            ),
            FilledButton(
              onPressed: rows.isEmpty ? null : () => run(probe),
              child: const Text('检测线路'),
            ),
          ] else if (tool == PluginTool.logs) ...[
            TextButton(
              onPressed: rows.isEmpty
                  ? null
                  : () => run(() async {
                      await Clipboard.setData(ClipboardData(text: logText));
                      notice = '已复制日志';
                    }),
              child: const Text('复制'),
            ),
            if (!Platform.isIOS)
              FilledButton(
                onPressed: rows.isEmpty ? null : () => run(export),
                child: const Text('导出'),
              ),
          ] else if (user != null && widget.plugin.supports('auth.logout'))
            FilledButton(
              onPressed: () => run(logout),
              child: const Text('退出登录'),
            )
          else if (error != null || rows.isEmpty)
            FilledButton(onPressed: () => run(read), child: const Text('重试')),
        ],
      ],
    );
  }
}

class PluginSelfTest extends StatefulWidget {
  const PluginSelfTest({super.key, required this.host, required this.plugin});
  final Hpp host;
  final Plugin plugin;
  @override
  State<PluginSelfTest> createState() => _PluginSelfTestState();
}

class _PluginSelfTestState extends State<PluginSelfTest> {
  final inputs = <String, String>{};
  List<Json> rows = [];
  String? request, error;

  @override
  void dispose() {
    if (request case final key?) widget.host.cancel(key);
    super.dispose();
  }

  Future<void> run() async {
    final host = widget.host;
    final key = host.requestId();
    setState(() {
      request = key;
      rows = [];
      error = null;
    });
    try {
      rows = await host.selfTest(
        widget.plugin.id,
        key,
        mediaId: inputs['mediaId'],
        channelId: inputs['channelId'],
        url: inputs['url'],
      );
    } catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => request = null);
    }
  }

  Widget input(String key, String label, String hint) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: TextField(
      enabled: request == null,
      autocorrect: false,
      decoration: InputDecoration(labelText: label, hintText: hint),
      onChanged: (s) => inputs[key] = s.trim(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = widget.plugin;
    final busy = request != null;
    final colors = Theme.of(context).colorScheme;
    return HGDialog(
      title: Text('${p.name} · 插件自检'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('检查插件调用与播放解析，不启动播放器，不写入观看记录。'),
            if (p.supports('media.resolvePlayback'))
              input('mediaId', '作品 ID', '留空时自动寻找样本'),
            if (p.supports('live.resolve'))
              input('channelId', '频道 ID', '留空时尝试首个频道'),
            if (p.supports('resolver.resolve'))
              input('url', '播放页地址', '输入匹配该解析器的网页地址'),
            if (busy)
              const Padding(
                padding: EdgeInsets.only(top: 18),
                child: LinearProgressIndicator(),
              ),
            if (error != null)
              Text(error!, style: TextStyle(color: colors.error)),
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            row['name'],
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        Text(
                          const {
                            'pass': '通过',
                            'skip': '跳过',
                            'input': '缺少输入',
                            'fail': '失败',
                          }[row['status']]!,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: row['status'] == 'fail'
                                ? colors.error
                                : colors.onSurface,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    SelectableText(
                      row['detail'],
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(busy ? '取消' : '关闭'),
        ),
        FilledButton(
          onPressed: busy ? null : run,
          child: Text(rows.isEmpty ? '开始自检' : '重新自检'),
        ),
      ],
    );
  }
}
