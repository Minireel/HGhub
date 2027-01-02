import 'dart:async';
import 'dart:io';

import '../preferences.dart';
import 'session.dart';

import 'package:flutter/widgets.dart';
import 'package:hpp_flutter/hpp_flutter.dart' show PluginFailure, Json;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class LocalPlayback extends ChangeNotifier with WidgetsBindingObserver {
  LocalPlayback(
    File? file,
    this.mediaSession,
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
      session?.cancelNext();
      resumeOnReturn =
          player.state.playing || player.state.duration == Duration.zero;
      player.pause().catchError(report);
    } else if (resumeOnReturn) {
      player.play().catchError(report);
    }
  }

  VoidCallback? nextWork;
  bool foreground = true;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (!foreground) session?.cancelNext();
  }

  void _checkPreload(Duration position) {
    final state = player.state;
    if (disposed ||
        reloading ||
        !foreground ||
        !active ||
        !preferences.preload ||
        nextWork != null ||
        advance == null ||
        !state.playing ||
        state.buffering ||
        position.inSeconds < 3 ||
        state.duration <= position ||
        (state.duration - position).inSeconds > 60) {
      return;
    }
    session!.warmNext(nearEnd: true).catchError(report);
  }

  void _preferencesChanged() {
    if (!preferences.preload) session?.cancelNext();
  }

  List<Json> get subtitles =>
      ((mediaSession?.media['playback']['subtitles'] as List?) ?? const [])
          .cast<Json>();
  int? _selected;
  int get selectedSubtitle =>
      _selected ?? subtitles.indexWhere((t) => t['default'] == true);
  Future<void> chooseSubtitle(int index) async {
    if (disposed) return;
    final track = index < 0 ? null : subtitles[index];
    await player.setSubtitleTrack(
      track == null
          ? SubtitleTrack.no()
          : SubtitleTrack.uri(
              track['url'],
              title: track['label'],
              language: track['language'],
            ),
    );
    if (!disposed) _selected = index;
  }

  final ValueChanged<PlaybackSession>? advance;
  late final VideoController controller;
  Widget video(BoxFit fit) => Video(
    controller: controller,
    fit: fit,
    controls: NoVideoControls,
    resumeUponEnteringForegroundMode: Platform.isAndroid || Platform.isIOS,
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
    if (mediaSession case final current?) {
      WidgetsBinding.instance.addObserver(this);
      preferences.addListener(_preferencesChanged);
      if (session != null) {
        var rendered = false;
        void reportPosition() {
          if (rendered &&
              active &&
              !disposed &&
              !reloading &&
              player.state.playing) {
            session!.report(player.state, DateTime.now());
          }
        }

        if (session!.reportProgress) {
          controller.waitUntilFirstFrameRendered.then((_) {
            rendered = true;
            reportPosition();
          });
        }
        subscriptions.add(
          events.position.listen((position) {
            reportPosition();
            _checkPreload(position);
          }),
        );
      }
      subscriptions.add(
        events.playing.listen((playing) {
          if (playing && !active) {
            player.pause().catchError(report);
            return;
          }
          if (reloading) return;
          current.activity(playing).catchError(report);
          if (!playing) {
            session?.report(player.state, DateTime.now(), leaving: true);
            save();
          }
        }),
      );
      subscriptions.add(
        events.completed.listen((done) {
          if (!done || disposed || reloading) return;
          session?.report(player.state, DateTime.now());
          save();
          if (preferences.autoNext && nextWork != null) {
            nextWork!();
          } else if (preferences.autoNext && advance != null) {
            changeEpisode(1);
          }
        }),
      );
      if (session != null) {
        checkpoint = Timer.periodic(const Duration(seconds: 10), (_) {
          if (player.state.playing) save();
        });
      }
      openSession(current.resume, active).catchError(report);
    } else {
      player
          .open(Media(file!.uri.toString()), play: preferences.autoplay)
          .catchError(report);
    }
  }

  final MediaSession? mediaSession;
  PlaybackSession? get session =>
      mediaSession is PlaybackSession ? mediaSession as PlaybackSession : null;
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
    if (!reloading) session?.save(player.state).catchError(report);
  }

  Future<void> openSession(Duration start, bool play) async {
    final current = mediaSession!;
    expiry?.cancel();
    await player.open(Media(current.url, start: start), play: play && active);
    if (disposed) return;
    final info = current.media['playback'];
    final index = selectedSubtitle;
    if (index >= 0 && index < subtitles.length) {
      await chooseSubtitle(index);
    } else if (_selected != null) {
      await chooseSubtitle(-1);
    }
    if (disposed) return;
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
    if (mediaSession == null || retried && !preferences.fallback) {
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
      if (!await mediaSession!.switchStream()) {
        report(reason);
        return;
      }
      if (disposed) return;
      await openSession(session == null ? Duration.zero : state.position, true);
      if (!disposed) await mediaSession!.activity(player.state.playing);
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
      await mediaSession!.refresh();
      if (disposed) return;
      await openSession(
        session == null ? Duration.zero : state.position,
        state.playing || state.duration == Duration.zero,
      );
      if (!disposed) await mediaSession!.activity(player.state.playing);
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
    if (mediaSession != null) {
      WidgetsBinding.instance.removeObserver(this);
      preferences.removeListener(_preferencesChanged);
      session?.cancelNext();
    }
    checkpoint?.cancel();
    expiry?.cancel();
    session?.report(player.state, DateTime.now(), leaving: true);
    if (session != null) save();
    player.dispose().whenComplete(() async {
      await mediaSession?.close();
    });
    super.dispose();
  }
}
