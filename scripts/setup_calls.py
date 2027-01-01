import os

PKG_DIR = 'android/app/src/main/kotlin/com/adamchat/adam_chat_flutter'
os.makedirs(PKG_DIR, exist_ok=True)


def w(name, code):
    with open(f'{PKG_DIR}/{name}', 'w', encoding='utf-8') as f:
        f.write(code.lstrip('\n'))


w('NotificationServiceExtension.kt', '''
package com.adamchat.adam_chat_flutter

import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.annotation.Keep
import androidx.core.app.NotificationCompat
import com.onesignal.notifications.INotificationReceivedEvent
import com.onesignal.notifications.INotificationServiceExtension

@Keep
class NotificationServiceExtension : INotificationServiceExtension {
    override fun onNotificationReceived(event: INotificationReceivedEvent) {
        val context = event.context
        val data = event.notification.additionalData ?: return
        val kind = data.optString("kind", "")

        if (kind == "cancel_message_notification") {
            val messageId = data.optString("messageId", "")
            if (messageId.isNotEmpty()) {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                nm.cancel(messageId.hashCode() and 0x7fffffff)
            }
            event.preventDefault()
            return
        }

        if (kind == "cancel_call_notification") {
            val callId = data.optString("callId", "")
            if (callId.isNotEmpty()) {
                val notifId = (callId.hashCode() and 0x7fffffff).let { if (it == 0) 991001 else it }
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                nm.cancel(notifId)
                IncomingCallActivity.dismissIfOpen(callId)
            }
            event.preventDefault()
            return
        }

        if (kind != "incoming_call") return
        event.preventDefault()

        val callId = data.optString("callId", "")
        if (callId.isEmpty()) return
        val chatId = data.optString("chatId", "")
        val callerName = data.optString("callerName", "Adam Chat").ifBlank { "Adam Chat" }
        val callType = data.optString("callType", "voice")
        val avatarUrl = data.optString("senderAvatarUrl", "")
        val defOrigin = "https://ais-pre-vbjtpeobjqnrbhuqhxaz3c-474035941835.europe-west2.run.app"
        val appOrigin = data.optString("appOrigin", defOrigin).ifBlank { defOrigin }
        val calleeName = data.optString("calleeName", "Adam Chat").ifBlank { "Adam Chat" }
        val rejectToken = data.optString("rejectToken", "")
        val notifId = (callId.hashCode() and 0x7fffffff).let { if (it == 0) 991001 else it }

        try {
            val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
            if (!pm.isInteractive) {
                @Suppress("DEPRECATION")
                val wl = pm.newWakeLock(
                    PowerManager.SCREEN_BRIGHT_WAKE_LOCK or
                        PowerManager.ACQUIRE_CAUSES_WAKEUP or
                        PowerManager.ON_AFTER_RELEASE,
                    "AdamChat:IncomingCallWake"
                )
                wl.acquire(5_000L)
            }
        } catch (_: Exception) {}

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channelId = "adam_chat_calls"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm.getNotificationChannel(channelId) == null) {
            val ringtoneUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            val channel = NotificationChannel(channelId, "مكالمات Adam Chat الواردة", NotificationManager.IMPORTANCE_HIGH).apply {
                description = "تنبيهات المكالمات الصوتية والفيديو الواردة مع شاشة كاملة على شاشة القفل"
                enableVibration(true)
                setBypassDnd(true)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                setSound(ringtoneUri, attrs)
            }
            nm.createNotificationChannel(channel)
        }

        val fullScreenIntent = Intent(context, IncomingCallActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or Intent.FLAG_ACTIVITY_NO_USER_ACTION
            putExtra("callId", callId)
            putExtra("chatId", chatId)
            putExtra("callerName", callerName)
            putExtra("callType", callType)
            putExtra("senderAvatarUrl", avatarUrl)
            putExtra("appOrigin", appOrigin)
            putExtra("calleeName", calleeName)
            putExtra("rejectToken", rejectToken)
            putExtra("notifId", notifId)
        }
        val fullScreenPendingIntent = PendingIntent.getActivity(
            context, notifId, fullScreenIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val acceptIntent = Intent(context, CallActionReceiver::class.java).apply {
            action = CallActionReceiver.ACTION_ACCEPT
            putExtra("callId", callId)
            putExtra("chatId", chatId)
            putExtra("notifId", notifId)
        }
        val acceptPending = PendingIntent.getBroadcast(
            context, notifId + 1, acceptIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val declineIntent = Intent(context, CallActionReceiver::class.java).apply {
            action = CallActionReceiver.ACTION_DECLINE
            putExtra("callId", callId)
            putExtra("chatId", chatId)
            putExtra("appOrigin", appOrigin)
            putExtra("calleeName", calleeName)
            putExtra("rejectToken", rejectToken)
            putExtra("notifId", notifId)
        }
        val declinePending = PendingIntent.getBroadcast(
            context, notifId + 2, declineIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val smallIconRes = context.resources.getIdentifier(
            "ic_stat_onesignal_default", "drawable", context.packageName
        ).let { if (it != 0) it else android.R.drawable.sym_call_incoming }

        val subtitle = if (callType == "video") "📹 مكالمة فيديو واردة..." else "📞 مكالمة صوتية واردة..."

        val builder = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(smallIconRes)
            .setColor(0xFF7C3AED.toInt())
            .setContentTitle(callerName)
            .setContentText(subtitle)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setOngoing(true)
            .setAutoCancel(false)
            .setTimeoutAfter(45_000L)
            .setContentIntent(fullScreenPendingIntent)
            .setFullScreenIntent(fullScreenPendingIntent, true)
            .addAction(0, "✅ قبول", acceptPending)
            .addAction(0, "❌ رفض", declinePending)

        nm.notify(notifId, builder.build())

        val canDrawOverlay = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && Settings.canDrawOverlays(context))
        val km = context.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        val pmCheck = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val screenLocked = (km?.isKeyguardLocked == true) || (pmCheck?.isInteractive == false)
        val canFsi = Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE || nm.canUseFullScreenIntent()

        if (canDrawOverlay || (screenLocked && canFsi)) {
            try { context.startActivity(fullScreenIntent) } catch (_: Exception) {}
        }
    }
}
''')

