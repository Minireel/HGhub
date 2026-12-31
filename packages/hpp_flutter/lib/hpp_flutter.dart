import 'dart:convert';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;

import 'src/api.dart';
import 'src/frb_generated.dart';

typedef Json = Map<String, dynamic>;

class PluginFailure implements Exception {
  PluginFailure(this.fields);
  final Json fields;
  String get code => fields['code'];
  @override
  String toString() => '$code · ${fields['message']}';
}

class Plugin {
  Plugin(this.data);
  final Json data;
  Json get meta => data['meta'];
  String get id => meta['id'];
  String get name => meta['name'];
  bool get enabled => data['enabled'];
  bool supports(String method) =>
      enabled &&
      const ['ready', 'unloaded'].contains(data['status']) &&
      data['methods'].contains(method);
}

class Hpp {
  Hpp._(this._host);
  final Host _host;
  static Future<void>? _binding;
  static Future<Hpp> open(
    String directory, {
    required String library,
    List<String> codecs = const [],
    List<String> formats = const [],
  }) async {
    _binding ??= RustLib.init(externalLibrary: ExternalLibrary.open(library));
    try {
      await _binding;
    } catch (_) {
      _binding = null;
      rethrow;
    }
    return Hpp._(
      await Host.open(
        directory: directory,
        capabilities: jsonEncode({'codecs': codecs, 'formats': formats}),
      ),
    );
  }

  void dispose() => _host.dispose();

  Future<dynamic> _send(String action, [Json params = const {}]) async {
    final Json r = jsonDecode(
      await _host.dispatch(action: action, params: jsonEncode(params)),
    );
    if (r['error'] case final Json error) throw PluginFailure(error);
    return r['value'];
  }

  int _serial = 0;
  String requestId() => 'flutter-${++_serial}';
  Future<void> cancel(String request) =>
      _send('cancel', {'requestId': request});
  Future<List<Plugin>> list() async =>
      (await _send('list') as List).cast<Json>().map(Plugin.new).toList();
  Future<List<Json>> subscriptions() async =>
      ((await _send('updates.state', {}))['subscriptions'] as List)
          .cast<Json>();
  Future<void> subscribe(String token, String location) =>
      _send('subscriptions.save', {'token': token, 'location': location});
  Future<void> unsubscribe(String id) =>
      _send('subscriptions.remove', {'id': id});
  Future<Json> refreshSubscription(String id, String request) async =>
      await _send('subscriptions.refresh', {'id': id, 'requestId': request});
  Future<Json> checkUpdate(String id, String request) async =>
      await _send('updates.check', {
        'ids': [id],
        'requestId': request,
      });

  Future<Json> preview(List<String> paths, String request) async => await _send(
    'distribution.preview',
    {'locations': paths, 'requestId': request},
  );
  Future<void> discard(String token) =>
      _send('distribution.discard', {'token': token});
  Future<List<Json>> install(
    String token,
    List<String> keys,
    String request, {
    bool installOnly = false,
    bool downgrade = false,
  }) async {
    final Json report = await _send('distribution.apply', {
      'token': token,
      'selected': keys,
      'requestId': request,
      'installOnly': installOnly,
      'allowDowngrade': downgrade,
    });
    return (report['items'] as List).cast<Json>();
  }

  Future<void> enable(String id, bool value) =>
      _send('enable', {'id': id, 'enabled': value});
  Future<void> retry(String id) => _send('retry', {'id': id});
  Future<void> remove(String id) => _send('remove', {'id': id});
  Future<Json> settings(String id) async =>
      await _send('settings.get', {'id': id});
  Future<void> set(String id, String key, Object value) =>
      _send('settings.set', {'id': id, 'key': key, 'value': value});
  Future<Json> _call(
    String id,
    String method,
    Json args,
    String request,
  ) async => await _send('call', {
    'id': id,
    'method': method,
    'args': args,
    'requestId': request,
  });
  Future<Json> search(
    String id,
    String query,
    String request, {
    String? cursor,
  }) => _call(id, 'search.search', {
    'query': query,
    'limit': 24,
    'cursor': ?cursor,
  }, request);
  Future<Json> detail(String id, String media, String request) =>
      _call(id, 'media.getDetail', {'id': media}, request);
  Future<Json> episodes(
    String id,
    String media,
    String playlist,
    String cursor,
    String request,
  ) => _call(id, 'media.listEpisodes', {
    'mediaId': media,
    'playlistId': playlist,
    'cursor': cursor,
  }, request);
  Future<Json> images(String id, List<Object> assets) async =>
      await _send('assets.prepare', {'id': id, 'assets': assets});
  Future<void> release(String session) =>
      _send('media.release', {'sessionId': session});
  Future<void> activity(Json media, bool playing) => _send('media.activity', {
    'sessionId': media['sessionId'],
    'version': media['version'],
    'playing': playing,
  });
  Future<Json> refresh(Json media, String request) async =>
      await _send('media.refresh', {
        'sessionId': media['sessionId'],
        'version': media['version'],
        'requestId': request,
      });
  Future<Json> prepare(
    EpisodeKey key,
    String request, {
    int? stream,
    String? server,
    String? resolver,
    String? host,
  }) async => await _send('media.prepare', {
    'id': key.plugin,
    'requestId': request,
    'args': {...key.args, 'reason': 'play', 'serverId': ?server},
    'streamIndex': ?stream,
    'resolverId': ?resolver,
    'resolverHost': ?host,
  });
  Future<void> remember(String id, Json item) =>
      _send('library.put', {'pluginId': id, 'item': item});
  Future<Json?> progress(EpisodeKey key) async =>
      await _send('library.progress.get', key.record);
  Future<void> save(
    EpisodeKey key,
    double position,
    double duration,
    bool completed,
  ) => _send('library.progress.set', {
    ...key.record,
    'positionSec': position,
    if (duration > 0) 'durationSec': duration,
    'completed': completed,
  });
}

class EpisodeKey {
  const EpisodeKey(this.plugin, this.media, this.playlist, this.episode);
  final String plugin, media, playlist, episode;
  Json get args => {
    'mediaId': media,
    'playlistId': playlist,
    'episodeId': episode,
  };
  Json get record => {'pluginId': plugin, ...args};
}
