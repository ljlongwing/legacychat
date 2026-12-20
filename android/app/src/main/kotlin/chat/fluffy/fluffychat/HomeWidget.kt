package chat.fluffy.fluffychat

// LJ fork: home-screen widget with the pinned chats (unread ones bold with a
// dot) and the number of unread chats. The app pushes the data whenever it
// syncs; tapping a chat opens it.

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Bundle
import android.view.View
import android.os.Handler
import android.os.Looper
import android.text.SpannableString
import android.text.style.StyleSpan
import android.widget.RemoteViews
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

class ChatsWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, mgr: AppWidgetManager, ids: IntArray) {
        for (id in ids) mgr.updateAppWidget(id, HomeWidget.build(context))
    }
}

/** The same chats as a grid of profile pictures, as many as fit its size. */
class PinsWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, mgr: AppWidgetManager, ids: IntArray) {
        for (id in ids) mgr.updateAppWidget(id, HomeWidget.buildPins(context, id))
    }

    override fun onAppWidgetOptionsChanged(context: Context, mgr: AppWidgetManager, id: Int, options: Bundle) {
        mgr.updateAppWidget(id, HomeWidget.buildPins(context, id))
    }
}

object HomeWidget {
    const val EXTRA_ROOM = "io.github.ljlongwing.legacychat.widget_room"
    private var channel: MethodChannel? = null
    @Volatile private var pendingRoom: String? = null

