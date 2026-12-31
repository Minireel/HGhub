import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/features/hpp/catalog.dart';
import 'package:hghub/features/hpp/workspace.dart';
import 'package:hpp_flutter/hpp_flutter.dart';

class _Host extends Fake implements Hpp {
  int serial = 0;
  final trees = <String>[];
  final calls = <Json>[];
  final cancelled = <String>[];
  final slow = Completer<Json>();
  bool failed = false;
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
    return [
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
        {'id': 'a', 'title': '$id-$category'},
        if (cursor != null) {'id': 'b', 'title': '下一条'},
      ],
    };
  }
}

void main() {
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