w('CallActionReceiver.kt', '''
package com.adamchat.adam_chat_flutter

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

object CallRejectReporter {
    fun reportDeclineAsync(
        appOrigin: String, callId: String, chatId: String,
        calleeName: String, rejectToken: String, onDone: (() -> Unit)? = null
    ) {
        if (callId.isEmpty() || rejectToken.isEmpty()) { onDone?.invoke(); return }
        val baseUrl = appOrigin.trimEnd('/').ifBlank {
            "https://ais-pre-vbjtpeobjqnrbhuqhxaz3c-474035941835.europe-west2.run.app"
        }
        Thread {
            try {
                val conn = (URL("$baseUrl/api/calls/reject-push").openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 6000
                    readTimeout = 6000
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json; charset=UTF-8")
                }
                val payload = JSONObject().apply {
                    put("callId", callId)
                    put("chatId", chatId)
                    put("calleeName", calleeName.ifBlank { "Adam Chat" })
                    put("rejectToken", rejectToken)
                }.toString()
                conn.outputStream.use { it.write(payload.toByteArray(Charsets.UTF_8)) }
                conn.responseCode
                conn.disconnect()
            } catch (_: Exception) {
            } finally {
                onDone?.invoke()
            }
        }.start()
    }
}

class CallActionReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_ACCEPT = "com.adamchat.adam_chat_flutter.ACTION_CALL_ACCEPT"
        const val ACTION_DECLINE = "com.adamchat.adam_chat_flutter.ACTION_CALL_DECLINE"
    }

    override fun onReceive(context: Context, intent: Intent) {
        val callId = intent.getStringExtra("callId") ?: ""
        val chatId = intent.getStringExtra("chatId") ?: ""
        val appOrigin = intent.getStringExtra("appOrigin") ?: ""
        val calleeName = intent.getStringExtra("calleeName") ?: "Adam Chat"
        val rejectToken = intent.getStringExtra("rejectToken") ?: ""
        val notifId = intent.getIntExtra("notifId", 0)

        if (notifId != 0) {
            (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(notifId)
        }
        IncomingCallActivity.dismissIfOpen(callId)

        when (intent.action) {
            ACTION_ACCEPT -> {
                val launch = Intent(context, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                    putExtra("callAction", "accept")
                    putExtra("callId", callId)
                    putExtra("chatId", chatId)
                }
                context.startActivity(launch)
            }
            ACTION_DECLINE -> {
                MainActivity.dispatchCallActionIfAlive("reject", callId, chatId)
                val pendingResult = goAsync()
                CallRejectReporter.reportDeclineAsync(appOrigin, callId, chatId, calleeName, rejectToken) {
                    try { pendingResult.finish() } catch (_: Exception) {}
                }
            }
        }
    }
}
''')
