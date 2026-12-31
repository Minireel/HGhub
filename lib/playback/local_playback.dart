import 'dart:async';
import 'dart:io';

import 'session.dart';

import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class LocalPlayback extends ChangeNotifier {
  LocalPlayback(File? file, this.session) {
    MediaKit.ensureInitialized();
    player = Player();
    video = Video(
      controller: VideoController(
        player,
        configuration: const VideoControllerConfiguration(
          enableHardwareAcceleration: false,
          hwdec: "no",
        ),
      ),
      controls: NoVideoControls,
      subtitleViewConfiguration: const SubtitleViewConfiguration(
        padding: EdgeInsets.fromLTRB(32, 0, 32, 180),
      ),
    );
    final events = player.stream;
    for (final stream in <Stream<Object>>[
      events.playing,
      events.completed,
      events.position,
      events.duration,
      events.volume,
      events.rate,
      events.buffering,
    ]) {
      subscriptions.add(stream.listen((_) => notifyListeners()));
    }
    subscriptions.add(events.error.listen(onError));
    if (session case final current?) {
      subscriptions.add(
        events.playing.listen((playing) {
          if (reloading) return;
          current.activity(playing).catchError(report);
          if (!playing) save();
        }),
      );
      subscriptions.add(
        events.completed.listen((done) {
          if (done) save();
        }),
      );
      checkpoint = Timer.periodic(const Duration(seconds: 10), (_) {
        if (player.state.playing) save();
      });
      openSession(current.resume, true).catchError(report);
    } else {
      player.open(Media(file!.uri.toString())).catchError(report);
    }
  }

  final PlaybackSession? session;
  Timer? checkpoint, expiry;
  bool disposed = false, reloading = false, retried = false;

  void report(Object e) {
    if (disposed) return;
    error = e.toString();
    notifyListeners();
  }

  void save() {
    if (!reloading) session!.save(player.state).catchError(report);
  }

  Future<void> openSession(Duration start, bool play) async {
    final current = session!;
    expiry?.cancel();
    await player.open(Media(current.url, start: start), play: play);
    if (disposed) return;
    final info = current.media['playback'];
    for (final track in info['subtitles'] ?? []) {
      if (track['default'] == true) {
        await player.setSubtitleTrack(
          SubtitleTrack.uri(
            track['url'],
            title: track['label'],
            language: track['language'],
          ),
        );
        break;
      }
    }
    if (info['expiresAt'] case final int deadline) {
      final remaining = deadline - DateTime.now().millisecondsSinceEpoch;
      if (remaining > 1000) {
        expiry = Timer(
          Duration(milliseconds: remaining - (remaining ~/ 5).clamp(0, 15000)),
          refresh,
        );
      }
    }
  }

  void onError(String message) {
    if (disposed || reloading) return;
    if (session == null || retried) {
      report(message);
      return;
    }
    retried = true;
    refresh();
  }

  Future<void> refresh() async {
    if (disposed || reloading) return;
    final state = player.state;
    reloading = true;
    try {
      await session!.refresh();
      if (disposed) return;
      await openSession(
        state.position,
        state.playing || state.duration == Duration.zero,
      );
      if (!disposed) await session!.activity(player.state.playing);
    } catch (e) {
      report(e);
    } finally {
      reloading = false;
    }
  }

  late final Player player;
  late final Video video;
  final subscriptions = <StreamSubscription<Object>>[];
  String? error;

  void skip(int seconds) {
    final state = player.state;
    final target = state.position + Duration(seconds: seconds);
    player.seek(
      Duration(
        milliseconds: target.inMilliseconds.clamp(
          0,
          state.duration.inMilliseconds,
        ),
      ),
    );
  }

  @override
  void dispose() {
    for (final subscription in subscriptions) {
      subscription.cancel();
    }
    disposed = true;
    checkpoint?.cancel();
    expiry?.cancel();
    if (session != null) save();
    player.dispose().whenComplete(() async {
      await session?.close();
    });
    super.dispose();
  }
}
