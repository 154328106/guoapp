import 'package:duanju_app/models.dart';
import 'package:duanju_app/playback_recovery.dart';
import 'package:flutter_test/flutter_test.dart';

PlaybackPlan _plan({int route = 0, int routes = 1}) => PlaybackPlan(
  url: 'https://media.test/$route.m3u8',
  session: 'session',
  routeIndex: route,
  routeCount: routes,
);

void main() {
  group('PlaybackFreeze', () {
    final start = DateTime(2026, 12, 8, 3, 0);

    test('进度在动就不算卡住', () {
      final freeze = PlaybackFreeze();
      expect(
        freeze.frozen(
          position: const Duration(seconds: 1),
          playing: true,
          buffering: false,
          foreground: true,
          now: start,
        ),
        isFalse,
      );
      expect(
        freeze.frozen(
          position: const Duration(seconds: 2),
          playing: true,
          buffering: false,
          foreground: true,
          now: start.add(const Duration(seconds: 30)),
        ),
        isFalse,
      );
    });

    test('不缓冲时 5 秒不动就算卡住', () {
      final freeze = PlaybackFreeze();
      freeze.frozen(
        position: Duration.zero,
        playing: true,
        buffering: false,
        foreground: true,
        now: start,
      );
      expect(
        freeze.frozen(
          position: Duration.zero,
          playing: true,
          buffering: false,
          foreground: true,
          now: start.add(const Duration(seconds: 4)),
        ),
        isFalse,
      );
      expect(
        freeze.frozen(
          position: Duration.zero,
          playing: true,
          buffering: false,
          foreground: true,
          now: start.add(const Duration(seconds: 5)),
        ),
        isTrue,
      );
    });

    test('真的在缓冲时给 12 秒', () {
      final freeze = PlaybackFreeze();
      freeze.frozen(
        position: Duration.zero,
        playing: true,
        buffering: true,
        foreground: true,
        now: start,
      );
      expect(
        freeze.frozen(
          position: Duration.zero,
          playing: true,
          buffering: true,
          foreground: true,
          now: start.add(const Duration(seconds: 8)),
        ),
        isFalse,
      );
      expect(
        freeze.frozen(
          position: Duration.zero,
          playing: true,
          buffering: true,
          foreground: true,
          now: start.add(const Duration(seconds: 12)),
        ),
        isTrue,
      );
    });

    test('暂停或切到后台不算卡住', () {
      final freeze = PlaybackFreeze();
      freeze.frozen(
        position: Duration.zero,
        playing: true,
        buffering: false,
        foreground: true,
        now: start,
      );
      expect(
        freeze.frozen(
          position: Duration.zero,
          playing: false,
          buffering: false,
          foreground: true,
          now: start.add(const Duration(seconds: 30)),
        ),
        isFalse,
      );
      expect(
        freeze.frozen(
          position: Duration.zero,
          playing: true,
          buffering: false,
          foreground: false,
          now: start.add(const Duration(seconds: 30)),
        ),
        isFalse,
      );
    });

    test('同一集最多自愈两次，之后不再反复重开', () {
      final freeze = PlaybackFreeze();
      var fired = 0;
      var now = start;
      for (var i = 0; i < 6; i++) {
        now = now.add(const Duration(seconds: 6));
        if (freeze.frozen(
          position: Duration.zero,
          playing: true,
          buffering: false,
          foreground: true,
          now: now,
        )) {
          fired++;
        }
      }
      expect(fired, 2);
      freeze.reset(clearRetries: true);
      expect(
        freeze.frozen(
          position: Duration.zero,
          playing: true,
          buffering: false,
          foreground: true,
          now: now.add(const Duration(seconds: 6)),
        ),
        isFalse,
        reason: '手动重开后要重新计时',
      );
    });
  });

  group('PlaybackRecovery', () {
    test('没有备用线路时允许刷新两次再放弃', () {
      final recovery = PlaybackRecovery();
      expect(recovery.next(_plan()), PlaybackRecoveryAction.refresh);
      expect(recovery.next(_plan()), PlaybackRecoveryAction.refresh);
      expect(recovery.next(_plan()), PlaybackRecoveryAction.stop);
    });

    test('有备用线路先切线路', () {
      final recovery = PlaybackRecovery();
      expect(recovery.next(_plan(routes: 2)), PlaybackRecoveryAction.alternative);
      expect(recovery.next(_plan(route: 1, routes: 2)), PlaybackRecoveryAction.refresh);
    });

    test('进度冻住时先重开当前线路，再换备用', () {
      final recovery = PlaybackRecovery();
      final plan = _plan(routes: 10);
      expect(
        recovery.next(plan, reopenFirst: true),
        PlaybackRecoveryAction.refresh,
      );
      expect(
        recovery.next(plan, reopenFirst: true),
        PlaybackRecoveryAction.alternative,
      );
    });

    test('reset 后重新开始计数', () {
      final recovery = PlaybackRecovery();
      recovery.next(_plan());
      recovery.next(_plan());
      recovery.next(_plan());
      recovery.reset();
      expect(recovery.next(_plan()), PlaybackRecoveryAction.refresh);
    });
  });
}
