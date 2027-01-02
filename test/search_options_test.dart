import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/features/hpp/search.dart';
import 'package:hghub/preferences.dart';
import 'package:hpp_flutter/hpp_flutter.dart';

class _Host extends Fake implements Hpp {
  int serial = 0;
  final cancelled = <String>[];
  final trends = <String>[];
  final groups = <String>[];
  Completer<Json>? delayed;
  final suggestions = <String, Completer<List<String>>>{};
  final searches = <(String, String, String?, Map<String, List<String>>)>[];
  @override
  String requestId() => 'r${++serial}';
  @override
  Future<void> cancel(String request) async {
    cancelled.add(request);
  }

  @override
  Future<List<String>> searchSuggestions(
    String id,
    String query,
    String request,
  ) {
    final result = Completer<List<String>>();
    suggestions[query] = result;
    return result.future;
  }

  @override
  Future<List<String>> searchTrending(String id, String request) async {
    trends.add(id);
    if (id == 'bad') throw PluginFailure({'code': 'TIMEOUT', 'message': '超时'});
    return [' 热词$id ', '热词$id', ''];
  }

  @override
  Future<List<Json>> searchFilters(String id, String request) async {
    groups.add(id);
    return [
      {
        'id': 'region',
        'label': '地区',
        'options': [
          {'id': 'a', 'label': '甲地'},
          {'id': 'b', 'label': '乙地'},
        ],
      },
      {
        'id': 'genre',
        'label': '类型',
        'multiple': true,
        'options': [
          {'id': 'x', 'label': '剧情'},
          {'id': 'y', 'label': '科幻'},
        ],
      },
    ];
  }

  @override
  Future<Json> search(
    String id,
    String query,
    String request, {
    String? cursor,
    Map<String, List<String>> filters = const {},
  }) async {
    searches.add((id, query, cursor, filters));
    if (delayed case final page?) return page.future;
    return {
      'items': [
        {'id': cursor ?? 'first', 'title': '作品$id'},
      ],
      if (cursor == null) 'next': 'opaque',
    };
  }
}

