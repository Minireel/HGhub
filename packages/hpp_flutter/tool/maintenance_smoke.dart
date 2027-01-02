import 'dart:io';

import 'package:hpp_flutter/hpp_flutter.dart';

import 'smoke.dart' show check;

Future<void> main() async {
  final root = await Directory.systemTemp.createTemp('hg-maint-');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final base = 'http://127.0.0.1:${server.port}';
  server.listen((r) {
    r.response.write('fixture');
    r.response.close();
  });
  final h = await Hpp.open(
    root.path,
    library: File('rust/target/release/hpp_flutter.dll').absolute.path,
    formats: ['progressive'],
  );
  try {
    await h.setStrict(false);
    await h.setProxy('off', '');
    final p = await h.importCode('''
 export const meta={id:'test.source',name:'Fixture',version:'1.0.0',protocol:1,allowInsecureHttp:true};
 export default hg=>({
 feed:{list(){return {items:[{id:'work',title:'Work'}]}}},
 media:{
 async getDetail({id}){
 if(id==='bad')throw new hg.PluginError("NOT_FOUND","missing");
 return {id,title:'Work',playlists:[{id:'p',episodes:[{id:'e',index:1,locked:id==='locked'}]}]};},
 resolvePlayback(){return {streams:[{url:'$base/file',format:'progressive'}]}}},
 live:{getGroups(){return [{id:'g',label:'Group'}]},listChannels(){return {items:[{id:'c',name:'Channel'}]}},
 resolve(){return {streams:[{url:'$base/file',format:'progressive',live:true}]}}},
 search:{async search({query}){
 if(query==='write'){
 await hg.storage.set('account','signed-in');
 await hg.storage.set('expired','x'.repeat(1024),{ttlSec:0});
 }
 const result=await hg.http.fetch({url:'$base/data',cache:{ttlSec:60},credentials:'omit'});
 return {items:[{id:'r',title:(await hg.storage.get('account'))+':'+result.fromCache}]};}}
 });
 ''', installOnly: false);
    check(p.data['error'] == null, 'install ${p.data}');
    Future<List<Json>> run([String? media]) =>
        h.selfTest(p.id, h.requestId(), mediaId: media);
    final ok = await run();
    check(
      ok.length == 3 && ok.every((r) => r['status'] == 'pass'),
      'self test $ok',
    );
    check((await run('locked'))[1]['status'] == 'skip', 'locked episode');
    check((await run('bad'))[1]['status'] == 'fail', 'failure');
    check((await h.library()).isEmpty, 'self test wrote history');
    final resolver = await h.importCode('''
 export const meta={id:'test.resolver',name:'Fixture',version:'1.0.0',protocol:1,kind:'resolver',matches:['player.example']};
 export default hg=>({resolver:{resolve(){return {streams:[{url:'https://media.example/movie.mp4',format:'progressive'}]}}}});
 ''', installOnly: false);
    check(
      (await h.selfTest(resolver.id, h.requestId())).last['status'] == 'input',
      'resolver missing input',
    );
    check(
      (await h.selfTest(
            resolver.id,
            h.requestId(),
            url: 'https://player.example/watch',
          )).last['status'] ==
          'pass',
      'resolver',
    );
    Future<String> search(String query) async =>
        (await h.search(p.id, query, h.requestId()))['items'][0]['title'];
    check(await search('write') == 'signed-in:false', 'write');
    check(await search('check') == 'signed-in:true', 'cache hit');
    await h.setStrict(true);
    try {
      await search('check');
      throw StateError('strict mode reused an HTTP response');
    } on PluginFailure catch (error) {
      check(error.code == 'NETWORK', 'unexpected block: $error');
    }
    await h.setStrict(false);
    check(await search('check') == 'signed-in:true', 'HTTP not restored');
    final media = await h.prepare(
      EpisodeKey(p.id, 'work', 'p', 'e'),
      h.requestId(),
    );
    await h.activity(media, true);
    await h.favorite(p.id, {'id': 'work', 'title': 'Work'}, true);
    final usage = await h.storageUsage();
    check(
      usage['expired'] == 1 && usage['http'] > 0 && usage['library'] > 0,
      'usage $usage',
    );
    final cleared = await h.clearCache();
    check(
      cleared['disk'] < usage['disk'] &&
          cleared['http'] == 0 &&
          cleared['expired'] == 0,
      'cleanup $cleared',
    );
    check(
      await search('check') == 'signed-in:false',
      'persistent data lost or cache survived',
    );
    check((await h.library()).single['favorite'] == true, 'favorite lost');
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      final response = await (await client.getUrl(Uri.parse(media['url'])))
          .close();
      check(response.statusCode == 200, 'active session lost');
      await response.drain<void>();
    } finally {
      client.close(force: true);
    }
    await h.release(media['sessionId']);
    stdout.writeln('Self test, cache and storage passed: $usage -> $cleared');
  } finally {
    h.dispose();
    await server.close(force: true);
    await root.delete(recursive: true);
  }
}
