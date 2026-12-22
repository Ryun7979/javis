import 'package:flutter_test/flutter_test.dart';
import 'package:wall_jarvis/models/app_settings.dart';
import 'package:wall_jarvis/util/app_clock.dart';
import 'package:wall_jarvis/util/keep_awake_schedule.dart';

KeepAwakeDay range(int startHour, int endHour) => KeepAwakeDay(
      mode: KeepAwakeMode.range,
      startMinute: startHour * 60,
      endMinute: endHour * 60,
    );

const off = KeepAwakeDay(
    mode: KeepAwakeMode.off, startMinute: 0, endMinute: 0);

void main() {
  // 2026-09-28は月曜、10-03は土曜、10-04は日曜。
  group('日をまたがない時間帯', () {
    final schedule = KeepAwakeSchedule(
      weekday: range(7, 23),
      saturday: range(9, 22),
      sunday: off,
    );

    test('開始時刻ちょうどから点灯し、終了時刻ちょうどで解除する', () {
      expect(schedule.isActive(DateTime(2026, 9, 28, 6, 59)), isFalse);
      expect(schedule.isActive(DateTime(2026, 9, 28, 7, 0)), isTrue);
      expect(schedule.isActive(DateTime(2026, 9, 28, 22, 59)), isTrue);
      expect(schedule.isActive(DateTime(2026, 9, 28, 23, 0)), isFalse);
    });

    test('土曜・日曜はそれぞれの設定に従う', () {
      expect(schedule.isActive(DateTime(2026, 10, 3, 8, 0)), isFalse);
      expect(schedule.isActive(DateTime(2026, 10, 3, 9, 0)), isTrue);
      expect(schedule.isActive(DateTime(2026, 10, 4, 12, 0)), isFalse);
    });
  });

  group('日をまたぐ時間帯', () {
    final schedule = KeepAwakeSchedule(
      weekday: range(19, 2),
      saturday: off,
      sunday: KeepAwakeDay.allDayDefault,
    );

    test('開始した日の設定が翌日の終了時刻まで続く', () {
      expect(schedule.isActive(DateTime(2026, 9, 28, 18, 59)), isFalse);
      expect(schedule.isActive(DateTime(2026, 9, 28, 19, 0)), isTrue);
      expect(schedule.isActive(DateTime(2026, 9, 29, 1, 59)), isTrue);
      expect(schedule.isActive(DateTime(2026, 9, 29, 2, 0)), isFalse);
    });

    test('金曜の夜の時間帯は土曜の未明まで続き、土曜の設定では延長されない', () {
      expect(schedule.isActive(DateTime(2026, 10, 3, 1, 0)), isTrue);
      expect(schedule.isActive(DateTime(2026, 10, 3, 2, 0)), isFalse);
      expect(schedule.isActive(DateTime(2026, 10, 3, 20, 0)), isFalse);
    });

    test('日曜の終日の設定は月曜の未明へはみ出さない', () {
      expect(schedule.isActive(DateTime(2026, 10, 4, 23, 59)), isTrue);
      expect(schedule.isActive(DateTime(2026, 10, 5, 0, 0)), isFalse);
      expect(schedule.isActive(DateTime(2026, 10, 5, 19, 0)), isTrue);
    });
  });

  test('開始と終了が同じ時間指定は点灯しない', () {
    final schedule = KeepAwakeSchedule(
      weekday: range(8, 8),
      saturday: off,
      sunday: off,
    );
    expect(schedule.isActive(DateTime(2026, 9, 28, 8, 0)), isFalse);
    expect(schedule.isActive(DateTime(2026, 9, 28, 20, 0)), isFalse);
  });

  test('常時点灯の時間帯はJSONで保存・復元できる', () {
    final settings = AppSettings.defaults().copyWith(
      keepAwakeSchedule: KeepAwakeSchedule(
        weekday: range(19, 2),
        saturday: range(9, 22),
        sunday: off,
      ),
    );
    final restored =
        AppSettings.fromJson(settings.toJson()).keepAwakeSchedule;
    expect(restored.weekday.mode, KeepAwakeMode.range);
    expect(restored.weekday.startMinute, 19 * 60);
    expect(restored.weekday.endMinute, 2 * 60);
    expect(restored.saturday.startMinute, 9 * 60);
    expect(restored.sunday.mode, KeepAwakeMode.off);
  });

  test('常時点灯の時間帯を含まない保存データは既定（平日18〜翌6時、土日16〜翌8時）で復元する', () {
    final json = AppSettings.defaults().toJson()..remove('keepAwakeSchedule');
    final restored = AppSettings.fromJson(json).keepAwakeSchedule;
    expect(restored.weekday.mode, KeepAwakeMode.range);
    expect(restored.weekday.startMinute, 18 * 60);
    expect(restored.weekday.endMinute, 6 * 60);
    for (final day in [restored.saturday, restored.sunday]) {
      expect(day.mode, KeepAwakeMode.range);
      expect(day.startMinute, 16 * 60);
      expect(day.endMinute, 8 * 60);
    }
  });

  test('既定の時間帯どおりに点灯・解除する', () {
    const s = KeepAwakeSchedule.defaults;
    // 平日（月曜9/28）: 18:00〜翌6:00
    expect(s.isActive(DateTime(2026, 9, 28, 17, 59)), isFalse);
    expect(s.isActive(DateTime(2026, 9, 28, 18, 0)), isTrue);
    expect(s.isActive(DateTime(2026, 9, 29, 5, 59)), isTrue);
    expect(s.isActive(DateTime(2026, 9, 29, 6, 0)), isFalse);
    // 金曜夜は平日の設定で翌（土曜）6:00まで、土曜は16:00から翌（日曜）8:00まで
    expect(s.isActive(DateTime(2026, 10, 3, 5, 59)), isTrue);
    expect(s.isActive(DateTime(2026, 10, 3, 6, 0)), isFalse);
    expect(s.isActive(DateTime(2026, 10, 3, 16, 0)), isTrue);
    expect(s.isActive(DateTime(2026, 10, 4, 7, 59)), isTrue);
    expect(s.isActive(DateTime(2026, 10, 4, 8, 0)), isFalse);
    // 日曜夜は日曜の設定で翌（月曜）8:00まで
    expect(s.isActive(DateTime(2026, 10, 5, 7, 59)), isTrue);
    expect(s.isActive(DateTime(2026, 10, 5, 8, 0)), isFalse);
  });

  group('次の点灯開始時刻（nextStart）', () {
    final schedule = KeepAwakeSchedule(
      weekday: range(7, 23),
      saturday: range(9, 22),
      sunday: off,
    );

    test('消灯中は同じ日の開始時刻を返す', () {
      expect(schedule.nextStart(DateTime(2026, 9, 28, 3, 0)),
          DateTime(2026, 9, 28, 7, 0));
    });

    test('点灯中・開始時刻ちょうどのときは次の開始時刻を返す', () {
      expect(schedule.nextStart(DateTime(2026, 9, 28, 7, 0)),
          DateTime(2026, 9, 29, 7, 0));
      expect(schedule.nextStart(DateTime(2026, 9, 28, 12, 30, 45)),
          DateTime(2026, 9, 29, 7, 0));
    });

    test('「なし」の日を飛ばす（金曜夜→土曜9時、土曜夜→月曜7時）', () {
      expect(schedule.nextStart(DateTime(2026, 10, 2, 23, 30)),
          DateTime(2026, 10, 3, 9, 0));
      expect(schedule.nextStart(DateTime(2026, 10, 3, 22, 0)),
          DateTime(2026, 10, 5, 7, 0));
    });

    test('日をまたぐ時間帯でも開始時刻を返す', () {
      final s = KeepAwakeSchedule(
          weekday: range(19, 2), saturday: range(19, 2), sunday: range(19, 2));
      expect(s.nextStart(DateTime(2026, 9, 29, 1, 0)),
          DateTime(2026, 9, 29, 19, 0));
    });

    test('全曜日とも終日点灯なら始まりがないのでnull', () {
      const allDay = KeepAwakeSchedule(
        weekday: KeepAwakeDay.allDayDefault,
        saturday: KeepAwakeDay.allDayDefault,
        sunday: KeepAwakeDay.allDayDefault,
      );
      expect(allDay.nextStart(DateTime(2026, 9, 28, 3, 0)), isNull);
    });
  });

  test('JST固定の壁時計値は端末のタイムゾーンによらず同じ絶対時刻に戻る', () {
    expect(appWallClockToEpochMillis(DateTime(2026, 9, 28, 7, 0), true),
        DateTime.utc(2026, 9, 27, 22, 0).millisecondsSinceEpoch);
  });

  group('手動で点けた画面（ManualKeepAwake）', () {
    const schedule = KeepAwakeSchedule.defaults;

    test('時間帯の外で点けると次の開始時刻まで続き、開始時刻で解除する', () {
      // 月曜9/28の10:00に点けた → 同日18:00の開始まで
      final m = ManualKeepAwake.start(schedule, DateTime(2026, 9, 28, 10, 0));
      expect(m.until, DateTime(2026, 9, 28, 18, 0));
      expect(m.isValidAt(DateTime(2026, 9, 28, 17, 59)), isTrue);
      expect(m.isValidAt(DateTime(2026, 9, 28, 18, 0)), isFalse);
    });

    test('土曜の朝に点けると土曜の開始（16:00）まで続く', () {
      final m = ManualKeepAwake.start(schedule, DateTime(2026, 10, 3, 9, 0));
      expect(m.until, DateTime(2026, 10, 3, 16, 0));
    });

    test('時計が点けた時刻より前に巻き戻ったら解除する', () {
      final m = ManualKeepAwake.start(schedule, DateTime(2026, 9, 28, 10, 0));
      expect(m.isValidAt(DateTime(2026, 9, 28, 9, 59)), isFalse);
    });

    test('開始時刻がない設定（全曜日「なし」）なら手動で消すまで続く', () {
      const none = KeepAwakeSchedule(weekday: off, saturday: off, sunday: off);
      final m = ManualKeepAwake.start(none, DateTime(2026, 9, 28, 10, 0));
      expect(m.until, isNull);
      expect(m.isValidAt(DateTime(2026, 12, 31, 0, 0)), isTrue);
    });
  });
}
