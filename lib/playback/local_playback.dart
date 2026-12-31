import 'dart:async';
import 'dart:io';

import '../preferences.dart';
import 'session.dart';

import 'package:flutter/widgets.dart';
import 'package:hpp_flutter/hpp_flutter.dart' show PluginFailure;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class LocalPlayback extends ChangeNotifier {
  LocalPlayback(
    File? file,
    this.session,
    this.advance, {
    this.nextWork,
    this.active = true,
  }) {
    MediaKit.ensureInitialized();
    player = Player();
    if (preferences.muted) player.setVolume(0).catchError(report);
    controller = VideoController(
      player,
      configuration: const VideoControllerConfiguration(
        enableHardwareAcceleration: false,
        hwdec: "no",
      ),
    );
    resumeOnReturn = !active;
    listen(file);
  }
  bool active;
  bool resumeOnReturn = false;
  void setActive(bool value) {
    active = value;
    if (!active) {
      resumeOnReturn =
          player.state.playing || player.state.duration == Duration.zero;
      player.pause().catchError(report);
    } else if (resumeOnReturn) {
      player.play().catchError(report);
    }
  }

  VoidCallback? nextWork;
  final ValueChanged<PlaybackSession>? advance;
  late final VideoController controller;
  Widget video(BoxFit fit) => Video(
    controller: controller,
    fit: fit,
    controls: NoVideoControls,
    resumeUponEnteringForegroundMode: Platform.isAndroid,
    subtitleViewConfiguration: const SubtitleViewConfiguration(
      padding: EdgeInsets.fromLTRB(32, 0, 32, 180),
    ),
  );
  void listen(File? file) {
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
          if (playing && !active) {
            player.pause().catchError(report);
            return;
          }
          if (reloading) return;
          current.activity(playing).catchError(report);
          if (!playing) save();
        }),
      );
      subscriptions.add(
        events.completed.listen((done) {
          if (!done || disposed || reloading) return;
          save();
          if (preferences.autoNext && nextWork != null) {
            nextWork!();
          } else if (preferences.autoNext && advance != null) {
            changeEpisode(1);
          }
        }),
      );
      checkpoint = Timer.periodic(const Duration(seconds: 10), (_) {
        if (player.state.playing) save();
      });
      openSession(current.resume, active).catchError(report);
    } else {
      player
          .open(Media(file!.uri.toString()), play: preferences.autoplay)
          .catchError(report);
    }
  }

  final PlaybackSession? session;
  Timer? checkpoint, expiry;
  bool disposed = false, reloading = false, retried = false;

  Future<bool?> changeEpisode(int direction) async {
    if (disposed || reloading || session == null || advance == null) {
      return null;
    }
    save();
    reloading = true;
    final deadlinePending = expiry?.isActive == true;
    var changed = false;
    try {
      final next = await session!.adjacentEpisode(direction);
      if (next == null) return false;
      if (disposed) {
        await next.close();
        return null;
      }
      expiry?.cancel();
      advance!(next);
      changed = true;
      return true;
    } catch (error) {
      report(error);
      return null;
    } finally {
      reloading = false;
      if (!changed && !disposed && deadlinePending && !expiry!.isActive) {
        refresh();
      }
    }
  }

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
    await player.open(Media(current.url, start: start), play: play && active);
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
    if (session == null || retried && !preferences.fallback) {
      report(message);
      return;
    }
    if (retried) {
      fallback(message);
      return;
    }
    retried = true;
    refresh();
  }

  Future<void> fallback(Object reason) async {
    final state = player.state;
    reloading = true;
    expiry?.cancel();
    try {
      if (!await session!.switchStream()) {
        report(reason);
        return;
      }
      if (disposed) return;
      await openSession(state.position, true);
      if (!disposed) await session!.activity(player.state.playing);
    } catch (e) {
      report(e);
    } finally {
      reloading = false;
    }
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
      if (!disposed &&
          preferences.fallback &&
          e is PluginFailure &&
          const {
            'NETWORK',
            'TIMEOUT',
            'UNSUPPORTED',
            'UPSTREAM_CHANGED',
          }.contains(e.code)) {
        await fallback(e);
      } else {
        report(e);
      }
    } finally {
      reloading = false;
    }
  }

  late final Player player;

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
