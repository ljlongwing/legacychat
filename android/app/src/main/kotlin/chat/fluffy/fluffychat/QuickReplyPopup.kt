package chat.fluffy.fluffychat

import android.app.ActivityOptions
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.RemoteInput
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.BitmapFactory
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.text.TextUtils
import android.util.TypedValue
import android.view.GestureDetector
import android.view.Gravity
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.ImageButton
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.core.graphics.drawable.RoundedBitmapDrawableFactory
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.math.abs

/**
 * LJ fork: quick-reply popup drawn over other apps when a message arrives.
 * One card per chat; swipe sideways between chats. Reply / Mark read / Open
 * fire the chat's own notification actions, exactly like the system's inline
 * reply, so sending reuses the existing notification code path in Dart.
 * Only while the screen is on and unlocked, DND is off and LegacyChat is not
 * on screen. Needs "Display over other apps".
 */
object QuickReplyPopup {
    private const val CHANNEL = "io.github.ljlongwing.legacychat/popup"
    private const val MAX_LINES = 3

    private class Card(
        val id: Int, val title: String, val subtitle: String,
        val lines: MutableList<String>, var avatar: ByteArray?,
    ) { var draft = "" }

    private val main = Handler(Looper.getMainLooper())
    private val cards = mutableListOf<Card>()
    private var index = 0
    private var app: Context? = null
    private var root: FrameLayout? = null
    private var params: WindowManager.LayoutParams? = null
    private val pruneTask = Runnable { prune() }

    /** Set by MainActivity: no popups while LegacyChat itself is on screen. */
    @Volatile var appVisible = false
        set(value) { field = value; if (value) main.post { hideAll() } }

