part of 'main.dart';

String formatBytes(int bytes) {
  const units = ['B', 'KiB', 'MiB', 'GiB'];
  var value = bytes.toDouble();
  var i = 0;
  while (value >= 1024 && i < units.length - 1) {
    value /= 1024;
    i++;
  }
  return '${value.toStringAsFixed(i == 0 ? 0 : 1)} ${units[i]}';
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    this.host,
    this.entries = const [],
    this.mobile = false,
  });
  final Hpp? host;
  final List<Json> entries;
  final bool mobile;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  Json? policy, proxy, resolvers, usage;
  bool? strict;
  bool busy = false, cleared = false;
  String? error;
  String release = '检查更新';
  Version? available;
  Future<void> Function()? retry;
  Hpp get host => widget.host!;
  @override
  void initState() {
    super.initState();
    if (widget.host != null) run(read);
  }

  Future<void> read() async {
    final h = host;
    policy = (await h.updateState())['policy'];
    proxy = await h.proxy();
    strict = await h.strict();
    resolvers = await h.resolverPrefs();
    usage = await h.storageUsage();
  }

  Future<void> run(Future<void> Function() job) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      retry = null;
    });
    try {
      await job();
    } catch (e) {
      error = e.toString();
      retry = job == checkRelease || job == openRelease ? job : read;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> checkRelease() async {
    final current = Version.parse(appBuildName!);
    final tagPattern = RegExp(
      r'^flutter-((?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*))$',
    );
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    Version? latest;
    try {
      for (var page = 1; ; page++) {
        final request = await http.getUrl(
          Uri.https('api.github.com', '/repos/Minireel/HGhub/releases', {
            'per_page': '100',
            'page': '$page',
          }),
        );
        final response = await request.close().timeout(
          const Duration(seconds: 12),
        );
        if (response.statusCode != 200) {
          throw StateError('检查更新失败 · HTTP ${response.statusCode}');
        }
        final body = await response
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 12));
        final releases = jsonDecode(body) as List;
        for (final entry in releases.cast<Json>()) {
          if (entry['draft'] == true || entry['prerelease'] == true) continue;
          final match = tagPattern.firstMatch(entry['tag_name'] as String);
          if (match == null) continue;
          final version = Version.parse(match[1]!);
          if (latest == null || version > latest) latest = version;
        }
        if (releases.length < 100) break;
      }
      available = latest != null && latest > current ? latest : null;
      release = latest == null
          ? '暂无 Flutter 版本'
          : available == null
          ? '已是最新版本'
          : '发现新版本 $available';
    } finally {
      http.close(force: true);
    }
  }

  Future<void> openRelease() async {
    final url = Uri.https(
      'github.com',
      '/Minireel/HGhub/releases/tag/flutter-$available',
    );
    if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
      throw StateError('无法打开下载页面');
    }
  }

  Future<void> changePolicy(String key, bool value) async {
    policy = (await host.setPolicy({...policy!, key: value}))['policy'];
  }

  Color get fg => Theme.of(context).colorScheme.onSurface;
  Color get muted => fg.withValues(alpha: .57);
  Widget group(IconData icon, String name, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 3, bottom: 9),
          child: Row(
            children: [
              Icon(
                icon,
                size: 18,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 9),
              label(name, 16, bold: true),
            ],
          ),
        ),
        Material(
          color: Theme.of(context).colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: Column(children: children),
        ),
      ],
    ),
  );
  Widget row(String title, Widget control, {VoidCallback? tap}) => InkWell(
    onTap: tap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 10),
            control,
          ],
        ),
      ),
    ),
  );
  Widget choice<T>(
    String title,
    T current,
    Map<T, String> values,
    ValueChanged<T> change,
  ) => row(
    title,
    PopupMenuButton<T>(
      tooltip: title,
      onSelected: change,
      popUpAnimationStyle: hgMenuMotion(context),
      itemBuilder: (_) => [
        for (final e in values.entries)
          hgMenuItem(e.key, e.value, selected: e.key == current),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            label(values[current]!, 14, color: muted),
            const SizedBox(width: 6),
            Icon(LucideIcons.chevronsUpDown, size: 14, color: muted),
          ],
        ),
      ),
    ),
  );
  Widget toggle(String name, bool checked, ValueChanged<bool>? change) => row(
    name,
    Switch(
      value: checked,
      onChanged: change,
      activeTrackColor: Theme.of(context).colorScheme.primary,
      activeThumbColor: Theme.of(context).colorScheme.onPrimary,
      inactiveTrackColor: fg.withValues(alpha: .17),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
  );
  Widget link(String name, String text, VoidCallback? tap) => row(
    name,
    Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        label(text, 13, color: muted),
        if (tap != null) ...[
          const SizedBox(width: 6),
          Icon(LucideIcons.chevronRight, size: 15, color: muted),
        ],
      ],
    ),
    tap: tap,
  );
  int get imageBytes => PaintingBinding.instance.imageCache.currentSizeBytes;

  String cacheLabel(Json data) {
    final size = formatBytes(data['media'] + data['http'] + imageBytes);
    return data['expired'] == 0 ? size : "$size · ${data['expired']} 条过期";
  }

  Future<void> showUsage() async {
    await run(() async {
      usage = await host.storageUsage();
      cleared = false;
    });
    if (!mounted || error != null) return;
    final data = usage!;
    final plugins =
        (data['plugins'] as List)
            .cast<Json>()
            .where((p) => preferences.complete || p['mature'] != true)
            .toList()
          ..sort((a, b) => (b['disk'] as int).compareTo(a['disk']));
    final pluginBytes = plugins.fold<int>(
      0,
      (total, p) => total + (p['disk'] as int),
    );
    Widget size(String title, int bytes) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          Text(formatBytes(bytes), style: TextStyle(color: muted)),
        ],
      ),
    );
    await showHGDialog<void>(
      context: context,
      builder: (c) => HGDialog(
        title: const Text('存储占用'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              label('宿主文件  ·  ${formatBytes(data['disk'])}', 16, bold: true),
              size('片库与观看记录', data['library']),
              for (final plugin in plugins)
                size(plugin['name'], plugin['disk']),
              size('其他宿主文件', data['disk'] - pluginBytes - data['library']),
              const SizedBox(height: 18),
              label('内存缓存', 16, bold: true),
              size('插件网络响应', data['http']),
              size('媒体预取', data['media']),
              size('图片', imageBytes),
              if (data['expired'] > 0) Text("已过期的插件数据 · ${data['expired']} 条"),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('完成'),
          ),
        ],
      ),
    );
  }

  Future<void> clearCache() async {
    final ok = await showHGDialog<bool>(
      context: context,
      builder: (c) => HGDialog(
        title: const Text('清理缓存？'),
        content: const Text('清理图片、插件网络响应、媒体预取和已过期的插件数据。保留账号登录、设置、收藏和观看记录。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('清理缓存'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await run(() async {
      usage = await host.clearCache();
      PaintingBinding.instance.imageCache.clear();
      cleared = true;
    });
  }

  Future<void> editProxy() async {
    final saved = await showHGDialog<Json>(
      context: context,
      builder: (_) => _ProxyDialog(host: host, config: proxy!),
    );
    if (saved != null && mounted) setState(() => proxy = saved);
  }

  Future<void> resolverDialog() async {
    final clear = await showHGDialog<String>(
      context: context,
      builder: (c) => HGDialog(
        danger: true,
        title: const Text('解析器站点偏好'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in resolvers!.entries)
                ListTile(
                  title: Text(e.key),
                  subtitle: Text(e.value),
                  trailing: TextButton(
                    onPressed: () => Navigator.pop(c, e.key),
                    child: const Text('忘记'),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('返回'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, ''),
            child: const Text('清空偏好'),
          ),
        ],
      ),
    );
    if (clear != null && mounted) {
      await run(() async {
        if (clear.isEmpty) {
          await host.clearResolvers();
        } else {
          await host.forgetResolver(clear);
        }
        resolvers = await host.resolverPrefs();
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: preferences,
    builder: (context, _) {
      final mobile = widget.mobile;
      final first = [
        group(LucideIcons.palette, '外观', [
          choice(
            '主题',
            preferences.theme ??
                (Theme.of(context).brightness == Brightness.dark
                    ? 'dark'
                    : 'light'),
            const {'system': '跟随系统', 'light': '浅色', 'dark': '深色'},
            (v) => preferences.set('theme', v),
          ),
          row(
            '主题色',
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 8,
                  backgroundColor: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                label(_seedName(preferences.seed), 14, color: muted),
                const SizedBox(width: 6),
                Icon(LucideIcons.chevronRight, size: 14, color: muted),
              ],
            ),
            tap: () => mobile
                ? showModalBottomSheet<void>(
                    context: context,
                    useSafeArea: true,
                    isScrollControlled: true,
                    showDragHandle: true,
                    builder: (_) => const _AppearanceSheet(),
                  )
                : showDialog<void>(
                    context: context,
                    builder: (_) => const Dialog(
                      child: SizedBox(
                        width: 460,
                        child: Padding(
                          padding: EdgeInsets.only(top: 14),
                          child: _AppearanceSheet(),
                        ),
                      ),
                    ),
                  ),
          ),
          if (!mobile)
            choice('每行卡片数', preferences.columns, {
              0: '自动',
              for (var n = 4; n <= 8; n++) n: '$n',
            }, (n) => preferences.set('columns', n)),
          choice('启动后打开', preferences.start, const {
            0: '首页',
            2: '搜索',
            1: '分类',
            4: '我的',
          }, (v) => preferences.set('start', v)),
          if (mobile)
            toggle(
              '底部导航显示图标',
              preferences.tabIcons,
              (v) => preferences.set('icons', v),
            ),
        ]),
        if (!mobile || widget.host != null)
          group(LucideIcons.circlePlay, '播放', [
            toggle(
              '首页自动播放',
              preferences.autoplay,
              (v) => preferences.set('autoplay', v),
            ),
            toggle(
              '启动时静音',
              preferences.muteOnStartup,
              (v) => preferences.set('mute', v),
            ),
            if (widget.host != null)
              link(
                '首页播放片源',
                preferences.homeMode == '全选'
                    ? '全选'
                    : '${preferences.homeIds.length} 个来源',
                () => run(() async {
                  final all = await host.list();
                  if (context.mounted) {
                    await chooseHomeSources(
                      context,
                      all.where(canRecommend).toList(),
                    );
                  }
                }),
              ),
            toggle(
              '自动播放下一条',
              preferences.autoNext,
              (v) => preferences.set('autoNext', v),
            ),
            toggle(
              '预加载下一集',
              preferences.preload,
              (v) => preferences.set('preload', v),
            ),
            toggle(
              '播放失败后尝试其他播放流',
              preferences.fallback,
              (v) => preferences.set('fallback', v),
            ),
          ]),
        if (widget.host != null)
          group(LucideIcons.database, '本地数据', [
            link(
              '我的片库',
              '${widget.entries.where((e) => e['favorite'] == true).length} 部收藏  ·  ${widget.entries.where((e) => e['lastProgress'] != null).length} 条历史',
              null,
            ),
            link(
              '存储占用',
              usage == null ? '…' : formatBytes(usage!['disk']),
              busy ? null : showUsage,
            ),
            link(
              '清理缓存',
              usage == null
                  ? '…'
                  : cleared
                  ? '已清理 · ${cacheLabel(usage!)}'
                  : cacheLabel(usage!),
              busy ? null : clearCache,
            ),
            if (resolvers != null)
              link(
                '解析器站点偏好',
                '${resolvers!.length} 个站点',
                resolvers!.isEmpty || busy ? null : resolverDialog,
              ),
          ]),
      ];
      final second = [
        if (widget.host != null)
          group(LucideIcons.puzzle, '插件与内容', [
            choice('内容范围', preferences.complete, const {
              false: '标准',
              true: '完整',
            }, (v) => preferences.set('complete', v)),
            if (policy != null) ...[
              toggle(
                '启动时自动检查插件更新',
                policy!['checkOnStartup'],
                busy
                    ? null
                    : (v) => run(() => changePolicy('checkOnStartup', v)),
              ),
              toggle(
                '自动安装插件更新',
                policy!['autoInstall'],
                busy ? null : (v) => run(() => changePolicy('autoInstall', v)),
              ),
            ],
          ]),
        if (widget.host != null) ...[
          group(LucideIcons.globe, '网络', [
            if (proxy != null)
              link('代理访问', _modes[proxy!['mode']]!, busy ? null : editProxy),
            if (strict != null)
              toggle(
                '严格安全模式',
                strict!,
                busy
                    ? null
                    : (v) => run(() async {
                        if (!v) {
                          final ok = await showHGDialog<bool>(
                            context: context,
                            builder: (c) => HGDialog(
                              danger: true,
                              title: const Text('关闭严格安全模式？'),
                              content: const Text('关闭后，插件与媒体请求可以访问局域网地址。'),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(c),
                                  child: const Text('取消'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(c, true),
                                  child: const Text('关闭'),
                                ),
                              ],
                            ),
                          );
                          if (ok != true || !mounted) return;
                        }
                        await host.setStrict(v);
                        strict = v;
                      }),
              ),
          ]),
        ],
        group(LucideIcons.info, '关于', [
          link('HGhub', 'Flutter · $appBuildName', null),
          link('应用更新', release, busy ? null : () => run(checkRelease)),
          if (available != null)
            link(
              '前往下载',
              'GitHub Releases',
              busy ? null : () => run(openRelease),
            ),
          link(
            '开源许可',
            '',
            () => showLicensePage(
              context: context,
              applicationName: 'HGhub',
              applicationVersion: appBuildName,
            ),
          ),
        ]),
      ];
      return LayoutBuilder(
        builder: (_, box) => ListView(
          padding: mobile && widget.host != null
              ? EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom)
              : EdgeInsets.all(mobile ? 18 : 28),
          children: [
            if (!mobile)
              Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: label('偏好设置', 22, bold: true),
              ),
            if (busy) LinearProgressIndicator(color: fg, minHeight: 2),
            if (error != null)
              TextButton(
                onPressed: () => run(retry!),
                child: Text('$error · 重试'),
              ),
            if (box.maxWidth >= 800)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Column(children: first)),
                  const SizedBox(width: 24),
                  Expanded(child: Column(children: second)),
                ],
              )
            else ...[
              ...first,
              ...second,
            ],
          ],
        ),
      );
    },
  );
}

