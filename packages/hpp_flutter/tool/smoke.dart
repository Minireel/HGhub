import 'dart:io';

import 'package:hpp_flutter/hpp_flutter.dart';

void check(bool ok, String reason) {
  if (!ok) throw StateError(reason);
}

Future<void> main(List<String> args) async {
  final root = await Directory.systemTemp.createTemp('hghub-smoke-');
  Future<Hpp> open() => Hpp.open(
    root.path,
    library: File('rust/target/release/hpp_flutter.dll').absolute.path,
  );
  final host = await open();
  try {
    final preview = await host.preview([
      File('../../examples/plugin-hello.js').absolute.path,
    ], host.requestId());
    final report = await host.install(
      preview['token'],
      [preview['items'].single['key']],
      host.requestId(),
      installOnly: true,
    );
    check(report.single['error'] == null, 'import: $report');
    final plugin = (await host.list()).single;
    check(!plugin.enabled, 'installOnly');
    await host.enable(plugin.id, true);
    check(
      (await host.list()).single.supports('search.search'),
      'search capability',
    );
    final item = (await host.search(
      plugin.id,
      '示例',
      host.requestId(),
    ))['items'].single;
    final detail = await host.detail(plugin.id, item['id'], host.requestId());
    final playlist = detail['playlists'].single;
    final key = EpisodeKey(
      plugin.id,
      item['id'],
      playlist['id'],
      playlist['episodes'].single['id'],
    );
    try {
      await host.prepare(key, host.requestId());
      throw StateError('expected INVALID_ARGUMENT');
    } on PluginFailure catch (e) {
      check(e.code == 'INVALID_ARGUMENT', e.toString());
    }
    final url = args.isEmpty
        ? 'https://media.example.invalid/test.mp4'
        : args.single;
    await host.set(plugin.id, 'videoUrl', url);
    final media = await host.prepare(key, host.requestId());
    final uri = Uri.parse(media['url']);
    check(uri.host == '127.0.0.1', 'media must be local');
    await host.activity(media, true);
    await host.remember(plugin.id, item);
    await host.save(key, 2.25, 12, false);
    await host.favorite(plugin.id, item, true);
    await host.setStrict(true);
    await host.setPolicy({'checkOnStartup': true, 'autoInstall': false});
    await host.setProxy('off', '');
    final http = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      if (args.isNotEmpty) {
        final request = await http.getUrl(uri);
        request.headers.set('range', 'bytes=0-127');
        final response = await request.close();
        final size = await response.fold<int>(0, (n, b) => n + b.length);
        check(
          response.statusCode == 206 && size == 128,
          'range ${response.statusCode}, $size',
        );
      }
      final refreshed = await host.refresh(media, host.requestId());
      check(refreshed['version'] > media['version'], 'version');
      await host.release(media['sessionId']);
      final ended = await (await http.getUrl(Uri.parse(refreshed['url'])))
          .close();
      check(ended.statusCode >= 400, 'release');
      await ended.drain<void>();
    } finally {
      http.close(force: true);
    }
    host.dispose();
    final again = await open();
    try {
      check(
        (await again.settings(plugin.id))['videoUrl'] == url,
        'settings lost',
      );
      check(
        (await again.progress(key))?['positionSec'] == 2.25,
        'progress lost',
      );
      check(await again.strict(), 'strict setting lost');
      check((await again.proxy())['mode'] == 'off', 'proxy setting lost');
      check(
        (await again.updateState())['policy']['checkOnStartup'] == true,
        'policy lost',
      );
      final entries = await again.library();
      check(entries.single['favorite'] == true, 'favorite lost');
      check(
        entries.single['lastProgress']['positionSec'] == 2.25,
        'history lost',
      );
      await again.removeHistory(entries);
      final entry = await again.entry(plugin.id, item['id']);
      check(
        entry?['favorite'] == true && entry?['lastProgress'] == null,
        'history removal affected favorites',
      );
      await again.remove(plugin.id);
      final slow = File('${root.path}/slow.js');
      await slow.writeAsString('''
 export const meta={id:"slow",name:"Slow",version:"1.0.0",protocol:1};
 export default ()=>({
   search:{async search(){await new Promise(r=>setTimeout(r,5000));return {items:[]};}},
   media:{getDetail(){},resolvePlayback(){}}
 });
 ''');
      final delayed = await again.preview([slow.path], again.requestId());
      await again.install(delayed['token'], [
        delayed['items'].single['key'],
      ], again.requestId());
      final id = again.requestId();
      final result = again
          .search('slow', 'test', id)
          .then(
            (_) => 'success',
            onError: (Object e) => (e as PluginFailure).code,
          );
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await again.cancel(id);
      check(
        await result.timeout(const Duration(seconds: 2)) == 'CANCELLED',
        'cancel failed',
      );
      await again.remove('slow');
      check((await again.list()).isEmpty, 'remove');
    } finally {
      again.dispose();
    }
    stdout.writeln('HPP smoke passed');
  } finally {
    await root.delete(recursive: true);
  }
}
