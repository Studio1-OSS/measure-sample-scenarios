package dev.rushdemo.rider.telemetry

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build

/**
 * Reports how the app's previous processes ended, when Android killed them.
 *
 * Measure reads Android's exit records for ANRs and native crashes. It
 * doesn't report a process that Android killed to free memory, which is the
 * one that matters for a rider app: the rider's phone is in their pocket all
 * shift, a heavy maps or payments app comes to the front, and Rush Rider,
 * with its location tracking, is gone. So the app reports those itself, once,
 * at the next launch.
 */
object ExitReasons {
    private const val PREFS = "exit_reasons"
    private const val LAST_SEEN = "last_seen_exit"

    data class Kill(val reason: String, val importance: String, val pssMb: Int, val rssMb: Int, val minutesAgo: Long)

    fun report(context: Context, wasOnline: Boolean, now: Long = System.currentTimeMillis()) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val lastSeen = prefs.getLong(LAST_SEEN, 0)
        val am = context.getSystemService(ActivityManager::class.java)
        val exits = am.getHistoricalProcessExitReasons(null, 0, 10)
        prefs.edit().putLong(LAST_SEEN, exits.maxOfOrNull { it.timestamp } ?: lastSeen).apply()
        exits.filter { it.timestamp > lastSeen }
            .mapNotNull { kill(it.reason, it.importance, it.pss, it.rss, it.timestamp, now) }
            .forEach { k ->
                Telemetry.event("app_killed", mapOf(
                    "reason" to k.reason,
                    "importance" to k.importance,
                    "pss_mb" to k.pssMb,
                    "rss_mb" to k.rssMb,
                    "minutes_ago" to k.minutesAgo,
                    "was_online" to wasOnline,
                ))
            }
    }

    /** Null for exits Measure already reports (crashes, ANRs) or that aren't kills. */
    fun kill(reason: Int, importance: Int, pssKb: Long, rssKb: Long, timestamp: Long, now: Long): Kill? {
        val name = when (reason) {
            ApplicationExitInfo.REASON_LOW_MEMORY -> "low_memory"
            ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "excessive_resource_usage"
            ApplicationExitInfo.REASON_SIGNALED -> "signaled"
            ApplicationExitInfo.REASON_FREEZER -> "freezer"
            ApplicationExitInfo.REASON_OTHER -> "other"
            ApplicationExitInfo.REASON_DEPENDENCY_DIED -> "dependency_died"
            ApplicationExitInfo.REASON_PERMISSION_CHANGE -> "permission_change"
            else -> return null // crashes, ANRs, the app's own exit, the user swiping it away
        }
        return Kill(name, importanceName(importance), (pssKb / 1024).toInt(), (rssKb / 1024).toInt(), (now - timestamp) / 60_000)
    }

    fun importanceName(importance: Int): String = when {
        importance <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND -> "foreground"
        importance <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND_SERVICE -> "foreground_service"
        importance <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_VISIBLE -> "visible"
        importance <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_PERCEPTIBLE -> "perceptible"
        importance <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_SERVICE -> "service"
        else -> "cached"
    }
}
