import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/features/hpp/plugin_center.dart';
import 'package:hghub/features/hpp/plugin_tools.dart';
import 'package:hpp_flutter/hpp_flutter.dart';

class _Host extends Fake implements Hpp {
  @override
  Future<PluginGroups> pluginGroups() async => const PluginGroups();
  int serial = 0;
  @override
  Future<List<Json>> selfTest(
    String id,
    String request, {
    String? mediaId,
    String? channelId,
    String? url,
  }) async => [
    {
      'name': '点播',
      'status': mediaId == 'sample' ? 'pass' : 'input',
      'detail': mediaId ?? '需要作品 ID',
    },
  ];
  String route = 'a';
  Json? user;
  final submitted = <Map<String, String>>[];
  final web = Completer<Json>();
  String? cancelled;
  final routes = [
    {'id': 'a', 'label': '主站', 'url': 'https://a.example'},
    {'id': 'b', 'label': '备用', 'url': 'https://b.example'},
  ];
  Plugin get plugin => Plugin({
    'meta': {
      'name': '测试源',
      'id': 'p',
      'kind': 'source',
      'author': '',
      'version': '1',
      'description': '',
    },
    'enabled': true,
    'status': 'ready',
    'methods': [
      'media.resolvePlayback',
      'endpoints.list',
      'auth.getMethods',
      'auth.submit',
      'auth.logout',
      'auth.getProfile',
      'ui.getActions',
      'ui.submit',
    ],
    'endpoint': routes.firstWhere((r) => r['id'] == route),
  });
  @override
  Future<Json> updateState() async => {'subscriptions': [], 'items': []};
  @override
  Future<List<Plugin>> list() async => [plugin];
  @override
  String requestId() => 'r${++serial}';
  @override
  Future<void> cancel(String request) async {
    cancelled = request;
  }

  @override
  Future<List<Json>> endpoints(
    String id,
    String request, {
    bool refresh = false,
  }) async => routes;
  @override
  Future<List<Json>> probe(String id, String request) async => [
    for (final r in routes) {...r, 'latencyMs': 12, 'ok': true, 'status': 200},
  ];
  @override
  Future<Plugin> setEndpoint(String id, String endpoint) async {
    route = endpoint;
    return plugin;
  }

  @override
  Future<Json?> profile(String id, String request) async => user;
  @override
  Future<void> logout(String id, String request) async {
    user = null;
  }

  @override
  Future<Json> authMethods(String id, String request) async => {
    'methods': [
      {'id': 'web', 'label': '网页登录'},
      {
        'id': 'password',
        'label': '使用密码',
        'form': {
          'fields': [
            {'key': 'pwd', 'type': 'password', 'required': true, 'label': '密码'},
            {'key': 'step', 'type': 'hidden', 'value': '1'},
          ],
        },
      },
    ],
  };
  @override
  Future<Json> submit(
    String id,
    String kind,
    String action,
    Map<String, String> values,
    String request,
  ) async {
    if (action == 'web') return web.future;
    submitted.add(values);
    if (submitted.length == 1) {
      throw PluginFailure({'code': 'AUTH_INVALID', 'message': '验证失败'});
    }
    if (values['step'] == '1') {
      return {
        'status': 'next',
        'form': {
          'submitLabel': '完成登录',
          'fields': [
            {'key': 'step', 'type': 'hidden', 'value': '2'},
            {'key': 'otp', 'type': 'otp', 'label': '短信码', 'required': true},
          ],
        },
      };
    }
    user = {'name': '已登入用户', 'id': 'u'};
    return {'status': 'ok', 'user': user};
  }
}

void main() {
  testWidgets(
    'Windows plugin tools use declared endpoints and scoped auth steps',
    (t) async {
      final h = _Host();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PluginCenter(
              hpp: h,
              plugins: [h.plugin],
              reload: () async {},
              reorder: (_) {},
              rail: 240,
              toggle: () {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(String label) async {
        final target = find.text(label).last;
        await Scrollable.ensureVisible(t.element(target), alignment: .5);
        await t.pump();
        await t.tap(target);
        await t.pumpAndSettle();
      }

      expect(find.text('插件操作'), findsOneWidget);
      await tap('插件自检');
      await tap('开始自检');
      expect(find.text('缺少输入'), findsOneWidget);
      await t.enterText(find.byType(TextField).last, 'sample');
      await tap('重新自检');
      expect(find.text('通过'), findsOneWidget);
      await tap('关闭');
      await tap('站点线路');
      await tap('检测线路');
      expect(find.textContaining('HTTP 200'), findsNWidgets(2));
      expect(h.route, 'a');
      await tap('备用');
      expect(h.route, 'b');
      await tap('关闭');
      await tap('插件账号');
      await tap('使用密码');
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, '提交'))
            .onPressed,
        isNull,
      );
      final authField = find.descendant(
        of: find.byType(PluginTools),
        matching: find.byType(TextFormField),
      );
      await t.enterText(authField, 'fixture');
      await t.pumpAndSettle();
      await tap('提交');
      expect(find.textContaining('验证失败'), findsOneWidget);
      await tap('提交');
      await t.enterText(authField, '123');
      await t.pumpAndSettle();
      await tap('完成登录');
      expect(h.submitted.last, {'pwd': 'fixture', 'step': '2', 'otp': '123'});
      expect(find.text('已登入用户'), findsOneWidget);
      await tap('退出登录');
      await t.tap(find.text('网页登录'));
      await t.pump();
      await tap('取消');
      expect(h.cancelled, isNotNull);
      h.web.completeError(
        PluginFailure({'code': 'CANCELLED', 'message': '取消'}),
      );
      await t.pumpAndSettle();
    },
  );
}
