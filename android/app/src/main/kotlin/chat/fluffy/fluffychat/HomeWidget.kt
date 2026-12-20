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
import android.graphics.Typeface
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
    }

    private fun open(c: Context, code: Int, room: String?): PendingIntent {
        val i = Intent(c, MainActivity::class.java)
            .setAction(Intent.ACTION_MAIN)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (room != null) i.putExtra(EXTRA_ROOM, room)
        return PendingIntent.getActivity(c, code, i,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    fun build(c: Context): RemoteViews {
        val views = RemoteViews(c.packageName, R.layout.widget_chats)
        val data = try { JSONObject(prefs(c).getString("data", null) ?: "{}") } catch (_: Exception) { JSONObject() }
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
