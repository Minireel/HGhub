import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/features/hpp/catalog.dart';
import 'package:hghub/features/hpp/workspace.dart';
import 'package:hghub/features/hpp/catalog_showcase.dart';
import 'package:hghub/main.dart';
import 'package:hghub/preferences.dart';
import 'package:hpp_flutter/hpp_flutter.dart';

class _Host extends Fake implements Hpp {
  @override
  Future<PluginGroups> pluginGroups() async => const PluginGroups();
  List<Json>? groups;
  int serial = 0;
  final trees = <String>[];
  final calls = <Json>[];
  final cancelled = <String>[];
  final slow = Completer<Json>();
  bool failed = false;
  int length = 1;
  @override
  void dispose() {}
  @override
  Future<Json> tickUpdates() async => {'changed': false};
  @override
  Future<Json> startupUpdates() async => {'changed': false};
  @override
  Future<List<Json>> library() async => [];
  @override
  Future<Json> updateState() async => {'subscriptions': [], 'items': []};

  @override
  String requestId() => 'q${++serial}';
  @override
  Future<void> cancel(String request) async {
    cancelled.add(request);
  }

  @override
  Future<List<Plugin>> list() async => [
    for (final id in ['A', 'B', 'C'])
      Plugin({
        'meta': {'name': '片源$id', 'id': id},
        'revision': '1',
        'enabled': true,
        'status': 'ready',
        'methods': [
          'media.getDetail',
          'catalog.getCategories',
          if (id != 'C') 'catalog.list',
          if (id == 'A') 'catalog.getFilters',
        ],
      }),
  ];
  @override
  Future<List<Json>> categories(String id, String request) async {
    trees.add(id);
    return groups ??
        [
          for (int i = 0; i < (id == 'A' ? 2 : 80); i++)
            {
              'id': 'cat$i',
              'label': '栏目$i',
              'children': [
                {'id': 'child', 'label': '子分类'},
              ],
              'sorts': [
                {'id': 'hot', 'label': '热门'},
              ],
            },
        ];
  }

  @override
  Future<Json> catalogFilters(
    String id,
    String category,
    String request,
  ) async => {
    'filters': [
      {
        'id': 'year',
        'label': '年份',
        'multiple': true,
        'options': [
          for (final y in ['2025', '2026']) {'id': y, 'label': y},
        ],
      },
    ],
    'sorts': [
      {'id': 'new', 'label': '最新'},
    ],
  };
  @override
  Future<Json> catalogPage(
    String id,
    String category,
    String request, {
    String? cursor,
    String? sort,
    Map<String, List<String>> filters = const {},
  }) async {
    calls.add({
      'id': id,
      'key': category,
      'filters': filters,
      'sort': sort,
      'cursor': cursor,
      'request': request,
    });
    if (sort == 'new') return slow.future;
    if (cursor != null && !failed) {
      failed = true;
      throw PluginFailure({'code': 'NETWORK', 'message': '分页失败'});
    }
    return {
      'next': 'opaque',
      'items': [
        {'id': 'a', 'title': '$id-$category', 'year': 2024},
        for (int i = 1; i < length; i++)
          {'id': 'r$i', 'title': '$id-$category-$i', 'totalEpisodes': i + 1},

        if (cursor != null) {'id': 'b', 'title': '下一条'},
      ],
    };
  }
}

