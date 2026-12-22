/// 画面を常時点灯にする時間帯のスケジュール（平日・土曜・日曜で個別）。
///
/// 時間帯の外では常時点灯をやめ、本体の「画面消灯までの時間」の設定に従って消えるようにする
/// （液晶の焼き付き防止と節電のため）。祝日は曜日どおりに扱う（ユーザー承認済み）。
/// 引数の時刻は `appNow()` の壁時計値を想定する。
library;

enum KeepAwakeMode {
  allDay('終日'),
  range('時間指定'),
  off('なし');

  const KeepAwakeMode(this.label);
  final String label;
}

/// 1日分の常時点灯の設定。時刻は0時からの分（0〜1439）。
///
/// [range] で開始が終了より遅いときは日をまたぐ（例: 19:00〜翌2:00）。日をまたいだ部分も
/// 開始した日の設定に従う。開始と終了が同じときは点灯する時間がない扱い。
class KeepAwakeDay {
  const KeepAwakeDay({
    required this.mode,
    required this.startMinute,
    required this.endMinute,
  });

  final KeepAwakeMode mode;
  final int startMinute;
  final int endMinute;

  bool get crossesMidnight =>
      mode == KeepAwakeMode.range && startMinute > endMinute;

  /// この日の設定で、同じ日の [minute]（0時からの分）に点灯しているか（翌日へはみ出す分は含まない）。
  bool coversSameDay(int minute) => switch (mode) {
        KeepAwakeMode.allDay => true,
        KeepAwakeMode.off => false,
        KeepAwakeMode.range => startMinute < endMinute
            ? minute >= startMinute && minute < endMinute
            : startMinute > endMinute && minute >= startMinute,
      };

  /// この日の設定が翌日の [minute] まではみ出して点灯しているか。
  bool coversNextDay(int minute) => crossesMidnight && minute < endMinute;

  KeepAwakeDay copyWith({
    KeepAwakeMode? mode,
    int? startMinute,
    int? endMinute,
  }) =>
      KeepAwakeDay(
        mode: mode ?? this.mode,
        startMinute: startMinute ?? this.startMinute,
        endMinute: endMinute ?? this.endMinute,
      );

  Map<String, dynamic> toJson() => {
        'mode': mode.name,
        'start': startMinute,
        'end': endMinute,
      };

  factory KeepAwakeDay.fromJson(Map<String, dynamic> json) => KeepAwakeDay(
        mode: KeepAwakeMode.values.asNameMap()[json['mode']] ??
            KeepAwakeMode.allDay,
        startMinute: json['start'] as int? ?? defaultStartMinute,
        endMinute: json['end'] as int? ?? defaultEndMinute,
      );

  /// 「時間指定」に切り替えたときに最初に入っている時間帯（7:00〜23:00）。
  static const defaultStartMinute = 7 * 60;
  static const defaultEndMinute = 23 * 60;

  /// 終日点灯（機能追加前と同じ動き）。
  static const allDayDefault = KeepAwakeDay(
    mode: KeepAwakeMode.allDay,
    startMinute: defaultStartMinute,
    endMinute: defaultEndMinute,
  );

  /// 平日の既定（18:00〜翌6:00）。2026-12-22にユーザー指定。
  static const weekdayDefault = KeepAwakeDay(
    mode: KeepAwakeMode.range,
    startMinute: 18 * 60,
    endMinute: 6 * 60,
  );

  /// 土曜・日曜の既定（16:00〜翌8:00）。2026-12-22にユーザー指定。
  static const weekendDefault = KeepAwakeDay(
    mode: KeepAwakeMode.range,
    startMinute: 16 * 60,
    endMinute: 8 * 60,
  );
}

class KeepAwakeSchedule {
  const KeepAwakeSchedule({
    required this.weekday,
    required this.saturday,
    required this.sunday,
  });

  final KeepAwakeDay weekday;
  final KeepAwakeDay saturday;
  final KeepAwakeDay sunday;

