import 'dart:math';

import 'package:flutter/material.dart';
import 'package:hpp_flutter/hpp_flutter.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../overlays.dart';

class PluginGroupBar extends StatefulWidget {
  const PluginGroupBar({
    super.key,
    required this.host,
    required this.plugins,
    required this.onChanged,
    this.enabled = true,
  });
  final Hpp host;
  final List<Plugin> plugins;
  final Future<void> Function() onChanged;
  final bool enabled;

  @override
  State<PluginGroupBar> createState() => _PluginGroupBarState();
}

class _PluginGroupBarState extends State<PluginGroupBar> {
  PluginGroups? data;
  String? error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final result = await widget.host.pluginGroups();
      if (mounted) {
        setState(() {
          data = result;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<void> save(PluginGroups next) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final saved = await widget.host.setGroups(next);
      if (!mounted) return;
      setState(() => data = saved);
      await widget.onChanged();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit(PluginGroup? group) async {
    final random = Random.secure();
    final id =
        group?.id ??
        List.generate(
          16,
          (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
    final result = await showHGDialog<PluginGroup>(
      context: context,
      builder: (_) =>
          _GroupEditor(group: group, plugins: widget.plugins, id: id),
    );
    if (result == null || !mounted) return;
    await save(
      PluginGroups(
        groups: [
          for (final item in data!.groups)
            if (item.id == result.id) result else item,
          if (group == null) result,
        ],
        selectedId: group == null ? result.id : data!.selectedId,
      ),
    );
  }

  Future<void> remove(PluginGroup group) async {
    final confirmed = await showHGDialog<bool>(
      context: context,
      builder: (c) => HGDialog(
        title: Text('删除「${group.name}」？'),
        content: const Text('组内插件、配置和登录状态都会保留。'),
        danger: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('删除分组'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await save(
      PluginGroups(
        groups: data!.groups.where((item) => item.id != group.id).toList(),
        selectedId: data!.selectedId == group.id ? null : data!.selectedId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = data;
    final current = state?.groups
        .where((g) => g.id == state.selectedId)
        .firstOrNull;
    final enabled = widget.enabled && !busy && state != null;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: PopupMenuButton<String>(
                  tooltip: '切换插件组',
                  enabled: enabled,
                  initialValue: state?.selectedId ?? '',
                  onSelected: (id) {
                    final selected = id.isEmpty ? null : id;
                    if (selected != state!.selectedId) {
                      save(
                        PluginGroups(
                          groups: state.groups,
                          selectedId: selected,
                        ),
                      );
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: '', child: Text('全部插件')),
                    for (final group in state!.groups)
                      PopupMenuItem(value: group.id, child: Text(group.name)),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        const Icon(LucideIcons.folder, size: 17),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            current?.name ?? '全部插件',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (busy)
                          const SizedBox.square(
                            dimension: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          const Icon(LucideIcons.chevronDown, size: 16),
                      ],
                    ),
                  ),
                ),
              ),
              if (current != null)
                PopupMenuButton<String>(
                  tooltip: '管理当前分组',
                  enabled: enabled,
                  icon: const Icon(LucideIcons.ellipsis, size: 19),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('编辑分组')),
                    PopupMenuItem(value: 'delete', child: Text('删除分组')),
                  ],
                  onSelected: (action) =>
                      action == 'edit' ? edit(current) : remove(current),
                ),
              IconButton(
                tooltip: '新建分组',
                onPressed: enabled ? () => edit(null) : null,
                icon: const Icon(LucideIcons.folderPlus, size: 19),
              ),
            ],
          ),
          if (error != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
                if (state == null)
                  TextButton(onPressed: load, child: const Text('重试')),
              ],
            ),
        ],
      ),
    );
  }
}

class _GroupEditor extends StatefulWidget {
  const _GroupEditor({
    required this.group,
    required this.plugins,
    required this.id,
  });
  final PluginGroup? group;
  final List<Plugin> plugins;
  final String id;
  @override
  State<_GroupEditor> createState() => _GroupEditorState();
}

class _GroupEditorState extends State<_GroupEditor> {
  late final name = TextEditingController(text: widget.group?.name ?? '');
  late final selected = {...?widget.group?.pluginIds};
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HGDialog(
    title: Text(widget.group == null ? '新建插件组' : '编辑插件组'),
    content: SizedBox(
      height: 360,
      child: Column(
        children: [
          TextField(
            controller: name,
            autofocus: true,
            decoration: const InputDecoration(labelText: '分组名称'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: widget.plugins.isEmpty
                ? const Center(child: Text('尚未安装插件'))
                : ListView(
                    children: [
                      for (final plugin in widget.plugins)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(plugin.name),
                          value: selected.contains(plugin.id),
                          onChanged: (value) => setState(() {
                            if (value!) {
                              selected.add(plugin.id);
                            } else {
                              selected.remove(plugin.id);
                            }
                          }),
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
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: name.text.trim().isEmpty
            ? null
            : () => Navigator.pop(
                context,
                PluginGroup(
                  id: widget.id,
                  name: name.text.trim(),
                  pluginIds: selected.toList(),
                ),
              ),
        child: const Text('保存分组'),
      ),
    ],
  );
}