    fun register(context: Context, engine: FlutterEngine) {
        val app = context.applicationContext
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "io.github.ljlongwing.legacychat/widget").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "update" -> {
                        prefs(app).edit().putString("data", call.arguments as String).apply()
                        refresh(app)
                        result.success(null)
                    }
                    "takeRoom" -> result.success(pendingRoom.also { pendingRoom = null })
                    else -> result.notImplemented()
                }
            }
        }
    }

    /** MainActivity got a widget tap: the app opens [intent]'s chat when ready. */
    fun handle(intent: Intent?) {
        val room = intent?.getStringExtra(EXTRA_ROOM) ?: return
        intent.removeExtra(EXTRA_ROOM)
        pendingRoom = room
        Handler(Looper.getMainLooper()).post { channel?.invokeMethod("open", null) }
    }

    private fun prefs(c: Context) = c.getSharedPreferences("legacychat_widget", Context.MODE_PRIVATE)

    private fun refresh(c: Context) {
        val mgr = AppWidgetManager.getInstance(c)
        for (id in mgr.getAppWidgetIds(ComponentName(c, ChatsWidget::class.java))) {
            mgr.updateAppWidget(id, build(c))
        }
        for (id in mgr.getAppWidgetIds(ComponentName(c, PinsWidget::class.java))) {
            mgr.updateAppWidget(id, buildPins(c, id))
        }
    }

    private fun open(c: Context, code: Int, room: String?): PendingIntent {
        val i = Intent(c, MainActivity::class.java)
            .setAction(Intent.ACTION_MAIN)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (room != null) i.putExtra(EXTRA_ROOM, room)
        return PendingIntent.getActivity(c, code, i,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    private fun data(c: Context) =
        try { JSONObject(prefs(c).getString("data", null) ?: "{}") } catch (_: Exception) { JSONObject() }

    /** The picture the app saved, cut to a circle; else the initial on a colored circle. */
    private fun avatar(path: String?, name: String): Bitmap {
        val size = 128
        val out = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        val src = path?.let { BitmapFactory.decodeFile(it) }
        if (src != null) {
            val scaled = Bitmap.createScaledBitmap(src, size, size, true)
            paint.shader = BitmapShader(scaled, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
            canvas.drawCircle(size / 2f, size / 2f, size / 2f, paint)
            return out
        }
        val hues = floatArrayOf((name.hashCode() and 0xffff) % 360f, 0.45f, 0.55f)
        paint.color = Color.HSVToColor(hues)
        canvas.drawCircle(size / 2f, size / 2f, size / 2f, paint)
        paint.color = Color.WHITE
        paint.textSize = size * 0.45f
        paint.textAlign = Paint.Align.CENTER
        paint.typeface = Typeface.DEFAULT_BOLD
        val letter = name.trim().take(1).uppercase().ifEmpty { "?" }
        canvas.drawText(letter, size / 2f, size / 2f - (paint.descent() + paint.ascent()) / 2, paint)
        return out
    }

    fun buildPins(c: Context, widgetId: Int): RemoteViews {
        val views = RemoteViews(c.packageName, R.layout.widget_pins)
        val chats = data(c).optJSONArray("chats")
        views.removeAllViews(R.id.widget_pin_rows)
        views.setOnClickPendingIntent(R.id.widget_pin_rows, open(c, 0, null))
        if (chats == null || chats.length() == 0) {
            val row = RemoteViews(c.packageName, R.layout.widget_row)
            row.setTextViewText(R.id.widget_row_text,
                if (chats == null) "Open LegacyChat once" else "Pin chats to see them here")
            row.setOnClickPendingIntent(R.id.widget_row_text, open(c, 0, null))
            views.addView(R.id.widget_pin_rows, row)
            return views
        }
        // Each picture takes about 64 x 80 dp of the widget's current size.
        val opts = AppWidgetManager.getInstance(c).getAppWidgetOptions(widgetId)
        val perRow = maxOf(1, opts.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 250) / 64)
        val rows = maxOf(1, opts.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 80) / 80)
        val shown = minOf(chats.length(), perRow * rows)
        var row: RemoteViews? = null
        for (i in 0 until shown) {
            if (i % perRow == 0) {
                row?.let { views.addView(R.id.widget_pin_rows, it) }
                row = RemoteViews(c.packageName, R.layout.widget_pin_row)
            }
            val chat = chats.getJSONObject(i)
            val name = chat.optString("name")
            val pin = RemoteViews(c.packageName, R.layout.widget_pin)
            pin.setImageViewBitmap(R.id.widget_pin_image, avatar(chat.optString("avatar", "").ifEmpty { null }, name))
            pin.setTextViewText(R.id.widget_pin_name, name.substringBefore(' '))
            pin.setViewVisibility(R.id.widget_pin_dot, if (chat.optBoolean("unread")) View.VISIBLE else View.GONE)
            pin.setOnClickPendingIntent(R.id.widget_pin, open(c, i + 1, chat.optString("id")))
            row!!.addView(R.id.widget_pin_row, pin)
        }
        row?.let { views.addView(R.id.widget_pin_rows, it) }
        return views
    }

    fun build(c: Context): RemoteViews {
        val views = RemoteViews(c.packageName, R.layout.widget_chats)
        val data = data(c)
        val unread = data.optInt("unread", 0)
        views.setTextViewText(R.id.widget_title,
            if (unread > 0) "LegacyChat · $unread unread" else "LegacyChat")
        views.setOnClickPendingIntent(R.id.widget_title, open(c, 0, null))
        views.removeAllViews(R.id.widget_rows)
        val chats = data.optJSONArray("chats")
        if (chats == null || chats.length() == 0) {
            val row = RemoteViews(c.packageName, R.layout.widget_row)
            row.setTextViewText(R.id.widget_row_text,
                if (chats == null) "Open LegacyChat once to fill this in" else "Pin chats to see them here")
            row.setOnClickPendingIntent(R.id.widget_row_text, open(c, 0, null))
            views.addView(R.id.widget_rows, row)
        }
        for (i in 0 until (chats?.length() ?: 0)) {
            val chat = chats!!.getJSONObject(i)
            val bold = chat.optBoolean("unread")
            val text = SpannableString((if (bold) "● " else "") + chat.optString("name"))
            if (bold) text.setSpan(StyleSpan(Typeface.BOLD), 0, text.length, 0)
            val row = RemoteViews(c.packageName, R.layout.widget_row)
            row.setTextViewText(R.id.widget_row_text, text)
            row.setOnClickPendingIntent(R.id.widget_row_text, open(c, i + 1, chat.optString("id")))
            views.addView(R.id.widget_rows, row)
        }
        return views
    }
}
