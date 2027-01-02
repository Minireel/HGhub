import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:hpp_flutter/hpp_flutter.dart';

import 'smoke.dart' show check;

Future<void> expectPluginFailure(
  Future<Object?> operation,
  String code,
  String reason,
) async {
  try {
    await operation;
    throw StateError('expected $code: $reason');
  } on PluginFailure catch (error) {
    check(error.code == code, '$reason: ${error.code}');
  }
}

Future<int> fetchStatus(
  HttpClient client,
  String url, {
  Map<String, String> headers = const {},
}) async {
  final request = await client.getUrl(Uri.parse(url));
  for (final entry in headers.entries) {
    request.headers.set(entry.key, entry.value);
  }
  final response = await request.close();
  final status = response.statusCode;
  await response.drain<void>();
  return status;
}

Future<void> main(List<String> args) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final base = 'http://127.0.0.1:${server.port}';
  final serving = server.forEach((request) async {
    final path = request.uri.path;
    if (path == '/subtitle.vtt') {
      request.response
        ..headers.contentType = ContentType('text', 'vtt', charset: 'utf-8')
        ..write('WEBVTT\n\n00:00.000 --> 00:02.000\nSimulation\n');
    } else if (path == '/subtitle.srt') {
      if (request.headers.value('X-Subtitle-Token') != 'simulation') {
        request.response.statusCode = HttpStatus.forbidden;
      } else {
        request.response
          ..headers.contentType = ContentType('text', 'plain', charset: 'utf-8')
          ..write('1\n00:00:00,000 --> 00:00:02,000\n模拟字幕\n');
      }
    } else if (path == '/cover.svg') {
      request.response
        ..headers.contentType = ContentType('image', 'svg+xml')
        ..write(
          '<svg xmlns="http://www.w3.org/2000/svg" width="2" height="2"><rect width="2" height="2" fill="red"/></svg>',
        );
    } else if (path == '/probe') {
      request.response.write('ok');
    } else if (path == '/clip.mp4' ||
        path == '/clip-a.mp4' ||
        path == '/clip-b.mp4') {
      final bytes = utf8.encode('synthetic media bytes');
      request.response
        ..headers.contentType = ContentType('video', 'mp4')
        ..add(bytes);
    } else {
      request.response.statusCode = HttpStatus.notFound;
    }
    await request.response.close();
  });

  final root = await Directory.systemTemp.createTemp('hghub-parity-');
  final library = File(
    args.isEmpty
        ? 'packages/hpp_flutter/rust/target/release/hpp_flutter.dll'
        : args.single,
  ).absolute.path;
  var host = await Hpp.open(root.path, library: library);
  try {
    await host.setStrict(false);
    final http = HttpClient()..findProxy = (_) => 'DIRECT';
    final source = await File('tools/plugin-dev/simulation.js').readAsString();
    final plugin = await host.importCode(
      source.replaceAll('__FIXTURE_BASE__', base),
      installOnly: false,
    );
    check(plugin.enabled, 'simulation plugin enabled');

    final methods = await host.authMethods(plugin.id, host.requestId());
    final auth = (methods['methods'] as List).cast<Json>().single;
    final login = await host.submit(plugin.id, 'auth', auth['id'], {
      'account': 'viewer',
      'password': 'simulation',
    }, host.requestId());
    check(login['status'] == 'ok', 'form login');
    check(
      (await host.profile(plugin.id, host.requestId()))?['id'] ==
          'simulation-user',
      'profile',
    );

    host.dispose();
    host = await Hpp.open(root.path, library: library);
    await host.setStrict(false);
    check(
      (await host.profile(plugin.id, host.requestId()))?['id'] ==
          'simulation-user',
      'persistent login after reopen',
    );
    final cancelRequest = host.requestId();
    final pendingCancel = host
        .submit(plugin.id, 'ui', 'cancel', {}, cancelRequest)
        .then<Object?>((_) => 'unexpected', onError: (Object error) => error);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await host.cancel(cancelRequest);
    final cancelled = await pendingCancel;
    check(
      cancelled is PluginFailure && cancelled.code == 'CANCELLED',
      'cancel login-side request',
    );
    await host.submit(plugin.id, 'ui', 'expire', {}, host.requestId());
    check(
      await host.profile(plugin.id, host.requestId()) == null,
      'expired login',
    );
    await expectPluginFailure(
      host.sendComment(
        plugin.id,
        {'kind': 'media', 'mediaId': 'simulation-media'},
        '未登录评论',
        host.requestId(),
      ),
      'AUTH_REQUIRED',
      'comment auth failure',
    );
    final relogin = await host.submit(plugin.id, 'auth', 'password', {
      'account': 'viewer',
      'password': 'simulation',
    }, host.requestId());
    check(relogin['status'] == 'ok', 're-login after expiry');

    check(
      (await host.search(
        plugin.id,
        'empty',
        host.requestId(),
      ))['items'].isEmpty,
      'empty search',
    );
    final slowStarted = DateTime.now();
    await host.search(plugin.id, 'slow', host.requestId());
    check(
      DateTime.now().difference(slowStarted).inMilliseconds >= 100,
      'slow search',
    );
    await expectPluginFailure(
      host.search(plugin.id, 'fail', host.requestId()),
      'NETWORK',
      'search failure',
    );
    check(
      (await host.searchSuggestions(plugin.id, '模', host.requestId())).single ==
          '模 推荐',
      'search suggest',
    );
    check(
      (await host.searchTrending(plugin.id, host.requestId())).isNotEmpty,
      'search trending',
    );
    check(
      (await host.searchFilters(plugin.id, host.requestId())).single['id'] ==
          'kind',
      'search filters',
    );

    final groups = await host.liveGroups(plugin.id, host.requestId());
    check(groups.single['id'] == 'group-1', 'live groups');
    final firstPage = await host.channels(
      plugin.id,
      host.requestId(),
      group: 'group-1',
    );
    check(firstPage['items'].single['id'] == 'channel-1', 'live channels');
    final secondPage = await host.channels(
      plugin.id,
      host.requestId(),
      group: 'group-1',
      cursor: firstPage['next'],
    );
    check(secondPage['items'].single['id'] == 'channel-2', 'live pagination');
    final now = DateTime.now().millisecondsSinceEpoch;
    check(
      (await host.programmes(
            plugin.id,
            'channel-1',
            now,
            now + 3600000,
            host.requestId(),
          )).single['title'] ==
          '模拟节目',
      'programme guide',
    );
    final live = await host.prepareLive(
      plugin.id,
      'channel-1',
      host.requestId(),
    );
    check(live['format'] == 'progressive', 'live prepare');
    final liveStatus = await fetchStatus(http, live['url']);
    check(
      liveStatus == HttpStatus.ok,
      'live media request $liveStatus ${live['url']}',
    );
    await host.activity(live, true);
    await host.release(live['sessionId']);
    final switchedLive = await host.prepareLive(
      plugin.id,
      'channel-1',
      host.requestId(),
      server: 'line-b',
      stream: 1,
    );
    check(
      await fetchStatus(http, switchedLive['url']) == HttpStatus.ok,
      'live source switch',
    );
    await host.release(switchedLive['sessionId']);

    final detail = await host.detail(
      plugin.id,
      'simulation-media',
      host.requestId(),
    );
    final episode = (detail['playlists'] as List).single['episodes'][0];
    final key = EpisodeKey(plugin.id, detail['id'], 'main', episode['id']);
    final media = await host.prepare(key, host.requestId());
    final subtitles = (media['playback']['subtitles'] as List).cast<Json>();
    check(subtitles.length == 2, 'subtitle track count');
    check(
      subtitles[0]['format'] == 'vtt' && subtitles[1]['format'] == 'vtt',
      'srt converted to vtt',
    );
    check(
      subtitles[0]['default'] == true && subtitles[1]['default'] != true,
      'subtitle order and default ${jsonEncode(subtitles)}',
    );
    check(
      await fetchStatus(http, subtitles[1]['url']) == HttpStatus.ok,
      'subtitle request headers',
    );
    check(
      await fetchStatus(http, subtitles[0]['url']) == HttpStatus.ok,
      'subtitle selection resource',
    );
    check(
      subtitles[0]['url'] != subtitles[1]['url'],
      'subtitle track identity',
    );
    await host.activity(media, true);
    await host.release(media['sessionId']);

    final switchedMedia = await host.prepare(
      key,
      host.requestId(),
      stream: 1,
      server: 'line-b',
    );
    check(
      await fetchStatus(http, switchedMedia['url']) == HttpStatus.ok,
      'playback source switch',
    );
    await host.release(switchedMedia['sessionId']);

    final comments = await host.commentPage(plugin.id, {
      'kind': 'media',
      'mediaId': 'simulation-media',
    }, host.requestId());
    check(comments['items'].single['id'] == 'comment-one', 'comments list');
    final replies = await host.commentPage(plugin.id, {
      'kind': 'replies',
      'commentId': 'comment-one',
    }, host.requestId());
    check(replies['items'].single['id'] == 'reply-one', 'comment replies');
    final sent = await host.sendComment(
      plugin.id,
      {
        'kind': 'media',
        'mediaId': 'simulation-media',
        'episodeId': 'episode-1',
      },
      '模拟发送',
      host.requestId(),
    );
    check(sent?['text'] == '模拟发送', 'comment send episode target');
    await host.likeComment(plugin.id, 'comment-one', true, host.requestId());
    await expectPluginFailure(
      host.likeComment(plugin.id, 'reply-two', true, host.requestId()),
      'UNSUPPORTED',
      'comment like rollback path',
    );
    check(
      await fetchStatus(http, comments['items'].single['author']['avatar']) ==
          HttpStatus.ok,
      'comment avatar resource',
    );

    final folders = await host.folders(plugin.id, host.requestId());
    check(folders.single['id'] == 'folder-1', 'cloud folders');
    final cloud = await host.cloudMedia(
      plugin.id,
      'favorites',
      host.requestId(),
    );
    check(cloud['items'].single['id'] == 'favorites-media', 'cloud media');
    final folderCloud = await host.cloudMedia(
      plugin.id,
      'favorites',
      host.requestId(),
      folder: 'folder-1',
    );
    check(
      folderCloud['items'].single['id'] == 'folder-media',
      'cloud folder media',
    );
    final following = await host.following(plugin.id, host.requestId());
    check(following['items'].single['id'] == 'author-1', 'cloud following');
    final followingNext = await host.following(
      plugin.id,
      host.requestId(),
      cursor: following['next'],
    );
    check(
      followingNext['items'].single['id'] == 'author-2',
      'cloud following pagination',
    );
    check(
      await fetchStatus(http, following['items'].single['avatar']) ==
          HttpStatus.ok,
      'following avatar',
    );
    await host.favorite(plugin.id, cloud['items'].single, true);
    check(
      (await host.entry(plugin.id, cloud['items'].single['id'])) != null,
      'local favorite import',
    );
    await host.submit(plugin.id, 'ui', 'expire', {}, host.requestId());
    await expectPluginFailure(
      host.cloudMedia(plugin.id, 'favorites', host.requestId()),
      'AUTH_REQUIRED',
      'cloud auth expiry',
    );
    await host.submit(plugin.id, 'auth', 'password', {
      'account': 'viewer',
      'password': 'simulation',
    }, host.requestId());

    check(
      (await host.detail(
        plugin.id,
        'empty',
        host.requestId(),
      ))['playlists'].single['episodes'].isEmpty,
      'empty detail',
    );
    await expectPluginFailure(
      host.detail(plugin.id, 'missing', host.requestId()),
      'NOT_FOUND',
      'missing detail',
    );

    final slowDetail = await host.detail(plugin.id, 'slow', host.requestId());
    final slowKey = EpisodeKey(
      plugin.id,
      slowDetail['id'],
      'main',
      'episode-1',
    );
    final slowMedia = await host.prepare(slowKey, host.requestId());
    await host.release(slowMedia['sessionId']);

    final failedKey = EpisodeKey(plugin.id, 'fail', 'main', 'episode-1');
    await expectPluginFailure(
      host.prepare(failedKey, host.requestId()),
      'NETWORK',
      'playback preparation failure',
    );

    final expiredKey = EpisodeKey(plugin.id, 'expired', 'main', 'episode-1');
    final expired = await host.prepare(expiredKey, host.requestId());
    check(
      await fetchStatus(http, expired['url']) == HttpStatus.unauthorized,
      'expired playback resource',
    );
    await host.release(expired['sessionId']);

    check(
      (await host.channels(
        plugin.id,
        host.requestId(),
        group: 'empty',
      ))['items'].isEmpty,
      'empty live channels',
    );
    final liveSlowStarted = DateTime.now();
    await host.channels(plugin.id, host.requestId(), group: 'slow');
    check(
      DateTime.now().difference(liveSlowStarted).inMilliseconds >= 100,
      'slow live channels',
    );
    await expectPluginFailure(
      host.channels(plugin.id, host.requestId(), group: 'fail'),
      'NETWORK',
      'live channel failure',
    );
    await host.setStrict(false);
    check(
      (await host.list()).any((item) => item.id == plugin.id),
      'relative plugin list',
    );
    check((await host.setProxy('off', ''))['mode'] == 'off', 'proxy off');
    check(
      (await host.testProxy('off', '', '$base/probe'))['ok'] == true,
      'proxy test',
    );
    final usage = await host.storageUsage();
    check(
      usage.containsKey('plugins') && usage.containsKey('media'),
      'storage usage',
    );
    final cleared = await host.clearCache();
    check(
      cleared.containsKey('expired') && cleared.containsKey('http'),
      'cache clear',
    );
    await host.logout(plugin.id, host.requestId());
    check(
      await host.profile(plugin.id, host.requestId()) == null,
      'logout profile empty',
    );
    http.close(force: true);
    stdout.writeln('HPP parity simulation passed');
  } finally {
    host.dispose();
    await root.delete(recursive: true);
    await server.close(force: true);
    await serving;
  }
}
