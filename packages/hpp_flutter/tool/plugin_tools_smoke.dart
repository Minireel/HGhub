import 'dart:io';

import 'package:hpp_flutter/hpp_flutter.dart';

import 'smoke.dart' show check;

Future<void> main(List<String> args) async {
  final directory = await Directory.systemTemp.createTemp('hg-tools-');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((r) => r.response.close());
  final host = await Hpp.open(
    directory.path,
    library: File('rust/target/release/hpp_flutter.dll').absolute.path,
  );
  try {
    await host.setProxy('off', '');
    await host.setStrict(false);
    final base = 'http://127.0.0.1:${server.port}';
    final source = await File('../../rust/hpp/tests/fixtures/forms.js')
        .readAsString();
    final plugin = await host.importCode(
      source.replaceAll('__FIXTURE_BASE__', base).replaceFirst(
        '    media: {',
        '''
    endpoints: { list({refresh}) { hg.log.info("routes");return refresh?[{id:"b",url:"http://localhost:${server.port}"}]:[{id:"a",url:"$base"},{id:"b",url:"http://localhost:${server.port}"}]; } },
    media: {''',
      ),
      installOnly: false,
    );
    final id = plugin.id;
    check(plugin.data['error'] == null, 'install: ${plugin.data['error']}');
    final list = await host.endpoints(id, host.requestId());
    check(list.length == 2, 'routes');
    final results = await host.probe(id, host.requestId());
    check(results.first['ok'] == true, 'probe $results');
    check(
      (await host.list()).single.data['endpoint']['id'] == 'a',
      'probe changed selection',
    );
    check(
      (await host.setEndpoint(id, 'b')).data['endpoint']['id'] == 'b',
      'switch',
    );
    await host.setEndpoint(id, 'a');
    check(
      (await host.endpoints(id, host.requestId(), refresh: true)).length == 1,
      'refresh',
    );
    check(
      (await host.list()).single.data['endpoint']['id'] == 'b',
      'default fallback',
    );
    check((await host.logs(id)).isNotEmpty, 'logs');
    check(
      (await host.authMethods(id, host.requestId()))['methods'].length == 2,
      'methods',
    );
    final values = {
      'account': 'viewer',
      'password': 'synthetic-password',
      'challenge': 'first',
    };
    final step = await host.submit(
      id,
      'auth',
      'password',
      values,
      host.requestId(),
    );
    check(step['status'] == 'next', 'step');
    values.addAll({
      'challenge': 'second',
      'otp': '123456',
      'captcha': 'HGhub',
      'region': 'local',
      'number': '12.5',
      'email': 'viewer@example.com',
    });
    await host.submit(id, 'auth', 'password', values, host.requestId());
    check(await host.profile(id, host.requestId()) != null, 'login');
    check((await host.actions(id, host.requestId())).isNotEmpty, 'actions');
    check(
      (await host.submit(id, 'ui', 'alias', {
            'alias': 'test',
          }, host.requestId()))['status'] ==
          'next',
      'action',
    );
    await host.submit(id, 'ui', 'alias', {
      'alias': 'test',
      'confirm': 'yes',
    }, host.requestId());
    await host.logout(id, host.requestId());
    check(await host.profile(id, host.requestId()) == null, 'logout');
    stdout.writeln('Endpoints, logs, auth and actions passed');
    await host.setStrict(true);
    if (args.contains('--webview')) {
      final web = await host.importCode(
        await File('../../rust/hpp/tests/fixtures/web_login.js').readAsString(),
        installOnly: false,
      );
      check(
        (await host.authMethods(
          web.id,
          host.requestId(),
        ))['methods'].isNotEmpty,
        'WebView2 unavailable',
      );
      final request = host.requestId();
      final result = host
          .submit(web.id, 'auth', 'open', {}, request)
          .then(
            (_) => 'unexpected',
            onError: (Object e) => (e as PluginFailure).code,
          );
      await Future<void>.delayed(const Duration(seconds: 4));
      await host.cancel(request);
      final code = await result;
      check(code == 'CANCELLED', 'web login $code');
      stdout.writeln('WebView2 advertised, login cancelled');
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  } finally {
    host.dispose();
    await server.close(force: true);
    await directory.delete(recursive: true);
  }
}
