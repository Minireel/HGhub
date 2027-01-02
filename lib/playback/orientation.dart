import 'dart:async';

import 'package:flutter/services.dart';

/// Manages temporary landscape locking during mobile playback without leaving
/// the application permanently locked to portrait after exiting landscape or
/// leaving the player.
class PlayerOrientation {
  PlayerOrientation({
    this.unlockDelay = const Duration(milliseconds: 500),
    this.onForcedLandscapeChanged,
    bool forcedLandscape = false,
  }) : _forcedLandscape = forcedLandscape,
       _modified = forcedLandscape;

  final Duration unlockDelay;
  final ValueChanged<bool>? onForcedLandscapeChanged;

  bool _forcedLandscape;
  bool _modified;
  Timer? _unlockTimer;

  bool get forcedLandscape => _forcedLandscape;
  bool get modified => _modified;

  void setLandscape(bool wide) {
    _unlockTimer?.cancel();
    _unlockTimer = null;
    _modified = true;
    _setForcedLandscape(wide);
    if (wide) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      _unlockTimer = Timer(unlockDelay, _releaseOrientationLock);
    }
  }

  void _releaseOrientationLock() {
    _unlockTimer = null;
    if (_forcedLandscape) return;
    SystemChrome.setPreferredOrientations(const []);
  }

  /// Restores free system auto-rotation and standard system UI bars.
  ///
  /// When [force] is false, leaves orientation untouched if this controller
  /// never altered it (so naturally landscape devices such as iPads stay in
  /// their current orientation).
  void restore({bool force = false, bool notify = true}) {
    final hadPendingUnlock = _unlockTimer?.isActive == true;
    _unlockTimer?.cancel();
    _unlockTimer = null;
    if (_forcedLandscape) {
      _setForcedLandscape(false, notify: notify);
    }
    if (force || _modified || hadPendingUnlock) {
      _modified = false;
      SystemChrome.setPreferredOrientations(const []);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  void dispose({bool preserveForcedLandscape = false}) {
    final hadPendingUnlock = _unlockTimer?.isActive == true;
    _unlockTimer?.cancel();
    _unlockTimer = null;
    if (preserveForcedLandscape && _forcedLandscape) return;
    if (_modified || hadPendingUnlock) {
      _modified = false;
      SystemChrome.setPreferredOrientations(const []);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  void _setForcedLandscape(bool value, {bool notify = true}) {
    if (_forcedLandscape == value) return;
    _forcedLandscape = value;
    if (notify) onForcedLandscapeChanged?.call(value);
  }
}
