package chat.fluffy.fluffychat

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.os.Build
import android.widget.Toast
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** LJ fork: clipboard copy that works with no activity (notification "Copy code"). */
object Clip {
    fun register(context: Context, engine: FlutterEngine) {
        val app = context.applicationContext
        MethodChannel(engine.dartExecutor.binaryMessenger, "io.github.ljlongwing.legacychat/clip")
            .setMethodCallHandler { call, result ->
                if (call.method != "copy") return@setMethodCallHandler result.notImplemented()
                val text = call.arguments<String>() ?: ""
                app.getSystemService(ClipboardManager::class.java)
                    .setPrimaryClip(ClipData.newPlainText("Code", text))
                // Android 13+ shows its own "Copied" confirmation.
                if (Build.VERSION.SDK_INT < 33) Toast.makeText(app, "Copied $text", Toast.LENGTH_SHORT).show()
                result.success(null)
            }
    }
}