void main() {
  testWidgets(
    'Phone keeps search fixed through scroll, restores only after deliberate reversal and returns to the same shelf',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 700);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      preferences.set('start', 1);
      addTearDown(() => preferences.set('start', 0));
      final host = _Host()
        ..length = 13
        ..groups = List.generate(28, (i) => {'id': 'g$i', 'label': '区域$i'});
      await t.pumpWidget(
        MaterialApp(
          home: MobilePreview(toggle: () {}, openHost: () async => host),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byTooltip('切换片源'), findsOneWidget);
      expect(find.byTooltip('搜索'), findsOneWidget);
      expect(find.text('2024'), findsWidgets);
      expect(find.text('全2集'), findsWidgets);
      expect(find.text('插件'), findsNothing);
      final action = find.byKey(const ValueKey('dock-action'));
      final anchor = t.getCenter(action);
      await t.dragFrom(const Offset(290, 180), const Offset(-222, 0));
      await t.pumpAndSettle();
      expect(find.byTooltip('搜索'), findsOneWidget);
      final state = t.state<CatalogState>(find.byType(Catalog));
      final all = state.overview;
      all.jumpTo(290);
      await t.pump();
      await t.pump(const Duration(milliseconds: 130));
      expect(t.getCenter(action), anchor);
      await t.pumpAndSettle();
      expect(find.byTooltip('回到顶部'), findsOneWidget);
      expect(find.text('首页'), findsNothing);
      all.jumpTo(276);
      await t.pumpAndSettle();
      expect(find.byTooltip('回到顶部'), findsOneWidget);
      all.jumpTo(211);
      await t.pumpAndSettle();
      expect(find.byTooltip('搜索'), findsOneWidget);
      expect(t.getCenter(action), anchor);
      all.jumpTo(693);
      await t.pumpAndSettle();
      expect(find.byTooltip('回到顶部'), findsOneWidget);
      await t.tap(action);
      await t.pump();
      await t.pump(const Duration(milliseconds: 130));
      expect(find.byTooltip('回到顶部'), findsOneWidget);
      expect(t.getCenter(action), anchor);
      await t.pumpAndSettle();
      expect(all.offset, 0);
      expect(find.byTooltip('搜索'), findsOneWidget);
      await t.dragFrom(const Offset(220, 475), const Offset(0, -295));
      await t.pumpAndSettle();
      expect(find.byTooltip('回到顶部'), findsOneWidget);
      final before = all.offset;
      await t.tap(find.text('区域2'));
      await t.pumpAndSettle();
      expect(find.byTooltip('全部分类'), findsOneWidget);
      expect(find.byTooltip('搜索'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(all.offset, before);
      expect(find.byTooltip('回到顶部'), findsOneWidget);
      await t.tap(action);
      await t.pumpAndSettle();
      expect(all.offset, 0);
      await t.tap(find.byTooltip('切换片源'));
      await t.pumpAndSettle();
      expect(find.text('片源C'), findsNothing);
      await t.tap(find.text('片源B'));
      await t.pumpAndSettle();
      expect(host.trees, ['A', 'B']);
      expect(find.text('B-g0'), findsOneWidget);
      await t.tap(find.text('我的'));
      await t.pumpAndSettle();
      expect(find.text('已启用 3 个'), findsOneWidget);
      expect(find.text('云端片库'), findsNothing);
      expect(
        t.getTopLeft(find.text('在看')).dy,
        lessThan(t.getTopLeft(find.text('插件管理')).dy),
      );
      expect(
        t.getTopLeft(find.text('插件管理')).dy,
        lessThan(t.getTopLeft(find.text('历史')).dy),
      );
      await t.tap(find.text('插件管理'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('dock-action')), findsNothing);
      await t.tap(find.byTooltip('返回'));
      await t.pumpAndSettle();
      expect(find.text('历史'), findsOneWidget);
    },
  );

  testWidgets(
    'Desktop return button follows the active catalog viewport and never the horizontal shelf',
    (t) async {
      final host = _Host()..length = 18;
      final plugin = (await host.list())[1];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Catalog(host: host, plugin: plugin, play: (_) {}),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(CatalogShelf), findsWidgets);
      expect(find.byTooltip('回到顶部'), findsNothing);
      await t.tap(find.byTooltip('下一页').first);
      await t.pumpAndSettle();
      expect(find.byTooltip('回到顶部'), findsNothing);
      final state = t.state<CatalogState>(find.byType(Catalog));
      state.overview.jumpTo(660);
      await t.pumpAndSettle();
      expect(find.byTooltip('回到顶部'), findsOneWidget);
      await t.tap(find.byTooltip('回到顶部'));
      await t.pumpAndSettle();
      expect(state.overview.offset, 0);
      await t.tap(find.text('栏目0'));
      await t.pumpAndSettle();
      state.grid.jumpTo(560);
      await t.pumpAndSettle();
      expect(find.byTooltip('回到顶部'), findsOneWidget);
      await t.tap(find.byTooltip('回到顶部'));
      await t.pumpAndSettle();
      expect(state.grid.offset, 0);
      expect(find.byTooltip('回到顶部'), findsNothing);
      expect(host.calls.length, lessThan(10));
    },
  );

  for (final nested in [true, false]) {
    testWidgets(
      'Single shelf keeps filters behind its title with children=$nested',
      (t) async {
        final host = _Host()
          ..groups = [
            {
              'id': 'root',
              'label': '全部短剧',
              if (nested)
                'children': [
                  {'id': 'child', 'label': '子分类'},
                ],
            },
          ];
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Catalog(
                host: host,
                plugin: (await host.list()).first,
                compact: true,
                play: (_) {},
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('全部短剧'), findsOneWidget);
        expect(find.text('子分类'), findsNothing);
        await t.tap(find.text('全部短剧'));
        await t.pumpAndSettle();
        expect(find.text('A-root'), findsOneWidget);
        expect(find.text('全部'), nested ? findsOneWidget : findsNothing);
        if (nested) {
          await t.tap(find.text('子分类'));
          await t.pumpAndSettle();
          expect(find.text('A-child'), findsOneWidget);
          await t.tap(find.text('全部'));
          await t.pumpAndSettle();
          expect(find.text('A-root'), findsOneWidget);
        }
      },
    );
  }
  testWidgets('Compact catalog at phone width', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 640);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    final host = _Host();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Catalog(
            host: host,
            plugin: (await host.list()).first,
            compact: true,
            play: (_) {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('A-cat0').hitTestable(), findsOneWidget);
    expect(find.text('2026'), findsNothing);
    expect(find.text('年份'), findsNothing);
    await t.tap(find.text('栏目0'));
    await t.pumpAndSettle();
    await t.tap(find.text('年份'));
    await t.pumpAndSettle();
    for (final year in ['2025', '2026']) {
      await t.tap(find.text(year).last);
      await t.pumpAndSettle();
    }
    expect(host.calls.last['filters'], {
      'year': ['2025', '2026'],
    });
    await t.tap(find.text('重置'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('完成'));
    await t.pumpAndSettle();
    expect(find.text('年份'), findsOneWidget);
    expect(find.text('2025'), findsNothing);
  });
  testWidgets('Catalog derives filters, retries cursors and isolates plugins', (
    t,
  ) async {
    final host = _Host();
    final key = GlobalKey<CatalogState>();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HppWorkspace(
            host: host,
            catalogKey: key,
            rail: 240,
            search: false,
            toggle: () {},
            play: (_) {},
            manage: () {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    Future<void> tap(String text) async {
      await t.tap(find.text(text).first);
      await t.pumpAndSettle();
    }

    expect(find.text('片源C'), findsNothing);
    expect(find.text('A-cat0'), findsOneWidget);
    await tap('栏目0');
    expect(find.text('热门'), findsNothing);
    await tap('子分类');
    expect(find.text('A-child'), findsOneWidget);
    await tap('2025');
    await tap('2026');
    expect(host.calls.last['filters'], {
      'year': ['2025', '2026'],
    });
    await tap('加载更多');
    expect(find.textContaining('分页失败'), findsOneWidget);
    await tap('重试');
    expect(host.calls.last['cursor'], 'opaque');
    expect(find.text('下一条'), findsOneWidget);
    expect(find.text('A-child'), findsOneWidget);
    expect(find.text('加载更多'), findsNothing);
    await t.tap(find.text('最新'));
    await t.pump();
    final pending = host.calls.last;
    expect(pending['sort'], 'new');
    await tap('片源B');
    expect(host.cancelled, contains(pending['request']));
    host.slow.complete({
      'items': [
        {'id': 'late', 'title': '迟到'},
      ],
    });
    await t.pumpAndSettle();
    expect(find.text('迟到'), findsNothing);
    expect(host.calls.where((c) => c['id'] == 'B').length, lessThan(8));
    await tap('栏目0');
    expect(find.text('热门'), findsOneWidget);
    expect(key.currentState!.back(), isTrue);
    await t.pumpAndSettle();
    await tap('片源A');
    expect(host.trees, ['A', 'B']);
    expect(find.text('A-cat0'), findsOneWidget);
  });
}
