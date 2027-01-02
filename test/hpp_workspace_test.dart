import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/features/hpp/plugin_center.dart';
import 'package:hghub/features/hpp/search.dart';
import 'package:hghub/preferences.dart';
import 'package:hpp_flutter/hpp_flutter.dart';

class _Host extends Fake implements Hpp {
  @override
  Future<PluginGroups> pluginGroups() async => const PluginGroups();
  final removed = <String>[];
  final calls = <String>[];
  final queries = <String>[];
  int serial = 0;
  @override
  String requestId() => 'req-${++serial}';
  @override
  Future<Json> updateState() async => {'subscriptions': [], 'items': []};
  @override
  Future<void> remove(String id) async {
    removed.add(id);
  }

  @override
  Future<Json> search(
    String id,
    String query,
    String request, {
    String? cursor,
    Map<String, List<String>> filters = const {},
  }) async {
    calls.add(id);
    queries.add(query);
    if (id == 'b' && calls.where((v) => v == 'b').length == 1) {
      throw PluginFailure({'code': 'TIMEOUT', 'message': '请求超时'});
    }
    return {
      'items': [
        for (var i = 0; i < 5; i++)
          {'id': '$cursor-$i', 'title': '$id-$cursor-$i'},
      ],
      if (cursor == null) 'next': 'more',
    };
  }
}