const _modes = {'system': '跟随系统', 'custom': '自定义', 'off': '直连'};

class _ProxyDialog extends StatefulWidget {
  const _ProxyDialog({required this.host, required this.config});
  final Hpp host;
  final Json config;
  @override
  State<_ProxyDialog> createState() => _ProxyDialogState();
}

class _ProxyDialogState extends State<_ProxyDialog> {
  late String mode = widget.config['mode'];
  late final address = TextEditingController(text: widget.config['url']);
  final target = TextEditingController();
  bool busy = false;
  String? message;
  @override
  void dispose() {
    address.dispose();
    target.dispose();
    super.dispose();
  }

  Future<void> submit(bool test) async {
    setState(() {
      busy = true;
      message = null;
    });
    final url = mode == 'custom' ? address.text.trim() : '';
    try {
      if (test) {
        final result = await widget.host.testProxy(
          mode,
          url,
          target.text.trim(),
        );
        message = result['ok'] ? '连接成功 · ${result['ms']} ms' : result['error'];
      } else {
        final result = await widget.host.setProxy(mode, url);
        if (mounted) Navigator.pop(context, result);
      }
    } catch (e) {
      message = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => HGDialog(
    title: const Text('代理访问'),

    content: SizedBox(
      width: 430,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 2),
            HGSegments(
              _modes.values.toList(),
              _modes[mode]!,
              busy
                  ? null
                  : (s) => setState(() {
                      mode = _modes.entries.firstWhere((e) => e.value == s).key;
                      message = null;
                    }),
            ),
            const SizedBox(height: 14),
            if (mode == 'custom')
              TextField(
                enabled: !busy,
                controller: address,
                obscureText: true,
                decoration: const InputDecoration(labelText: '代理地址'),
              ),
            const SizedBox(height: 12),
            TextField(
              enabled: !busy,
              controller: target,
              decoration: const InputDecoration(
                labelText: '测试地址',
                hintText: 'https://…',
              ),
            ),
            if (message != null) Text(message!),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => submit(true),
        child: const Text('测试连接'),
      ),
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: busy ? null : () => submit(false),
        child: const Text('保存'),
      ),
    ],
  );
}
