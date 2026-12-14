package chat.fluffy.fluffychat

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** LJ fork: open Android's settings for one notification channel (per-network sound). */
object NotifSettings {
    fun register(context: Context, engine: FlutterEngine) {
        val app = context.applicationContext
        MethodChannel(engine.dartExecutor.binaryMessenger, "io.github.ljlongwing.legacychat/notif_settings")
            .setMethodCallHandler { call, result ->
                if (call.method != "openChannel") return@setMethodCallHandler result.notImplemented()
                // Channels exist from Android 8 (API 26); older: the app's settings page.
                val intent = if (Build.VERSION.SDK_INT >= 26) {
                    Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE, app.packageName)
                        .putExtra(Settings.EXTRA_CHANNEL_ID, call.arguments<String>())
                } else {
                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${app.packageName}"))
                }.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                app.startActivity(intent)
                result.success(null)
            }
    }
}