void main() {
  Plugin plugin(String id, {String revision = '1'}) => Plugin({
    'meta': {'id': id, 'name': '来源$id'},
    'revision': revision,
    'enabled': true,
    'status': 'ready',
    'methods': [
      'search.search',
      if (id != 'plain') ...[
        'search.trending',
        'search.suggest',
        'search.getFilters',
      ],
    ],
  });
  late _Host host;
  setUp(() {
    host = _Host();
    preferences.set('searchHistory', <String>[]);
  });
  Widget screen(
    List<Plugin> sources, {
    bool mobile = false,
    bool active = true,
  }) => MaterialApp(
    home: Scaffold(
      body: SizedBox(
        width: mobile ? 360 : 760,
        child: SourceSearch(
          hpp: host,
          plugins: sources,
          active: active,
          play: (_) {},
          onBack: mobile ? () {} : null,
        ),
      ),
    ),
  );
  testWidgets('Only the current single source receives debounced input', (
    t,
  ) async {
    await t.pumpWidget(screen([plugin('a')]));
    await t.pumpAndSettle();
    expect(find.text('热词a'), findsOneWidget);
    final field = find.byType(TextField);
    await t.enterText(field, '初');
    await t.pump(const Duration(milliseconds: 240));
    await t.enterText(field, '初夏');
    await t.pump(const Duration(milliseconds: 300));
    expect(host.suggestions.keys, ['初夏']);
    final old = 'r${host.serial}';
    await t.enterText(field, '盛夏');
    expect(host.cancelled, contains(old));
    await t.pump(const Duration(milliseconds: 300));
    host.suggestions['盛夏']!.complete(['夏夜']);
    await t.pumpAndSettle();
    host.suggestions['初夏']!.complete(['过期']);
    await t.pumpAndSettle();
    expect(find.text('过期'), findsNothing);
    expect(host.searches, isEmpty);
    await t.tap(find.text('夏夜'));
    await t.pumpAndSettle();
    expect(host.searches.single.$2, '夏夜');
    expect(find.text('搜索联想'), findsNothing);
    expect(preferences.searchHistory, ['夏夜']);
  });

  testWidgets(
    'Multiple sources isolate trends, no cross-source suggestion or filters',
    (t) async {
      await t.pumpWidget(screen([plugin('a'), plugin('bad'), plugin('plain')]));
      await t.pumpAndSettle();
      expect(host.trends, ['a', 'bad']);
      expect(find.textContaining('超时'), findsOneWidget);
      expect(host.groups, isEmpty);
      await t.enterText(find.byType(TextField), '输入');
      await t.pump(const Duration(milliseconds: 500));
      expect(host.suggestions, isEmpty);
      await t.tap(find.text('热词a'));
      await t.pumpAndSettle();
      expect(host.searches.map((v) => v.$1), ['a', 'bad', 'plain']);
      expect(host.searches.every((v) => v.$4.isEmpty), isTrue);
    },
  );

  testWidgets('Changing revision and leaving search cancel suggestions', (
    t,
  ) async {
    final field = find.byType(TextField);
    await t.pumpWidget(screen([plugin('a')]));
    await t.enterText(field, '之前');
    await t.pump(const Duration(milliseconds: 320));
    await t.pumpWidget(screen([plugin('a', revision: '2')]));
    host.suggestions['之前']!.complete(['迟到']);
    await t.pumpAndSettle();
    expect(find.text('迟到'), findsNothing);
    expect(host.cancelled, hasLength(1));
    await t.enterText(field, '之后');
    await t.pumpWidget(screen([plugin('a', revision: '2')], active: false));
    await t.pump(const Duration(milliseconds: 400));
    expect(host.suggestions.keys, ['之前']);
  });

  testWidgets(
    'Filter changes discard late pages and never leak across sources',
    (t) async {
      await t.pumpWidget(screen([plugin('a')]));
      await t.pumpAndSettle();
      final page = host.delayed = Completer<Json>();
      await t.tap(find.text('热词a'));
      await t.pump();
      final request = 'r${host.serial}';
      host.delayed = null;
      for (final label in ['筛选', '甲地', '应用']) {
        await t.tap(find.text(label));
        await t.pump(const Duration(milliseconds: 400));
        await t.pump();
      }
      await t.pumpAndSettle();
      expect(host.cancelled, contains(request));
      page.complete({
        'items': [
          {'id': 'old', 'title': '过期结果'},
        ],
      });
      await t.pumpAndSettle();
      expect(find.text('过期结果'), findsNothing);
      expect(find.text('作品a'), findsOneWidget);
      await t.pumpWidget(screen([plugin('plain')]));
      await t.pumpAndSettle();
      expect(find.text('筛选'), findsNothing);
      await t.enterText(find.byType(TextField), '新来源');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(host.searches.last.$4, isEmpty);
      expect(host.searches.last.$1, 'plain');
    },
  );

  for (final mobile in [true, false]) {
    testWidgets('Filters apply once, page with IDs and reset, mobile=$mobile', (
      t,
    ) async {
      Future<void> tap(String text) async {
        await t.tap(find.text(text));
        await t.pumpAndSettle();
      }

      await t.pumpWidget(screen([plugin('a')], mobile: mobile));
      await t.pumpAndSettle();
      await tap('热词a');
      await tap('筛选');
      await tap('甲地');
      await tap('乙地');
      await tap('剧情');
      await tap('科幻');
      expect(host.searches, hasLength(1));
      await tap('应用');
      expect(host.searches, hasLength(2));
      expect(host.searches.last.$4, {
        'region': ['b'],
        'genre': ['x', 'y'],
      });
      await tap('来源a');
      await tap('加载更多');
      expect(host.searches.last.$3, 'opaque');
      expect(host.searches.last.$4, host.searches[1].$4);
      await tap('筛选');
      await t.tap(find.text('全部').first);
      await t.pumpAndSettle();
      await tap('取消');
      expect(host.searches, hasLength(3));
      await tap('重置');
      expect(host.searches.last.$3, isNull);
      expect(host.searches.last.$4, isEmpty);
    });
  }
}