    fun register(context: Context, engine: FlutterEngine) {
        val ctx = context.applicationContext
        app = ctx
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "canDraw" -> result.success(Settings.canDrawOverlays(ctx))
                "requestPermission" -> {
                    ctx.startActivity(
                        Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:${ctx.packageName}"))
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    )
                    result.success(null)
                }
                "show" -> {
                    val a = call.arguments<Map<String, Any?>>()!!
                    main.post {
                        show(
                            ctx, (a["id"] as Number).toInt(), a["title"] as String,
                            a["subtitle"] as? String ?: "", a["body"] as String, a["avatar"] as? ByteArray,
                        )
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun allowedNow(ctx: Context): Boolean {
        if (appVisible || !Settings.canDrawOverlays(ctx)) return false
        if (!(ctx.getSystemService(Context.POWER_SERVICE) as PowerManager).isInteractive) return false
        if ((ctx.getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager).isKeyguardLocked) return false
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return nm.currentInterruptionFilter == NotificationManager.INTERRUPTION_FILTER_ALL
    }

    private fun show(ctx: Context, id: Int, title: String, subtitle: String, body: String, avatar: ByteArray?) {
        if (!allowedNow(ctx)) return
        val card = cards.firstOrNull { it.id == id }
            ?: Card(id, title, subtitle, mutableListOf(), avatar).also { cards.add(it) }
        card.lines.add(body)
        while (card.lines.size > MAX_LINES) card.lines.removeAt(0)
        if (avatar != null) card.avatar = avatar
        index = cards.indexOf(card)
        render(ctx)
    }

    // ---- window ----

    private fun dp(ctx: Context, v: Int) =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v.toFloat(), ctx.resources.displayMetrics).toInt()

    private fun render(ctx: Context) {
        if (cards.isEmpty()) return hideAll()
        index = index.coerceIn(0, cards.size - 1)
        val wm = ctx.getSystemService(Context.WINDOW_SERVICE) as WindowManager
        val frame = root ?: object : FrameLayout(ctx) {
            override fun dispatchKeyEvent(event: KeyEvent): Boolean {
                if (event.keyCode == KeyEvent.KEYCODE_BACK && event.action == KeyEvent.ACTION_UP) {
                    hideAll(); return true
                }
                return super.dispatchKeyEvent(event)
            }
        }.also { f ->
            f.setOnTouchListener { _, e ->
                if (e.action == MotionEvent.ACTION_OUTSIDE) hideAll()
                false
            }
            val p = WindowManager.LayoutParams(
                WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.WRAP_CONTENT,
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                    WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                    WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH,
                PixelFormat.TRANSLUCENT,
            ).apply {
                // Centered: clear of the system's own notification at the top.
                gravity = Gravity.CENTER
                softInputMode = WindowManager.LayoutParams.SOFT_INPUT_ADJUST_NOTHING
            }
            wm.addView(f, p)
            root = f; params = p
            main.postDelayed(pruneTask, 3000)
        }
        frame.removeAllViews()
        frame.addView(buildCard(ctx, cards[index]))
    }

    /** Drop cards whose notification is gone (read or answered elsewhere). */
    private fun prune() {
        val ctx = app ?: return
        if (root == null) return
        val active = (ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
            .activeNotifications.map { it.id }.toSet()
        if (cards.removeAll { it.id !in active }) render(ctx)
        if (root != null) main.postDelayed(pruneTask, 3000)
    }

    private fun hideAll() {
        val ctx = app
        val f = root
        cards.clear()
        root = null; params = null
        main.removeCallbacks(pruneTask)
        if (ctx != null && f != null) {
            try { (ctx.getSystemService(Context.WINDOW_SERVICE) as WindowManager).removeView(f) } catch (_: Exception) {}
        }
    }

    private fun remove(card: Card) {
        cards.remove(card)
        app?.let { render(it) }
    }

    /** Let the window take the keyboard (only once the user taps Reply). */
    private fun makeFocusable(ctx: Context, input: EditText) {
        val p = params ?: return
        val f = root ?: return
        if (p.flags and WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE != 0) {
            p.flags = p.flags and WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE.inv()
            // Move up while typing so the keyboard doesn't cover the card.
            p.gravity = Gravity.TOP
            p.y = dp(ctx, 72)
            (ctx.getSystemService(Context.WINDOW_SERVICE) as WindowManager).updateViewLayout(f, p)
        }
        input.requestFocus()
        input.postDelayed({
            (ctx.getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager)
                .showSoftInput(input, InputMethodManager.SHOW_IMPLICIT)
        }, 100)
    }

    /** The app's own look: theme color + light/dark from LegacyChat's settings. */
    private class Palette(val dark: Boolean, val accent: Int, val onAccent: Int,
                          val surface: Int, val field: Int, val fg: Int, val muted: Int)

    private fun blend(a: Int, b: Int, t: Float) = android.graphics.Color.rgb(
        (android.graphics.Color.red(a) * (1 - t) + android.graphics.Color.red(b) * t).toInt(),
        (android.graphics.Color.green(a) * (1 - t) + android.graphics.Color.green(b) * t).toInt(),
        (android.graphics.Color.blue(a) * (1 - t) + android.graphics.Color.blue(b) * t).toInt(),
    )

    private fun palette(ctx: Context): Palette {
        val prefs = ctx.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val mode = try { prefs.getString("flutter.theme_mode", "system") } catch (_: Exception) { "system" }
        val dark = when (mode) {
            "dark" -> true
            "light" -> false
            else -> ctx.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
        }
        val seed = try {
            if (prefs.contains("flutter.primary_color")) prefs.getLong("flutter.primary_color", 0L).toInt() else null
        } catch (_: Exception) { null } ?: if (Build.VERSION.SDK_INT >= 31) {
            ctx.getColor(if (dark) android.R.color.system_accent1_200 else android.R.color.system_accent1_600)
        } else 0xFF5625BA.toInt()
        val accent = if (dark) blend(seed, android.graphics.Color.WHITE, 0.45f) else blend(seed, android.graphics.Color.BLACK, 0.1f)
        val onAccent = if (dark) 0xFF1C1B1F.toInt() else android.graphics.Color.WHITE
        val base = if (dark) 0xFF1C1B1F.toInt() else android.graphics.Color.WHITE
        return Palette(
            dark, accent, onAccent,
            surface = blend(base, seed, if (dark) 0.10f else 0.05f),
            field = blend(base, seed, if (dark) 0.20f else 0.10f),
            fg = if (dark) 0xFFE6E1E5.toInt() else 0xFF1C1B1F.toInt(),
            muted = if (dark) 0xFFB0ABB4.toInt() else 0xFF5F5B64.toInt(),
        )
    }

    private fun pill(color: Int, radius: Float) = GradientDrawable().apply { cornerRadius = radius; setColor(color) }

    private fun ripple(color: Int, content: android.graphics.drawable.Drawable?, radius: Float) =
        android.graphics.drawable.RippleDrawable(
            android.content.res.ColorStateList.valueOf((color and 0x00FFFFFF) or 0x33000000),
            content, pill(android.graphics.Color.WHITE, radius),
        )

    private fun buildCard(ctx: Context, card: Card): View {
        val c = palette(ctx)
        val medium = android.graphics.Typeface.create("sans-serif-medium", android.graphics.Typeface.NORMAL)

        // Outer padding leaves room for the shadow.
        val holder = FrameLayout(ctx).apply { setPadding(dp(ctx, 12), dp(ctx, 12), dp(ctx, 12), dp(ctx, 20)) }
        val box = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(ctx, 16), dp(ctx, 14), dp(ctx, 10), dp(ctx, 12))
            background = pill(c.surface, dp(ctx, 28).toFloat())
            elevation = dp(ctx, 12).toFloat()
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
        }
        holder.addView(box)

        // Header: avatar, name + network, "2 / 5", close.
        val header = LinearLayout(ctx).apply { gravity = Gravity.CENTER_VERTICAL }
        val size = dp(ctx, 44)
        val bmp = card.avatar?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }
        header.addView(if (bmp != null) ImageView(ctx).apply {
            setImageDrawable(RoundedBitmapDrawableFactory.create(ctx.resources, bmp).apply { isCircular = true })
            layoutParams = LinearLayout.LayoutParams(size, size)
        } else TextView(ctx).apply {
            text = card.title.trim().firstOrNull()?.uppercase() ?: "?"
            gravity = Gravity.CENTER; textSize = 18f; typeface = medium
            setTextColor(c.onAccent)
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(c.accent) }
            layoutParams = LinearLayout.LayoutParams(size, size)
        })
        val names = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(ctx, 12), 0, dp(ctx, 4), 0)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        names.addView(TextView(ctx).apply {
            text = card.title; setTextColor(c.fg); textSize = 17f; typeface = medium; maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        })
        if (card.subtitle.isNotEmpty()) names.addView(TextView(ctx).apply {
            text = card.subtitle; setTextColor(c.accent); textSize = 12f; typeface = medium; maxLines = 1
            setPadding(dp(ctx, 8), dp(ctx, 2), dp(ctx, 8), dp(ctx, 2))
            background = pill(c.field, dp(ctx, 10).toFloat())
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT)
                .apply { topMargin = dp(ctx, 3) }
        })
        header.addView(names)
        if (cards.size > 1) header.addView(TextView(ctx).apply {
            text = "${index + 1} / ${cards.size}"; setTextColor(c.muted); textSize = 13f
        })
        header.addView(ImageButton(ctx).apply {
            setImageResource(R.drawable.ic_popup_close); setColorFilter(c.muted)
            background = ripple(c.fg, null, dp(ctx, 20).toFloat())
            contentDescription = "Close"
            layoutParams = LinearLayout.LayoutParams(dp(ctx, 40), dp(ctx, 40))
            setOnClickListener { remove(card) }
        })
        box.addView(header)

        box.addView(TextView(ctx).apply {
            text = card.lines.joinToString("\n\n")
            setTextColor(c.fg); textSize = 15.5f; maxLines = 8
            setLineSpacing(0f, 1.15f)
            ellipsize = TextUtils.TruncateAt.END
            setPadding(dp(ctx, 2), dp(ctx, 12), dp(ctx, 8), dp(ctx, 14))
        })

        // Reply row: pill field + round send button.
        val row = LinearLayout(ctx).apply { gravity = Gravity.CENTER_VERTICAL }
        val input = EditText(ctx).apply {
            hint = "Reply"; setText(card.draft); setTextColor(c.fg); setHintTextColor(c.muted); textSize = 15.5f
            maxLines = 4; imeOptions = EditorInfo.IME_ACTION_SEND
            inputType = EditorInfo.TYPE_CLASS_TEXT or EditorInfo.TYPE_TEXT_FLAG_CAP_SENTENCES or
                EditorInfo.TYPE_TEXT_FLAG_MULTI_LINE or EditorInfo.TYPE_TEXT_FLAG_AUTO_CORRECT
            background = pill(c.field, dp(ctx, 24).toFloat())
            setPadding(dp(ctx, 18), dp(ctx, 12), dp(ctx, 18), dp(ctx, 12))
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            setOnTouchListener { v, e ->
                if (e.action == MotionEvent.ACTION_DOWN) makeFocusable(ctx, v as EditText)
                false
            }
            addTextChangedListener(object : android.text.TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, d: Int) {}
                override fun onTextChanged(s: CharSequence?, a: Int, b: Int, d: Int) {}
                override fun afterTextChanged(s: android.text.Editable?) { card.draft = s?.toString() ?: "" }
            })
        }
        val send = {
            val text = input.text.toString().trim()
            if (text.isNotEmpty()) {
                if (reply(ctx, card.id, text)) remove(card)
                else { Toast.makeText(ctx, "Couldn't reply here; open the chat", Toast.LENGTH_SHORT).show() }
            }
        }
        input.setOnEditorActionListener { _, action, _ ->
            if (action == EditorInfo.IME_ACTION_SEND) { send(); true } else false
        }
        row.addView(input)
        row.addView(ImageButton(ctx).apply {
            setImageResource(R.drawable.ic_popup_send); setColorFilter(c.onAccent)
            background = ripple(c.onAccent, GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(c.accent) }, dp(ctx, 24).toFloat())
            contentDescription = "Send"
            layoutParams = LinearLayout.LayoutParams(dp(ctx, 48), dp(ctx, 48)).apply { leftMargin = dp(ctx, 8) }
            setOnClickListener { send() }
        })
        box.addView(row)

        val buttons = LinearLayout(ctx).apply {
            gravity = Gravity.END
            setPadding(0, dp(ctx, 8), 0, 0)
        }
        fun textButton(label: String, onClick: () -> Unit) = TextView(ctx).apply {
            text = label; setTextColor(c.accent); textSize = 14f; typeface = medium
            setPadding(dp(ctx, 14), dp(ctx, 8), dp(ctx, 14), dp(ctx, 8))
            background = ripple(c.accent, null, dp(ctx, 18).toFloat())
            isClickable = true; setOnClickListener { onClick() }
        }
        buttons.addView(textButton("Mark read") {
            fireAction(ctx, card.id, Notification.Action.SEMANTIC_ACTION_MARK_AS_READ); remove(card)
        })
        buttons.addView(textButton("Open chat") { open(ctx, card.id); hideAll() })
        box.addView(buttons)

        // Swipe sideways between chats.
        val swipe = GestureDetector(ctx, object : GestureDetector.SimpleOnGestureListener() {
            override fun onDown(e: MotionEvent) = true
            override fun onFling(e1: MotionEvent?, e2: MotionEvent, vx: Float, vy: Float): Boolean {
                if (cards.size < 2 || abs(vx) < abs(vy)) return false
                index = (index + (if (vx < 0) 1 else -1) + cards.size) % cards.size
                render(ctx)
                return true
            }
        })
        box.setOnTouchListener { _, e -> swipe.onTouchEvent(e) }
        return holder
    }

    // ---- notification actions ----

    private fun notification(ctx: Context, id: Int): Notification? =
        (ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
            .activeNotifications.firstOrNull { it.id == id }?.notification

    private fun reply(ctx: Context, id: Int, text: String): Boolean {
        val action = notification(ctx, id)?.actions?.firstOrNull { !it.remoteInputs.isNullOrEmpty() } ?: return false
        val fill = Intent()
        RemoteInput.addResultsToIntent(action.remoteInputs, fill, Bundle().apply {
            action.remoteInputs.forEach { putCharSequence(it.resultKey, text) }
        })
        return try { action.actionIntent.send(ctx, 0, fill); true } catch (_: PendingIntent.CanceledException) { false }
    }

    private fun fireAction(ctx: Context, id: Int, semantic: Int) {
        val action = notification(ctx, id)?.actions?.firstOrNull { it.semanticAction == semantic } ?: return
        try { action.actionIntent.send() } catch (_: PendingIntent.CanceledException) {}
    }

    private fun open(ctx: Context, id: Int) {
        val content = notification(ctx, id)?.contentIntent
        // Our visible overlay is what allows this background activity start; opt in on 14+.
        val opts = if (Build.VERSION.SDK_INT >= 34) ActivityOptions.makeBasic()
            .setPendingIntentBackgroundActivityStartMode(ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED)
            .toBundle() else null
        try {
            if (content != null) { content.send(ctx, 0, null, null, null, null, opts); return }
        } catch (_: PendingIntent.CanceledException) {}
        ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)
            ?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)?.let { ctx.startActivity(it) }
    }
}
