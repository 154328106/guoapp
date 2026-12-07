import 'models.dart';

enum PlaybackRecoveryAction { alternative, refresh, stop }

class PlaybackRecovery {
  static const maxAttempts = 4;
  int _attempts = 0;
  int _refreshes = 0;

  void reset() {
    _attempts = 0;
    _refreshes = 0;
  }

  /// `reopenFirst`：进度冻在原地时先重开当前线路。
  /// 备用线路往往是同一份片子的另一个地址，换过去还是停在同一处。
  PlaybackRecoveryAction next(PlaybackPlan plan, {bool reopenFirst = false}) {
    if (_attempts >= maxAttempts) {
      return PlaybackRecoveryAction.stop;
    }
    if (reopenFirst && _refreshes < 1) {
      _attempts++;
      _refreshes++;
      return PlaybackRecoveryAction.refresh;
    }
    if (plan.hasAlternative) {
      _attempts++;
      return PlaybackRecoveryAction.alternative;
    }
    if (_refreshes < 2) {
      _attempts++;
      _refreshes++;
      return PlaybackRecoveryAction.refresh;
    }
    return PlaybackRecoveryAction.stop;
  }
}

/// 播放器自称在播、但进度长时间一动不动（也不报错）的检测。
/// 换集后偶发这种情况，重开当前集能恢复，所以交给调用方自愈。
class PlaybackFreeze {
  PlaybackFreeze({
    this.idleLimit = const Duration(seconds: 5),
    this.bufferingLimit = const Duration(seconds: 12),
    this.maxRetries = 2,
  });

  final Duration idleLimit;
  final Duration bufferingLimit;
  final int maxRetries;
  Duration? _position;
  DateTime? _since;
  int _retries = 0;

  /// 换集或换线路后重置；`clearRetries` 用于用户手动操作（重开这一集不算失败）。
  void reset({bool clearRetries = false}) {
    _position = null;
    _since = null;
    if (clearRetries) _retries = 0;
  }

  int get retries => _retries;

  bool frozen({
    required Duration position,
    required bool playing,
    required bool buffering,
    required bool foreground,
    required DateTime now,
  }) {
    if (!playing || !foreground) {
      _position = null;
      _since = null;
      return false;
    }
    if (_position != position) {
      _position = position;
      _since = now;
      return false;
    }
    _since ??= now;
    if (_retries >= maxRetries) return false;
    if (now.difference(_since!) < (buffering ? bufferingLimit : idleLimit)) {
      return false;
    }
    _since = now;
    _retries++;
    return true;
  }
}

class PlaybackHealth {
  static const stallTimeout = Duration(seconds: 20);
  Duration? _position;
  DateTime? _lastProgress;

  void reset() {
    _position = null;
    _lastProgress = null;
  }

  bool stalled({
    required Duration position,
    required bool playing,
    required bool foreground,
    required DateTime now,
  }) {
    if (!playing || !foreground || position != _position) {
      _position = position;
      _lastProgress = now;
      return false;
    }
    _lastProgress ??= now;
    return now.difference(_lastProgress!) >= stallTimeout;
  }
}
