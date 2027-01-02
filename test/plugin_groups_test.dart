import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/features/hpp/plugin_center.dart';
import 'package:hghub/features/hpp/plugin_groups.dart';
import 'package:hghub/main.dart' as app;
import 'package:hghub/preferences.dart';
import 'package:hpp_flutter/hpp_flutter.dart';

class _Host extends Fake implements Hpp {
  PluginGroups state = const PluginGroups();
  bool fail = false;
  int notifications = 0;
  List<String> active = [];
  @override
  void dispose() {}
  int serial = 0;
  @override
  String requestId() => 'group-test-${++serial}';
  @override
  Future<void> cancel(String request) async {}
  @override
  Future<Json> startupUpdates() async => {'changed': false};
  @override
  Future<Json> tickUpdates() async => {'changed': false};
  @override
  Future<List<Json>> library() async => [];
  @override
  Future<List<Json>> categories(String id, String request) async => [];
  @override
  Future<PluginGroups> pluginGroups() async => state;
  @override
  Future<PluginGroups> setGroups(PluginGroups groups) async {
    if (fail) throw PluginFailure({'code': 'INTERNAL', 'message': '无法保存插件组'});
    return state = groups;
  }

  @override
  Future<Json> updateState() async => {'subscriptions': [], 'items': []};
  @override
  Future<List<Plugin>> list() async {
    final selected = state.groups
        .where((g) => g.id == state.selectedId)
        .firstOrNull;
    return [
      for (final id in ['a', 'b', 'resolver'])
        Plugin({
          'meta': {
            'id': id,
            'name': id == 'resolver' ? '解析器' : '来源$id',
            'kind': id == 'resolver' ? 'resolver' : 'source',
            'version': '1.0.0',
            'description': '',
            'author': '',
          },
          'enabled': true,
          'status': selected == null || selected.pluginIds.contains(id)
              ? 'ready'
              : 'outOfGroup',
          'methods': [
            'media.getDetail',
            'search.search',
            'media.resolvePlayback',
            'feed.list',
            'catalog.getCategories',
            'catalog.list',
          ],
        }),
    ];
  }

  Future<void> changed() async {
    notifications++;
    active = (await list())
        .where((p) => p.supports('search.search'))
        .map((p) => p.id)
        .toList();
  }
}

void main() {
  for (final compact in [true, false]) {
    testWidgets(
      'Group change refreshes application catalog and home, compact=$compact',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(compact ? 360 : 1100, 720);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          app.window,
          (_) async => null,
        );
        preferences.set('start', 3);
        preferences.set('autoplay', false);
        addTearDown(() {
          preferences.set('start', 0);
          preferences.set('autoplay', true);
        });
        final host = _Host()
          ..state = const PluginGroups(
            groups: [PluginGroup(id: 'empty', name: '空组', pluginIds: [])],
          );
        final signature = await tester.runAsync(app.Signature.load);
        await tester.pumpWidget(
          MaterialApp(
            home: app.Startup(
              signature: signature!,
              child: compact
                  ? app.MobilePreview(toggle: () {}, openHost: () async => host)
                  : app.Preview(toggle: () {}, openHost: () async => host),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('切换插件组'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(PopupMenuItem<String>, '空组'));
        await tester.pumpAndSettle();
        expect(host.state.selectedId, 'empty');
        expect(find.text('空组'), findsOneWidget);
        if (compact) {
          await tester.tap(find.byTooltip('返回'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('首页').hitTestable().last);
          await tester.pumpAndSettle();
          expect(find.text('还没有可播放的片源'), findsOneWidget);
          await tester.tap(find.text('分类').hitTestable().last);
        } else {
          await tester.tap(find.byTooltip('分类').hitTestable());
        }
        await tester.pumpAndSettle();
        expect(
          find.text(compact ? '前往插件管理，添加分类来源' : '前往插件中心，添加分类来源'),
          findsOneWidget,
        );
        expect(find.text('来源a').hitTestable(), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  for (final compact in [true, false]) {
    testWidgets(
      'Create, switch, edit and delete plugin groups, compact=$compact',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(compact ? 360 : 1100, 720);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final host = _Host();
        var plugins = await host.list();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (_, update) => PluginCenter(
                  hpp: host,
                  plugins: plugins,
                  reload: () async {
                    final next = await host.list();
                    update(() => plugins = next);
                  },
                  onGroupsChanged: host.changed,
                  reorder: (_) {},
                  rail: 220,
                  toggle: () {},
                  compact: compact,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> tap(Finder finder) async {
          await tester.tap(finder.hitTestable().first);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        Future<void> create(String name, String? plugin) async {
          await tap(find.byTooltip('新建分组'));
          await tester.enterText(find.widgetWithText(TextField, '分组名称'), name);
          await tester.pump();
          if (plugin != null) {
            await tap(find.widgetWithText(CheckboxListTile, plugin));
          }
          await tap(find.text('保存分组'));
        }

        Future<void> select(String name) async {
          await tap(find.byTooltip('切换插件组'));
          await tap(find.widgetWithText(PopupMenuItem<String>, name));
        }

        await create('学习', '来源a');
        expect(host.active, ['a']);
        expect(
          plugins.where((p) => p.supports('search.search')).map((p) => p.id),
          ['a'],
        );
        await create('娱乐', '来源b');
        expect(host.active, ['b']);
        await select('学习');
        expect(host.active, ['a']);
        await tap(find.byTooltip('管理当前分组'));
        await tap(find.text('编辑分组'));
        await tester.enterText(find.widgetWithText(TextField, '分组名称'), '学习资料');
        await tap(find.widgetWithText(CheckboxListTile, '解析器'));
        await tap(find.text('保存分组'));
        expect(host.active, ['a', 'resolver']);
        expect(host.state.groups.first.name, '学习资料');
        await create('空组', null);
        expect(host.state.groups.last.name, '空组');
        expect(host.state.groups.last.pluginIds, isEmpty);
        expect(host.state.selectedId, host.state.groups.last.id);
        expect(host.active, isEmpty);
        await tap(find.byTooltip('管理当前分组'));
        await tap(find.text('删除分组'));
        await tap(find.text('取消'));
        expect(host.state.groups.length, 3);
        await tap(find.byTooltip('管理当前分组'));
        await tap(find.text('删除分组'));
        await tap(find.widgetWithText(FilledButton, '删除分组'));
        expect(host.state.selectedId, isNull);
        expect(host.active, ['a', 'b', 'resolver']);
        expect(host.state.groups.length, 2);
        final saved = host.state;
        host.fail = true;
        await select('娱乐');
        expect(host.state, same(saved));
        expect(find.textContaining('无法保存插件组'), findsOneWidget);
        host.fail = false;
        await select('娱乐');
        expect(host.active, ['b']);
        expect(find.textContaining('无法保存插件组'), findsNothing);
        expect(host.notifications, 7);
        // A newly mounted control restores the host's persisted choice.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PluginGroupBar(
                host: host,
                plugins: plugins,
                onChanged: host.changed,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('娱乐'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