  /// 既定は平日18:00〜翌6:00、土日16:00〜翌8:00（2026-12-22にユーザー指定で終日点灯から変更）。
  /// 設定画面で変更でき、保存済みの設定がある端末ではその値が優先される。
  static const defaults = KeepAwakeSchedule(
    weekday: KeepAwakeDay.weekdayDefault,
    saturday: KeepAwakeDay.weekendDefault,
    sunday: KeepAwakeDay.weekendDefault,
  );

  KeepAwakeDay forDate(DateTime date) => switch (date.weekday) {
        DateTime.saturday => saturday,
        DateTime.sunday => sunday,
        _ => weekday,
      };

  /// [now] の時刻に常時点灯にするか。前日の設定が日をまたいで続いている分も含める。
  bool isActive(DateTime now) {
    final minute = now.hour * 60 + now.minute;
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    return forDate(now).coversSameDay(minute) ||
        forDate(yesterday).coversNextDay(minute);
  }

  /// [now] より後で、最初に常時点灯が始まる時刻（分単位の壁時計値）。消えた画面をこの時刻に
  /// 点け直すために使う。1週間先まで探して始まりがなければ（全曜日とも終日・なし等）null。
  DateTime? nextStart(DateTime now) {
    var t = DateTime(now.year, now.month, now.day, now.hour, now.minute);
    var prevActive = isActive(t);
    for (var i = 0; i < 8 * 24 * 60; i++) {
      t = DateTime(t.year, t.month, t.day, t.hour, t.minute + 1);
      final active = isActive(t);
      if (active && !prevActive) return t;
      prevActive = active;
    }
    return null;
  }

  KeepAwakeSchedule copyWith({
    KeepAwakeDay? weekday,
    KeepAwakeDay? saturday,
    KeepAwakeDay? sunday,
  }) =>
      KeepAwakeSchedule(
        weekday: weekday ?? this.weekday,
        saturday: saturday ?? this.saturday,
        sunday: sunday ?? this.sunday,
      );

  Map<String, dynamic> toJson() => {
        'weekday': weekday.toJson(),
        'saturday': saturday.toJson(),
        'sunday': sunday.toJson(),
      };

  factory KeepAwakeSchedule.fromJson(Map<String, dynamic> json) {
    KeepAwakeDay day(String key, KeepAwakeDay fallback) =>
        json[key] is Map<String, dynamic>
            ? KeepAwakeDay.fromJson(json[key] as Map<String, dynamic>)
            : fallback;
    return KeepAwakeSchedule(
      weekday: day('weekday', defaults.weekday),
      saturday: day('saturday', defaults.saturday),
      sunday: day('sunday', defaults.sunday),
    );
  }
}

/// 常時点灯の状態。設定画面の「現在:」の表示にも使う。
enum KeepAwakeStatus {
  scheduled('常時点灯中'),
  manual('手動で点灯中'),
  off('本体の設定に従う');

  const KeepAwakeStatus(this.label);
  final String label;

  bool get keepsScreenOn => this != KeepAwakeStatus.off;
}

/// 時間帯の外で手動で点けた画面を、手動で消す（電源ボタン）か次の開始時刻まで点けておく状態
/// （2026-12-22にユーザー承認）。開始時刻からは通常の時間帯の制御が引き継ぐ。
class ManualKeepAwake {
  const ManualKeepAwake({required this.since, required this.until});

  /// [now] に手動で点けたとき。開始時刻が1週間先までなければ（全曜日「なし」等）手動で消すまで続ける。
  factory ManualKeepAwake.start(KeepAwakeSchedule schedule, DateTime now) =>
      ManualKeepAwake(since: now, until: schedule.nextStart(now));

  final DateTime since;

  /// この時刻で手動の状態を解除する。null なら手動で消すまで続ける。
  final DateTime? until;

  /// [now] にまだ有効か。時計が点けた時刻より前に巻き戻ったときも解除する。
  bool isValidAt(DateTime now) =>
      !now.isBefore(since) && (until == null || now.isBefore(until!));
}
