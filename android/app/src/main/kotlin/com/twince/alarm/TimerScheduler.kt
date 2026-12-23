package com.twince.alarm

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import java.util.UUID

object TimerScheduler {
    private const val PREFS = "timer_session"
    private const val NOTIFICATION_ID = 4201
    private val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private fun manager(context: Context) = context.getSystemService(AlarmManager::class.java)
    private fun pending(context: Context, token: Long): PendingIntent {
        val intent = Intent(context, TimerExpiryReceiver::class.java).setData(Uri.parse("twince://timer/$token"))
        return PendingIntent.getBroadcast(context, 0, intent, AlarmContract.PI_FLAGS)
    }
    private fun cancelPending(context: Context) {
        val token = prefs(context).getLong("token", 0)
        if (token != 0L) manager(context).cancel(pending(context, token))
    }
    private fun sound(context: Context): Uri {
        val uri = prefs(context).getString("soundUri", "").orEmpty()
        return if (uri.isEmpty()) RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM) else Uri.parse(uri)
    }
    private fun channelId(context: Context) = "timer_completion_" + UUID.nameUUIDFromBytes(sound(context).toString().toByteArray(Charsets.UTF_8))
    private fun ensureChannel(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        val notifications = context.getSystemService(NotificationManager::class.java)
        val id = channelId(context)
        if (notifications.getNotificationChannel(id) == null) {
            val channel = NotificationChannel(id, "Timer: " + prefs(context).getString("soundName", "Default alarm"), NotificationManager.IMPORTANCE_HIGH)
            channel.setSound(sound(context), attributes)
            channel.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            notifications.createNotificationChannel(channel)
        }
        val channel = notifications.getNotificationChannel(id)
        return channel != null && channel.importance >= NotificationManager.IMPORTANCE_DEFAULT && channel.sound != null
    }
    fun state(context: Context): Map<String, Any> {
        val store = prefs(context)
        val status = store.getString("status", "idle") ?: "idle"
        val remaining = if (status == "running") (store.getLong("deadline", 0) - SystemClock.elapsedRealtime()).coerceAtLeast(0) else store.getLong("remaining", 0)
        return mapOf("status" to status, "remainingMs" to remaining, "selectedMs" to store.getLong("selected", 0), "soundUri" to store.getString("soundUri", "").orEmpty(), "soundName" to store.getString("soundName", "Default alarm").orEmpty())
    }
    fun start(context: Context, duration: Long, uri: String, name: String): Map<String, Any> {
        require(duration > 0) { "Timer duration must be positive" }
        check(AlarmScheduler.canScheduleExact(context)) { "Allow exact alarms in Android settings to start the timer." }
        cancelPending(context)
        val token = System.currentTimeMillis().coerceAtLeast(prefs(context).getLong("token", 0) + 1)
        val deadline = SystemClock.elapsedRealtime() + duration
        check(prefs(context).edit().putString("status", "running").putLong("selected", duration).putLong("remaining", duration).putLong("deadline", deadline).putLong("token", token).putString("soundUri", uri).putString("soundName", name).commit()) { "Could not save timer" }
        try {
            val soundEnabled = ensureChannel(context)
            manager(context).setExactAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, deadline, pending(context, token))
            return state(context) + ("soundEnabled" to soundEnabled)
        } catch (error: Exception) {
            prefs(context).edit().putString("status", "idle").commit()
            throw error
        }
    }
    fun pause(context: Context): Map<String, Any> {
        val store = prefs(context)
        if (store.getString("status", "idle") == "running") {
            val remaining = store.getLong("deadline", 0) - SystemClock.elapsedRealtime()
            if (remaining <= 0) { fire(context, store.getLong("token", 0)); return state(context) }
            cancelPending(context)
            check(store.edit().putString("status", "paused").putLong("remaining", remaining).commit()) { "Could not pause timer" }
        }
        return state(context)
    }
    fun resume(context: Context): Map<String, Any> {
        val store = prefs(context)
        if (store.getString("status", "idle") != "paused") return state(context)
        val selected = store.getLong("selected", 0)
        val result = start(context, store.getLong("remaining", 0), store.getString("soundUri", "").orEmpty(), store.getString("soundName", "Default alarm").orEmpty())
        check(store.edit().putLong("selected", selected).commit()) { "Could not save timer" }
        return result + ("selectedMs" to selected)
    }
    fun reset(context: Context): Map<String, Any> {
        cancelPending(context)
        check(prefs(context).edit().putString("status", "idle").putLong("remaining", 0).commit()) { "Could not reset timer" }
        return state(context)
    }
    fun fire(context: Context, token: Long) {
        val store = prefs(context)
        if (token == 0L || store.getLong("token", 0) != token || store.getString("status", "idle") != "running") return
        if (SystemClock.elapsedRealtime() < store.getLong("deadline", 0)) return
        if (!store.edit().putString("status", "finished").putLong("remaining", 0).commit()) return
        ensureChannel(context)
        val content = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP), AlarmContract.PI_FLAGS)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(context, channelId(context)) else Notification.Builder(context).setSound(sound(context), attributes).setPriority(Notification.PRIORITY_HIGH)
        val notification = builder.setSmallIcon(android.R.drawable.ic_lock_idle_alarm).setContentTitle("Timer finished").setContentText("Your timer has finished.").setContentIntent(content).setAutoCancel(true).setVisibility(Notification.VISIBILITY_PUBLIC).build()
        try { context.getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, notification) } catch (_: SecurityException) { }
    }
}

class TimerExpiryReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        TimerScheduler.fire(context, intent.data?.lastPathSegment?.toLongOrNull() ?: 0)
    }
}
