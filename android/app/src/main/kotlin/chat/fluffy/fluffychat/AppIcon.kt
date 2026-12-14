package chat.fluffy.fluffychat

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** LJ fork: switch the launcher icon by enabling one activity-alias (Icon<Name>). */
object AppIcon {
    private val names = listOf("Classic", "Crimson", "Forest", "Midnight", "Purple")

    fun register(context: Context, engine: FlutterEngine) {
        val app = context.applicationContext
        val pm = app.packageManager
        fun component(name: String) = ComponentName(app.packageName, "chat.fluffy.fluffychat.Icon$name")
        fun enabled(name: String): Boolean = when (pm.getComponentEnabledSetting(component(name))) {
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED -> false
            else -> name == "Classic" // manifest default
        }
        MethodChannel(engine.dartExecutor.binaryMessenger, "io.github.ljlongwing.legacychat/app_icon")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "get" -> result.success(names.firstOrNull { enabled(it) } ?: "Classic")
                    "set" -> {
                        val choice = call.arguments<String>()
                        if (choice !in names) return@setMethodCallHandler result.error("bad", "unknown icon", null)
                        // Enable the new one first so there is never no launcher entry.
                        pm.setComponentEnabledSetting(component(choice!!),
                            PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP)
                        for (n in names) if (n != choice) pm.setComponentEnabledSetting(component(n),
                            PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
