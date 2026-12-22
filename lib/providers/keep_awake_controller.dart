import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../util/aligned_timer.dart';
import '../util/app_clock.dart';
import '../util/keep_awake_schedule.dart';
import 'settings_provider.dart';

/// 設定された時間帯だけ画面を常時点灯にする。state は今の常時点灯の状態。
///
/// 時間帯の外では常時点灯を解除するだけなので、画面は本体の「画面消灯までの時間」に従って消える。
/// 消えた画面は、次の開始時刻に端末のアラーム（Android側の ScreenWake）で点け直す
/// （2026-12-22にユーザー承認で、点け直さない方針から変更）。
///
/// 時間帯の外で電源ボタン等により画面が点いてアプリが表示されたら「手動で点けた」とみなし、
/// 電源ボタンで消す（アプリが見えなくなる）か次の開始時刻まで点けておく（[ManualKeepAwake]）。
class KeepAwakeController extends StateNotifier<KeepAwakeStatus> {
  KeepAwakeController(this._now, this._schedule, this._scheduleWake)
      : super(KeepAwakeStatus.off) {
    // アプリを起動した時点で表示されていれば、それも手動で点けた扱いにする。
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _startManualIfOutside();
    }
    _refresh(force: true);
    // 時間帯の境目は分単位なので、毎分0秒に判定し直す。
    _timer = AlignedPeriodicTimer(
      intervalMinutes: 1,
      onTick: _refresh,
      now: _now,
    );
    _lifecycle = AppLifecycleListener(
      // 画面が点いてアプリに戻ったら、次の毎分判定を待たずにすぐ切り替える。
      onResume: () {
        _startManualIfOutside();
        _refresh();
      },
      // 電源ボタンで画面を消すとアプリが見えなくなる。手動の点灯はそこで終わり。
      onHide: () {
        if (_manual == null) return;
        _manual = null;
        _refresh();
      },
    );
  }

  final DateTime Function() _now;
  final KeepAwakeSchedule Function() _schedule;

  /// 次に画面を点ける時刻（壁時計値）を予約する。null なら予約を取り消す。
  final Future<void> Function(DateTime? wallClock) _scheduleWake;
  late final AlignedPeriodicTimer _timer;
  late final AppLifecycleListener _lifecycle;
  DateTime? _scheduledWake;
  bool _wakeInitialized = false;
  ManualKeepAwake? _manual;

  /// 設定の変更後に判定し直す。
  /// JST固定の切り替えで同じ壁時計値でも絶対時刻が変わるので、予約もやり直す。
  void reapply() {
    _wakeInitialized = false;
    // 時間帯が変わると手動の点灯を終える時刻（次の開始時刻）も変わる。
    final manual = _manual;
    if (manual != null) {
      _manual = ManualKeepAwake(
          since: manual.since, until: _schedule().nextStart(_now()));
    }
    _refresh(force: true);
  }

  void _startManualIfOutside() {
    final now = _now();
    final schedule = _schedule();
    if (schedule.isActive(now)) return;
    if (_manual?.isValidAt(now) ?? false) return;
    _manual = ManualKeepAwake.start(schedule, now);
  }

  Future<void> _refresh({bool force = false}) async {
    final now = _now();
    final schedule = _schedule();
    if (_manual != null && !_manual!.isValidAt(now)) _manual = null;
    final status = schedule.isActive(now)
        ? KeepAwakeStatus.scheduled
        : _manual != null
            ? KeepAwakeStatus.manual
            : KeepAwakeStatus.off;
    if (!force && status == state) return;
    state = status;
    await _updateWake(schedule.nextStart(now));
    try {
      await WakelockPlus.toggle(enable: status.keepsScreenOn);
    } catch (_) {
      // 常時点灯のAPIが使えない環境では何もしない（表示自体は継続する）。
    }
  }

  Future<void> _updateWake(DateTime? next) async {
    if (_wakeInitialized && next == _scheduledWake) return;
    _wakeInitialized = true;
    _scheduledWake = next;
    try {
      await _scheduleWake(next);
    } catch (_) {
      // Android以外（テスト・デスクトップ）ではチャンネルがないので何もしない。
    }
  }

  @override
  void dispose() {
    _timer.cancel();
    _lifecycle.dispose();
    super.dispose();
  }
}

const _screenWakeChannel = MethodChannel('wall_jarvis/screen_wake');

final keepAwakeControllerProvider =
    StateNotifierProvider<KeepAwakeController, KeepAwakeStatus>((ref) {
  final controller = KeepAwakeController(
    () => appNow(ref.read(settingsProvider).useFixedJst),
    () => ref.read(settingsProvider).keepAwakeSchedule,
    (wallClock) async {
      if (wallClock == null) {
        await _screenWakeChannel.invokeMethod<void>('cancel');
        return;
      }
      final epochMillis = appWallClockToEpochMillis(
          wallClock, ref.read(settingsProvider).useFixedJst);
      await _screenWakeChannel
          .invokeMethod<void>('schedule', {'epochMillis': epochMillis});
    },
  );
  ref.listen(settingsProvider, (_, _) => controller.reapply());
  return controller;
});
