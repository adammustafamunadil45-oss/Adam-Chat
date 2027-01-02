import os

PKG_DIR = 'android/app/src/main/kotlin/com/adamchat/adam_chat_flutter'
os.makedirs(PKG_DIR, exist_ok=True)


def w(name, code):
    with open(f'{PKG_DIR}/{name}', 'w', encoding='utf-8') as f:
        f.write(code.lstrip('\n'))


w('IncomingCallActivity.kt', '''
package com.adamchat.adam_chat_flutter

import android.app.Activity
import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.graphics.*
import android.graphics.drawable.GradientDrawable
import android.media.AudioAttributes
import android.media.Ringtone
import android.media.RingtoneManager
import android.os.*
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import java.lang.ref.WeakReference
import java.net.HttpURLConnection
import java.net.URL

class IncomingCallActivity : Activity() {
    companion object {
        private var currentRef: WeakReference<IncomingCallActivity>? = null
        private var currentCallId: String = ""

        fun dismissIfOpen(callId: String) {
            val act = currentRef?.get() ?: return
            if (callId.isEmpty() || currentCallId == callId) {
                act.runOnUiThread { act.closeCleanly() }
            }
        }
    }

    private var ringtone: Ringtone? = null
    private var vibrator: Vibrator? = null
    private var notifId: Int = 0
    private var callId: String = ""
    private var chatId: String = ""
    private var appOrigin: String = ""
    private var calleeName: String = "Adam Chat"
    private var rejectToken: String = ""
    private val handler = Handler(Looper.getMainLooper())
    private val timeoutRunnable = Runnable { closeCleanly() }

    private fun dp(v: Int): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP, v.toFloat(), resources.displayMetrics
    ).toInt()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        }
        @Suppress("DEPRECATION")
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON or WindowManager.LayoutParams.FLAG_ALLOW_LOCK_WHILE_SCREEN_ON)

        callId = intent.getStringExtra("callId") ?: ""
        chatId = intent.getStringExtra("chatId") ?: ""
        appOrigin = intent.getStringExtra("appOrigin") ?: ""
        calleeName = intent.getStringExtra("calleeName") ?: "Adam Chat"
        rejectToken = intent.getStringExtra("rejectToken") ?: ""
        val callerName = intent.getStringExtra("callerName") ?: "Adam Chat"
        val callType = intent.getStringExtra("callType") ?: "voice"
        val avatarUrl = intent.getStringExtra("senderAvatarUrl") ?: ""
        notifId = intent.getIntExtra("notifId", 0)

        currentRef = WeakReference(this)
        currentCallId = callId

        val root = FrameLayout(this).apply {
            background = GradientDrawable(
                GradientDrawable.Orientation.TOP_BOTTOM,
                intArrayOf(Color.parseColor("#0F172A"), Color.parseColor("#0B141A"), Color.parseColor("#050A0E"))
            )
            setPadding(dp(24), dp(52), dp(24), dp(46))
        }

        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }

        val badge = TextView(this).apply {
            text = "آدم شات • مكالمة مشفّرة بالكامل"
            setTextColor(Color.parseColor("#A7F3D0"))
            textSize = 12f
            setTypeface(null, Typeface.BOLD)
            setPadding(dp(14), dp(6), dp(14), dp(6))
            background = GradientDrawable().apply {
                setColor(Color.argb(28, 255, 255, 255))
                cornerRadius = dp(50).toFloat()
                setStroke(dp(1), Color.argb(40, 255, 255, 255))
            }
        }
        col.addView(badge, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT))

        val nameView = TextView(this).apply {
            text = callerName
            setTextColor(Color.WHITE)
            textSize = 29f
            setTypeface(null, Typeface.BOLD)
            gravity = Gravity.CENTER
        }
        col.addView(nameView, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = dp(18) })

        val subView = TextView(this).apply {
            text = if (callType == "video") "📹 مكالمة فيديو واردة..." else "📞 مكالمة صوتية واردة..."
            setTextColor(Color.parseColor("#E2E8F0"))
            textSize = 15f
            gravity = Gravity.CENTER
        }
        col.addView(subView, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = dp(8) })
        col.addView(View(this), LinearLayout.LayoutParams(1, 0, 1f))

        val avatarBox = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#7C3AED"))
                setStroke(dp(3), Color.argb(70, 255, 255, 255))
            }
        }
        val initialText = TextView(this).apply {
            text = callerName.trim().firstOrNull()?.uppercaseChar()?.toString() ?: "A"
            setTextColor(Color.WHITE)
            textSize = 44f
            setTypeface(null, Typeface.BOLD)
            gravity = Gravity.CENTER
        }
        val avatarImage = ImageView(this).apply {
            scaleType = ImageView.ScaleType.CENTER_CROP
            visibility = View.GONE
        }
        avatarBox.addView(initialText, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        avatarBox.addView(avatarImage, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        col.addView(avatarBox, LinearLayout.LayoutParams(dp(136), dp(136)))
        col.addView(View(this), LinearLayout.LayoutParams(1, 0, 1f))

        val buttonsRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }

        buttonsRow.addView(
            buildBtn("✕", "رفض", Color.parseColor("#EF4444")) {
                stopAlertMedia()
                cancelCallNotification()
                CallRejectReporter.reportDeclineAsync(appOrigin, callId, chatId, calleeName, rejectToken)
                MainActivity.dispatchCallActionIfAlive("reject", callId, chatId)
                closeCleanly()
            },
            LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { marginEnd = dp(56) }
        )

        buttonsRow.addView(
            buildBtn(if (callType == "video") "🎥" else "📞", if (callType == "video") "قبول فيديو" else "قبول", Color.parseColor("#10B981")) {
                stopAlertMedia()
                cancelCallNotification()
                val launch = Intent(this, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                    putExtra("callAction", "accept")
                    putExtra("callId", callId)
                    putExtra("chatId", chatId)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    (getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager).requestDismissKeyguard(this, null)
                }
                startActivity(launch)
                closeCleanly()
            },
            LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT)
        )

        col.addView(buttonsRow, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        root.addView(col, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        setContentView(root)

        if (avatarUrl.startsWith("https://")) {
            Thread {
                try {
                    val conn = (URL(avatarUrl).openConnection() as HttpURLConnection).apply { connectTimeout = 3500; readTimeout = 3500 }
                    val raw = conn.inputStream.use { BitmapFactory.decodeStream(it) }
                    if (raw != null && !isFinishing) {
                        val circ = toCircle(raw)
                        runOnUiThread {
                            avatarImage.setImageBitmap(circ)
                            avatarImage.visibility = View.VISIBLE
                            initialText.visibility = View.GONE
                        }
                    }
                } catch (_: Exception) {}
            }.start()
        }

        startAlertMedia()
        handler.postDelayed(timeoutRunnable, 45_000L)
    }

    private fun buildBtn(sym: String, lbl: String, bg: Int, onClick: () -> Unit): LinearLayout {
        val wrap = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            isClickable = true
            isFocusable = true
            setOnClickListener { onClick() }
        }
        val c = TextView(this).apply {
            text = sym; setTextColor(Color.WHITE); textSize = 24f; setTypeface(null, Typeface.BOLD); gravity = Gravity.CENTER
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(bg) }
        }
        val t = TextView(this).apply {
            text = lbl; setTextColor(Color.WHITE); textSize = 14f; setTypeface(null, Typeface.BOLD); gravity = Gravity.CENTER
        }
        wrap.addView(c, LinearLayout.LayoutParams(dp(72), dp(72)))
        wrap.addView(t, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = dp(10) })
        return wrap
    }

    private fun toCircle(src: Bitmap): Bitmap {
        val s = minOf(src.width, src.height)
        val sq = Bitmap.createBitmap(src, (src.width - s) / 2, (src.height - s) / 2, s, s)
        val out = Bitmap.createBitmap(s, s, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val p = Paint(Paint.ANTI_ALIAS_FLAG)
        canvas.drawCircle(s / 2f, s / 2f, s / 2f, p)
        p.xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
        canvas.drawBitmap(sq, 0f, 0f, p)
        return out
    }

    private fun startAlertMedia() {
        try {
            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            ringtone = RingtoneManager.getRingtone(applicationContext, uri)?.apply {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    isLooping = true
                    audioAttributes = AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                }
                play()
            }
        } catch (_: Exception) {}
        try {
            vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
            } else {
                @Suppress("DEPRECATION") getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            }
            val pat = longArrayOf(0, 700, 900)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vibrator?.vibrate(VibrationEffect.createWaveform(pat, 0))
            } else {
                @Suppress("DEPRECATION") vibrator?.vibrate(pat, 0)
            }
        } catch (_: Exception) {}
    }

    private fun stopAlertMedia() {
        try { ringtone?.stop() } catch (_: Exception) {}
        ringtone = null
        try { vibrator?.cancel() } catch (_: Exception) {}
        vibrator = null
    }

    private fun cancelCallNotification() {
        if (notifId != 0) (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(notifId)
    }

    private fun closeCleanly() {
        handler.removeCallbacks(timeoutRunnable)
        stopAlertMedia()
        if (currentRef?.get() === this) { currentRef = null; currentCallId = "" }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) finishAndRemoveTask() else finish()
    }

    override fun onDestroy() {
        handler.removeCallbacks(timeoutRunnable)
        stopAlertMedia()
        if (currentRef?.get() === this) { currentRef = null; currentCallId = "" }
        super.onDestroy()
    }
}
''')
