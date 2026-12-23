package chat.fluffy.fluffychat

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.annotation.RequiresApi
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * LJ fork: notification channels with their own sound (per network, per chat),
 * and Do Not Disturb access for chats set to "Always notify".
 */
object NotifSettings {
    fun register(context: Context, engine: FlutterEngine) {
        val app = context.applicationContext
        val nm = app.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        MethodChannel(engine.dartExecutor.binaryMessenger, "io.github.ljlongwing.legacychat/notif_settings")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openChannel" -> {
                        openChannel(app, call.arguments<String>())
                        result.success(null)
                    }
                    "chatChannel" ->
                        result.success(if (Build.VERSION.SDK_INT >= 26) chatChannel(nm, call) else null)
                    "dndAccess" -> result.success(nm.isNotificationPolicyAccessGranted)
                    "openDndAccess" -> {
                        openDndAccess(app)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * LegacyChat's own Do Not Disturb access page, or the list of all apps where
     * a phone doesn't let us open that. Neither the page's action nor the extras
     * that scroll to and pulse our row are public API, so both may be ignored.
     */
    private fun openDndAccess(app: Context) {
        val page = Intent(
            "android.settings.NOTIFICATION_POLICY_ACCESS_DETAIL_SETTINGS",
            Uri.parse("package:${app.packageName}"),
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            app.startActivity(page)
        } catch (e: RuntimeException) { // no such page, or not allowed
            val row = Bundle().apply { putString(":settings:fragment_args_key", app.packageName) }
            app.startActivity(
                Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS)
                    .putExtras(row)
                    .putExtra(":settings:show_fragment_args", row)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        }
    }

    private fun openChannel(app: Context, id: String?) {
        // Channels exist from Android 8 (API 26); older: the app's settings page.
        val intent = if (Build.VERSION.SDK_INT >= 26) {
            Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, app.packageName)
                .putExtra(Settings.EXTRA_CHANNEL_ID, id)
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${app.packageName}"))
        }.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        app.startActivity(intent)
    }

    /**
     * The own channel of a contact ([rooms] = the chat and its merged chats), or
     * null to use the network's ([base]).
     *
     * Android won't let an app change a channel's Do Not Disturb setting once the
     * user edited it, so switching makes a new channel and carries the sound over.
     * The id records what we asked for ("d" = through Do Not Disturb, "n" = not),
     * so a choice the user then makes in Android's settings is left alone.
     */
    @RequiresApi(26)
    private fun chatChannel(nm: NotificationManager, call: MethodCall): String? {
        val rooms = call.argument<List<String>>("rooms")!!
        val always = call.argument<Boolean>("always")!!
        val create = call.argument<Boolean>("create")!!
        val bypass = always && nm.isNotificationPolicyAccessGranted
        val mark = if (bypass) "d" else "n"
        val old = nm.notificationChannels.firstOrNull { c ->
            rooms.any { c.id.startsWith("chat_$it#") } &&
                (Build.VERSION.SDK_INT < 30 || c.conversationId == null)
        }
        if (old != null) {
            if (old.id.substringAfterLast('#').startsWith(mark)) return old.id
            val ownSound = Build.VERSION.SDK_INT < 30 || old.hasUserSetSound()
            if (!always && !create && !ownSound) {
                nm.deleteNotificationChannel(old.id)
                return null
            }
        } else if (!bypass && !create) {
            return null
        }
        val from = old ?: nm.getNotificationChannel(call.argument<String>("base")!!)
        val high = NotificationManager.IMPORTANCE_HIGH
        val channel = NotificationChannel(
            "chat_${rooms.first()}#$mark${System.currentTimeMillis()}",
            call.argument<String>("name")!!,
            if (always) high else from?.importance ?: high,
        )
        if (from != null) {
            channel.setSound(from.sound, from.audioAttributes)
            channel.vibrationPattern = from.vibrationPattern
            channel.enableVibration(from.shouldVibrate())
        }
        channel.setBypassDnd(bypass)
        nm.createNotificationChannel(channel)
        old?.let { nm.deleteNotificationChannel(it.id) }
        return channel.id
    }
}
