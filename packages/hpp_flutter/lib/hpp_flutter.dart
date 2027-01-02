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

class PluginGroup {
  const PluginGroup({
    required this.id,
    required this.name,
    required this.pluginIds,
  });
  factory PluginGroup.fromJson(Json data) => PluginGroup(
    id: data['id'],
    name: data['name'],
    pluginIds: (data['pluginIds'] as List).cast<String>(),
  );
  final String id, name;
  final List<String> pluginIds;
  Json toJson() => {'id': id, 'name': name, 'pluginIds': pluginIds};
}

class PluginGroups {
  const PluginGroups({this.groups = const [], this.selectedId});
  factory PluginGroups.fromJson(Json data) => PluginGroups(
    groups: (data['groups'] as List)
        .cast<Json>()
        .map(PluginGroup.fromJson)
        .toList(),
    selectedId: data['selectedId'],
  );
  final List<PluginGroup> groups;
  final String? selectedId;
  Json toJson() => {
    'groups': groups.map((group) => group.toJson()).toList(),
    'selectedId': selectedId,
  };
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
  Future<PluginGroups> pluginGroups() async =>
      PluginGroups.fromJson(await _send('groups.get'));
  Future<PluginGroups> setGroups(PluginGroups groups) async =>
      PluginGroups.fromJson(await _send('groups.set', groups.toJson()));
  Future<Plugin> importCode(String code, {required bool installOnly}) async =>
      Plugin(await _send('import', {'code': code, 'installOnly': installOnly}));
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

  Future<void> restore(String id) => _send('restore', {'id': id});
  Future<Json> installUpdate(String id, String request) async =>
      await _send('updates.install', {
        'ids': [id],
        'requestId': request,
      });
  Future<void> dismissUpdate(String id) => _send('updates.dismiss', {'id': id});
  Future<Json> storageUsage() async => await _send('storage.usage');
  Future<Json> clearCache() async => await _send('cache.clear');
  Future<List<Json>> selfTest(
    String id,
    String request, {
    String? mediaId,
    String? channelId,
    String? url,
  }) async => (await _send('plugin.selfTest', {
    'id': id,
    'requestId': request,
    'mediaId': ?mediaId,
    'channelId': ?channelId,
    'url': ?url,
  }) as List).cast<Json>();
  Future<List<Json>> logs(String id) async =>
      (await _send('logs', {'id': id}) as List).cast<Json>();
  Future<List<Json>> endpoints(
    String id,
    String request, {
    bool refresh = false,
  }) async => (await _send('endpoint.list', {
    'id': id,
    'requestId': request,
    'refresh': refresh,
  }) as List).cast<Json>();
  Future<List<Json>> probe(String id, String request) async =>
      (await _send('endpoint.probe', {'id': id, 'requestId': request}) as List)
          .cast<Json>();
  Future<Plugin> setEndpoint(String id, String endpoint) async =>
      Plugin(await _send('endpoint.set', {'id': id, 'endpointId': endpoint}));
  Future<Json?> profile(String id, String request) async =>
      await _call(id, 'auth.getProfile', {}, request);
  Future<void> logout(String id, String request) =>
      _call(id, 'auth.logout', {}, request);
  Future<Json> authMethods(String id, String request) async => await _send(
    'form.actions',
    {'id': id, 'target': 'auth', 'requestId': request},
  );
  Future<List<Json>> actions(String id, String request) async => (await _send(
    'form.actions',
    {'id': id, 'target': 'ui', 'requestId': request},
  ) as List).cast<Json>();
  Future<Json> submit(
    String id,
    String kind,
    String action,
    Map<String, String> values,
    String request,
  ) async => await _send('form.submit', {
    'id': id,
    'target': {'kind': kind, 'id': action},
    'values': values,
    'requestId': request,
  });