void main() {
  final plugins = [
    for (final id in ['a', 'b', 'c'])
      Plugin({
        'meta': {
          'id': id,
          'name': '来源$id',
          'kind': 'source',
          'version': '1.0.0',
          'author': '',
          'description': '',
        },
        'methods': ['search.search'],
        'status': 'ready',
        'enabled': true,
      }),
  ];
  test('Mobile source order survives reopening', () {
    final dir = Directory.systemTemp.createTempSync('hghub-order-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final prefs = Preferences()..open(dir.path);
    prefs.set('mobileOrder', ['b', 'a']);
    expect((Preferences()..open(dir.path)).mobileOrder, ['b', 'a']);
  });

  test('Recent searches survive reopening in newest-first order', () {
    final dir = Directory.systemTemp.createTempSync('hghub-search-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final prefs = Preferences()..open(dir.path);
    for (var i = 0; i < 22; i++) {
      prefs.rememberSearch('词$i');
    }
    prefs.rememberSearch('词2');
    final restored = Preferences()..open(dir.path);
    expect(restored.searchHistory, ['词2', for (var i = 21; i > 2; i--) '词$i']);
  });

  for (final mobile in [true, false]) {
    testWidgets('Recent searches replay, delete and clear, mobile=$mobile', (
      t,
    ) async {
      final host = _Host();
      preferences.set('searchHistory', <String>[]);
      addTearDown(() => preferences.set('searchHistory', <String>[]));
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: mobile ? 320 : 740,
              child: SourceSearch(
                hpp: host,
                plugins: [plugins.first],
                play: (_) {},
                onBack: mobile ? () {} : null,
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      for (final term in ['  ', '  电影  ', '剧集']) {
        await t.enterText(find.byType(TextField), term);
        await t.testTextInput.receiveAction(TextInputAction.search);
        await t.pumpAndSettle();
        await tap(find.byTooltip('清除搜索内容'));
      }
      expect(host.queries, ['电影', '剧集']);
      expect(preferences.searchHistory, ['剧集', '电影']);
      await tap(find.text('电影'));
      expect(host.queries.last, '电影');
      expect(preferences.searchHistory, ['电影', '剧集']);
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        '电影',
      );
      await tap(find.byTooltip('清除搜索内容'));
      await tap(find.byTooltip('删除搜索记录「电影」'));
      expect(preferences.searchHistory, ['剧集']);
      await tap(find.text('清空'));
      await tap(find.text('取消'));
      expect(preferences.searchHistory, ['剧集']);
      await tap(find.text('清空'));
      await tap(find.text('确认清空'));
      expect(preferences.searchHistory, isEmpty);
      expect(find.text('输入片名搜索'), findsOneWidget);
      expect(host.queries, ['电影', '剧集', '电影']);
    });
  }
  testWidgets(
    'Source rows page independently and retry only the failed source',
    (t) async {
      final h = _Host();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 610,
              child: SourceSearch(
                hpp: h,
                plugins: plugins.take(2).toList(),
                play: (_) {},
              ),
            ),
          ),
        ),
      );
      await t.enterText(find.byType(TextField), 'test');
      expect(h.calls, isEmpty);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.textContaining('请求超时'), findsOneWidget);
      expect(find.text('a-null-0'), findsOneWidget);
      Rect card(int i) =>
          t.getRect(find.byKey(ValueKey<(String, dynamic)>(('a', 'null-$i'))));
      expect(card(1).left - card(0).right, closeTo(22, .1));
      expect(t.getTopLeft(find.text('来源a')).dx, closeTo(card(0).left, .1));
      expect(
        t.getTopRight(find.textContaining('个结果')).dx,
        closeTo(card(3).right, .1),
      );
      expect(
        card(0).top - t.getBottomLeft(find.text('来源a')).dy,
        greaterThanOrEqualTo(10),
      );
      await t.tap(find.byTooltip('下一页').first);
      await t.pumpAndSettle();
      expect(find.text('a-null-4'), findsOneWidget);
      await t.tap(find.text('重试'));
      await t.pumpAndSettle();
      expect(h.calls, ['a', 'b', 'b']);
      expect(find.text('b-null-0'), findsOneWidget);
      await t.tap(find.byTooltip('下一页').first);
      await t.pumpAndSettle();
      expect(find.text('a-more-3'), findsOneWidget);
      await t.tap(find.text('来源a'));
      await t.pumpAndSettle();
      expect(find.text('来源b'), findsNothing);
      await t.tap(find.text('来源a'));
      await t.pumpAndSettle();
      expect(find.text('a-more-3'), findsOneWidget);
    },
  );
  testWidgets('Mobile search restores shelves after paging a source', (
    t,
  ) async {
    final host = _Host();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 460,
            child: SourceSearch(
              hpp: host,
              plugins: plugins,
              play: (_) {},
              onBack: () {},
            ),
          ),
        ),
      ),
    );
    await t.enterText(find.byType(TextField), 'test');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(find.byTooltip('下一页'), findsNothing);
    expect(t.getTopLeft(find.text('a-null-0')).dx, 14);
    final resultsScroll = find.byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    );
    await t.scrollUntilVisible(
      find.text('重试'),
      200,
      scrollable: resultsScroll,
    );
    await t.tap(find.text('重试'));
    await t.pumpAndSettle();
    expect(host.calls, ['a', 'b', 'c', 'b']);
    t.state<SourceSearchState>(find.byType(SourceSearch)).scroll.jumpTo(0);
    await t.pumpAndSettle();
    await t.drag(find.text('a-null-0'), const Offset(-200, 0));
    await t.pumpAndSettle();
    final left = t.getTopLeft(find.text('a-null-4')).dx;
    expect(left, lessThan(360));
    await t.tap(find.text('来源a'));
    await t.pumpAndSettle();
    expect(find.text('来源b'), findsNothing);
    Rect card(int i) =>
        t.getRect(find.byKey(ValueKey<(String, dynamic)>(('a', 'null-$i'))));
    expect(card(0).left, 14);
    expect(card(1).left - card(0).right, closeTo(8, .1));
    expect(card(3).top - card(0).bottom, closeTo(12, .1));
    expect(card(0).height, closeTo(card(0).width * 1.4 + 30, .1));
    await t.drag(find.text('a-null-0'), const Offset(0, -150));
    await t.pumpAndSettle();
    await t.tap(find.text('加载更多'));
    await t.pumpAndSettle();
    expect(host.calls, ['a', 'b', 'c', 'b', 'a']);
    expect(find.text('a-more-0'), findsOneWidget);
    expect(
      t.state<SourceSearchState>(find.byType(SourceSearch)).closeExpanded(),
      isTrue,
    );
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('a-null-4')).dx, closeTo(left, .1));
    expect(find.text('来源b'), findsOneWidget);
  });
  testWidgets(
    'Drag grip reorders, long press and confirm removes selected plugins only',
    (t) async {
      final h = _Host();
      List<Plugin>? order;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PluginCenter(
              hpp: h,
              plugins: plugins,
              reload: () async {},
              rail: 238,
              toggle: () {},
              reorder: (list) => order = list,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.drag(
        find.byType(ReorderableDragStartListener).first,
        const Offset(0, 106),
      );
      await t.pumpAndSettle();
      expect(order?.first.id, 'b');
      await t.longPress(find.text('来源b').first);
      await t.pumpAndSettle();
      await t.tap(find.text('来源c').first);
      await t.pumpAndSettle();
      await t.tap(find.text('批量移除'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(h.removed, isEmpty);
      await t.tap(find.text('确认移除'));
      await t.pumpAndSettle();
      expect(h.removed, ['b', 'c']);
    },
  );
}
