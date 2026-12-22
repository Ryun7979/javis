package com.nadaryu.wall_jarvis

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.PowerManager
import android.util.Log

/**
 * 常時点灯の開始時刻に、消えている画面を点け直す。
 *
 * AlarmManager.setAlarmClock はDoze中でも指定時刻ぴったりに鳴る。鳴ったら画面を点けるウェイクロックを
 * 短時間だけかけて画面を点け、アプリを前面に出す。点いたあとの常時点灯はDart側（wakelock_plus）が引き継ぐ。
 */
object ScreenWake {
    const val CHANNEL = "wall_jarvis/screen_wake"
    private const val TAG = "ScreenWake"
    private const val REQUEST_CODE = 7001

    fun schedule(context: Context, epochMillis: Long) {
        val am = context.getSystemService(AlarmManager::class.java)
        // 時刻のタップで設定画面ではなくこのアプリを開くようにする（setAlarmClockの必須引数）。
        val show = PendingIntent.getActivity(
            context, REQUEST_CODE, launchIntent(context), PendingIntent.FLAG_IMMUTABLE,
        )
        am.setAlarmClock(AlarmManager.AlarmClockInfo(epochMillis, show), wakeIntent(context))
        Log.i(TAG, "scheduled wake at $epochMillis")
    }

    fun cancel(context: Context) {
        context.getSystemService(AlarmManager::class.java).cancel(wakeIntent(context))
        Log.i(TAG, "cancelled wake")
    }

    private fun wakeIntent(context: Context): PendingIntent = PendingIntent.getBroadcast(
        context,
        REQUEST_CODE,
        Intent(context, ScreenWakeReceiver::class.java),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    fun launchIntent(context: Context): Intent =
        Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
}

class ScreenWakeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Log.i("ScreenWake", "alarm fired: turning screen on")
        val pm = context.getSystemService(PowerManager::class.java)
        // 非推奨のフラグだが、通常アプリが画面を点ける手段としては今もこれが動く（エミュレータで確認）。
        @Suppress("DEPRECATION")
        val lock = pm.newWakeLock(
            PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP,
            "wall_jarvis:screen_wake",
        )
        lock.acquire(10_000L)
        // 別のアプリを開いていた場合に備えて前面に出す。端末によってはバックグラウンドからの起動が
        // 制限されて無視されるが、その場合も画面は点く（キオスク運用ではもともと前面にいる）。
        try {
            context.startActivity(ScreenWake.launchIntent(context))
        } catch (e: Exception) {
            Log.w("ScreenWake", "could not bring app to front", e)
        }
    }
}
