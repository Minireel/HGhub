import 'dart:io';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:hghub/main.dart' as app;
import 'package:hpp_flutter/hpp_flutter.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

// simctl --console forwards native logs but may omit Dart debugPrint.
void report(String message) {
  if (Platform.isIOS) {
    File('${Directory.systemTemp.path}/hghub-smoke.log')
        .writeAsStringSync('$message\n', mode: FileMode.append, flush: true);
  }
  debugPrint(message);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(home: Center(child: CircularProgressIndicator())));
  try {
    final root = await Directory(await app.dataDirectory())
        .createTemp('verify-');
    final host = await app.openAppHost(root.path);
    const source = String.fromEnvironment('EXAMPLE');
    final plugin = await host.importCode(
      utf8.decode(base64Decode(source)),
      installOnly: false,
    );
    await host.set(
      plugin.id,
      'videoUrl',
      const String.fromEnvironment('VIDEO'),
    );
    final page = await host.search(plugin.id, '示例', host.requestId());
    final item = page['items'].single;
    final detail = await host.detail(plugin.id, item['id'], host.requestId());
    final playlist = detail['playlists'].single;
    final key = EpisodeKey(
      plugin.id,
      item['id'],
      playlist['id'],
      playlist['episodes'].single['id'],
    );
    final media = await host.prepare(key, host.requestId());
    final uri = Uri.parse(media['url']);
    if (uri.host != '127.0.0.1') throw StateError('Expected loopback playback');
    report('HPP prepared via loopback');
    final player = Player();
    final controller = VideoController(
      player,
      configuration: const VideoControllerConfiguration(
        enableHardwareAcceleration: false,
        hwdec: 'no',
      ),
    );
    runApp(
      MaterialApp(
        home: Video(controller: controller, controls: NoVideoControls),
      ),
    );
    player.stream.error.listen((message) => report('Player: $message'));
    await player.open(Media(uri.toString()));
    await controller.waitUntilFirstFrameRendered.timeout(
      const Duration(seconds: 45),
    );
    report('HPP rendered first frame');
    await player.seek(const Duration(seconds: 2));
    await player.stream.position
        .firstWhere((p) => p.inMilliseconds > 2300)
        .timeout(const Duration(seconds: 15));
    await player.dispose();
    await host.release(media['sessionId']);
    host.dispose();
    await root.delete(recursive: true);
    report('HGHUB_SMOKE_OK');
  } catch (error, stack) {
    report('HGHUB_SMOKE_FAIL $error\n$stack');
  }
}