  Future<void> enable(String id, bool value) =>
      _send('enable', {'id': id, 'enabled': value});
  Future<void> retry(String id) => _send('retry', {'id': id});
  Future<void> remove(String id) => _send('remove', {'id': id});
  Future<Json> settings(String id) async =>
      await _send('settings.get', {'id': id});
  Future<void> set(String id, String key, Object value) =>
      _send('settings.set', {'id': id, 'key': key, 'value': value});
  Future<dynamic> _call(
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
  Future<List<Json>> categories(String id, String request) async =>
      (await _call(id, 'catalog.getCategories', {}, request) as List)
          .cast<Json>();

  Future<Json> catalogFilters(
    String id,
    String category,
    String request,
  ) async =>
      await _call(id, 'catalog.getFilters', {'categoryId': category}, request);

  Future<Json> catalogPage(
    String id,
    String category,
    String request, {
    String? cursor,
    String? sort,
    Map<String, List<String>> filters = const {},
  }) async => await _call(id, 'catalog.list', {
    'categoryId': category,
    'limit': 24,
    'cursor': ?cursor,
    'sort': ?sort,
    if (filters.isNotEmpty) 'filters': filters,
  }, request);

  Future<Json> recommendations(
    String id,
    String method,
    String request, {
    String? category,
    String? cursor,
  }) async => await _call(id, method, {
    'limit': 24,
    'categoryId': ?category,
    'cursor': ?cursor,
  }, request);

  Future<List<String>> searchSuggestions(
    String id,
    String query,
    String request,
  ) async =>
      (await _call(id, 'search.suggest', {'query': query}, request) as List)
          .cast<String>();

  Future<List<String>> searchTrending(String id, String request) async =>
      (await _call(id, 'search.trending', {}, request) as List).cast<String>();

  Future<List<Json>> searchFilters(String id, String request) async =>
      (await _call(id, 'search.getFilters', {}, request) as List).cast<Json>();

  Future<Json> search(
    String id,
    String query,
    String request, {
    String? cursor,
    Map<String, List<String>> filters = const {},
  }) async => await _call(id, 'search.search', {
    'query': query,
    if (filters.isNotEmpty) 'filters': filters,
    'limit': 24,
    'cursor': ?cursor,
  }, request);
  Future<Json> comments(
    String id,
    String media,
    String request, {
    String? episode,
    String? cursor,
  }) async => await _call(id, 'comments.list', {
    'target': {'kind': 'media', 'mediaId': media, 'episodeId': ?episode},
    'limit': 24,
    'cursor': ?cursor,
  }, request);
  Future<Json> commentPage(
    String id,
    Json target,
    String request, {
    String? cursor,
  }) async => await _call(id, 'comments.list', {
    'target': target,
    'limit': 24,
    'cursor': ?cursor,
  }, request);
  Future<Json?> sendComment(
    String id,
    Json target,
    String text,
    String request,
  ) async => await _call(id, 'comments.send', {
    'target': target,
    'text': text,
  }, request);
  Future<void> likeComment(
    String id,
    String commentId,
    bool on,
    String request,
  ) => _call(id, 'comments.like', {'commentId': commentId, 'on': on}, request);
  Future<Json> detail(String id, String media, String request) async =>
      await _call(id, 'media.getDetail', {'id': media}, request);
  Future<Json> episodes(
    String id,
    String media,
    String playlist,
    String cursor,
    String request,
  ) async => await _call(id, 'media.listEpisodes', {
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
  Future<List<Json>> linkedSources(String id, String media) async =>
      (await _send('library.sources.get', {
        'pluginId': id,
        'mediaId': media,
      }) as List).cast<Json>();
  Future<void> linkSources(String from, Json item, String to, Json target) =>
      _send('library.sources.link', {
        'from': {'pluginId': from, 'item': item},
        'to': {'pluginId': to, 'item': target},
      });
  Future<Json> prepareNext(EpisodeKey key, String request) async =>
      await _send('media.prepare', {
        'id': key.plugin,
        'requestId': request,
        'args': {...key.args, 'reason': 'preload'},
      });
  Future<({int bytes, int ttlMs})> preload(
    String session,
    double position,
  ) async {
    final Json result = await _send('media.preload', {
      'sessionId': session,
      'positionSec': position,
    });
    return (bytes: result['bytes'] as int, ttlMs: result['ttlMs'] as int);
  }

  Future<void> stopPreload(String session) =>
      _send('media.preload.cancel', {'sessionId': session});
  Future<void> reportProgress(
    EpisodeKey key,
    String event,
    double position,
    double duration,
  ) => _call(key.plugin, 'progress.report', {
    'mediaId': key.media,
    'episodeId': key.episode,
    'event': event,
    'positionSec': position,
    if (duration > 0) 'durationSec': duration,
  }, requestId());
  Future<void> interact(
    String id,
    String method,
    String media,
    bool on,
    String request, {
    String? folder,
  }) => _call(id, method, {
    'target': {'kind': 'media', 'mediaId': media},
    'on': on,
    'folderId': ?folder,
  }, request);
  Future<void> follow(String id, String author, bool on, String request) =>
      _call(id, 'interact.follow', {'authorId': author, 'on': on}, request);
  Future<Json> cloudMedia(
    String id,
    String kind,
    String request, {
    String? cursor,
    String? folder,
  }) async => await _call(id, 'library.listMedia', {
    'kind': kind,
    'folderId': ?folder,
    'cursor': ?cursor,
    'limit': 24,
  }, request);
  Future<List<Json>> folders(String id, String request) async =>
      (await _call(id, 'library.listFolders', {}, request) as List)
          .cast<Json>();
  Future<Json> following(String id, String request, {String? cursor}) async =>
      await _call(id, 'library.listFollowing', {
        'cursor': ?cursor,
        'limit': 24,
      }, request);
  Future<List<Json>> liveGroups(String id, String request) async =>
      (await _call(id, 'live.getGroups', {}, request) as List).cast<Json>();
  Future<Json> channels(
    String id,
    String request, {
    String? group,
    String? cursor,
  }) async => await _call(id, 'live.listChannels', {
    'groupId': ?group,
    'cursor': ?cursor,
    'limit': 40,
  }, request);
  Future<List<Json>> programmes(
    String id,
    String channel,
    int from,
    int to,
    String request,
  ) async => (await _call(id, 'live.getProgrammes', {
    'channelId': channel,
    'from': from,
    'to': to,
  }, request) as List).cast<Json>();
  Future<Json> prepareLive(
    String id,
    String channel,
    String request, {
    String? server,
    int? stream,
  }) async => await _send('live.prepare', {
    'id': id,
    'requestId': request,
    'args': {'channelId': channel, 'reason': 'play', 'serverId': ?server},
    'streamIndex': ?stream,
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
  Future<void> rememberResolver(String site, String id) =>
      _send('resolver.preferences.set', {'host': site, 'pluginId': id});
  Future<void> forgetResolver(String site) =>
      _send('resolver.preferences.set', {'host': site, 'pluginId': null});
  Future<List<Json>> library() async =>
      (await _send('library.list', {}) as List).cast<Json>();
  Future<Json?> entry(String id, String media) async =>
      await _send('library.get', {'pluginId': id, 'mediaId': media});
  Future<void> favorite(String id, Json item, bool value) =>
      _send('library.put', {'pluginId': id, 'item': item, 'favorite': value});
  Future<void> removeHistory(List<Json> entries) =>
      _send('library.history.remove', {
        'items': [
          for (final e in entries)
            {'pluginId': e['pluginId'], 'mediaId': e['mediaId']},
        ],
      });
  Future<Json> updateState() async => await _send('updates.state', {});
  Future<Json> setPolicy(Json policy) async =>
      await _send('updates.policy.set', policy);
  Future<Json> tickUpdates() async =>
      await _send('updates.tick', {'requestId': requestId()});
  Future<Json> startupUpdates() async =>
      await _send('updates.startup', {'requestId': requestId()});
  Future<Json> proxy() async => await _send('proxy.get', {});
  Future<Json> setProxy(String mode, String url) async =>
      await _send('proxy.set', {'mode': mode, 'url': url});
  Future<Json> testProxy(String mode, String url, String target) async =>
      await _send('proxy.test', {'mode': mode, 'url': url, 'target': target});
  Future<bool> strict() async => await _send('security.get', {});
  Future<void> setStrict(bool strict) =>
      _send('security.set', {'strict': strict});
  Future<Json> resolverPrefs() async =>
      await _send('resolver.preferences.get', {});
  Future<void> clearResolvers() => _send('resolver.preferences.clear', {});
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
  final String plugin, media, episode;
  final String? playlist;
  Json get args => {
    'mediaId': media,
    'playlistId': ?playlist,
    'episodeId': episode,
  };
  Json get record => {'pluginId': plugin, ...args};
}
