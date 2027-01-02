import os

PKG_DIR = 'android/app/src/main/kotlin/com/adamchat/adam_chat_flutter'
os.makedirs(PKG_DIR, exist_ok=True)


def w(name, code):
    with open(f'{PKG_DIR}/{name}', 'w', encoding='utf-8') as f:
        f.write(code.lstrip('\n'))


w('CallKeepAliveService.kt', '''
package com.adamchat.adam_chat_flutter

import android.app.*
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.annotation.Keep
import androidx.core.app.NotificationCompat

@Keep
class CallKeepAliveService : Service() {
    companion object {
        private const val CHANNEL_ID = "adam_chat_keepalive"
        private const val NOTIF_ID = 77019
        fun startSafely(context: Context) {
            try {
                val i = Intent(context, CallKeepAliveService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(i)
                else context.startService(i)
            } catch (_: Exception) {}
        }
    }
    override fun onBind(intent: Intent?): IBinder? = null
    override fun onCreate() { super.onCreate(); promote() }
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int { promote(); return START_STICKY }

    private fun promote() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm.getNotificationChannel(CHANNEL_ID) == null) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL_ID, "حالة اتصال مكالمات Adam Chat", NotificationManager.IMPORTANCE_MIN).apply {
                description = "يبقي استقبال المكالمات والرسائل نشطاً عند إغلاق التطبيق"
                setShowBadge(false); setSound(null, null); enableVibration(false)
                lockscreenVisibility = Notification.VISIBILITY_SECRET
            })
        }
        val pi = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java).apply { flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val icon = resources.getIdentifier("ic_stat_onesignal_default", "drawable", packageName).let { if (it != 0) it else android.R.drawable.stat_notify_chat }
        val notif = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(icon).setColor(0xFF7C3AED.toInt())
            .setContentTitle("Adam Chat").setContentText("جاهز لاستقبال المكالمات")
            .setPriority(NotificationCompat.PRIORITY_MIN).setVisibility(NotificationCompat.VISIBILITY_SECRET)
            .setOngoing(true).setSilent(true).setContentIntent(pi).build()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_REMOTE_MESSAGING)
            } else startForeground(NOTIF_ID, notif)
        } catch (_: Exception) {}
    }
}
''')

w('BootReceiver.kt', '''
package com.adamchat.adam_chat_flutter

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.annotation.Keep

@Keep
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val act = intent.action ?: return
        if (act == Intent.ACTION_BOOT_COMPLETED || act == Intent.ACTION_MY_PACKAGE_REPLACED) {
            CallKeepAliveService.startSafely(context)
        }
    }
}
''')

w('MainActivity.kt', '''
package com.adamchat.adam_chat_flutter

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.*
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private var channel: MethodChannel? = null
        fun dispatchCallActionIfAlive(action: String, callId: String, chatId: String) {
            val ch = channel ?: return
            if (callId.isEmpty()) return
            Handler(Looper.getMainLooper()).post {
                ch.invokeMethod("onCallAction", mapOf("action" to action, "callId" to callId, "chatId" to chatId))
            }
        }
    }
    private var initialCallAction: Map<String, String>? = null
    private fun extractCallAction(i: Intent?): Map<String, String>? {
        val a = i?.getStringExtra("callAction") ?: return null
        val c = i.getStringExtra("callId") ?: ""
        if (c.isEmpty()) return null
        return mapOf("action" to a, "callId" to c, "chatId" to (i.getStringExtra("chatId") ?: ""))
    }
    override fun onCreate(s: Bundle?) {
        super.onCreate(s)
        initialCallAction = extractCallAction(intent)
        CallKeepAliveService.startSafely(applicationContext)
    }
    override fun onResume() {
        super.onResume()
        CallKeepAliveService.startSafely(applicationContext)
        promptNextLockScreenPermission()
    }
    private fun promptNextLockScreenPermission() {
        val prefs = getSharedPreferences("adam_prefs", Context.MODE_PRIVATE)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (!nm.canUseFullScreenIntent() && !prefs.getBoolean("asked_fsi_v2", false)) {
                prefs.edit().putBoolean("asked_fsi_v2", true).apply()
                try { startActivity(Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, Uri.parse("package:$packageName"))) } catch (_: Exception) {}
                return
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this) && !prefs.getBoolean("asked_overlay_v2", false)) {
            prefs.edit().putBoolean("asked_overlay_v2", true).apply()
            try { startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName"))) } catch (_: Exception) {}
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            if (!pm.isIgnoringBatteryOptimizations(packageName) && !prefs.getBoolean("asked_battery_v2", false)) {
                prefs.edit().putBoolean("asked_battery_v2", true).apply()
                try { startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName"))) } catch (_: Exception) {}
            }
        }
    }
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val payload = extractCallAction(intent) ?: return
        val ch = channel
        if (ch != null) Handler(Looper.getMainLooper()).post { ch.invokeMethod("onCallAction", payload) }
        else initialCallAction = payload
    }
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "adam_chat/native_call")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            if (call.method == "getInitialCallAction") { val out = initialCallAction; initialCallAction = null; result.success(out) }
            else result.notImplemented()
        }
    }
}
''')
