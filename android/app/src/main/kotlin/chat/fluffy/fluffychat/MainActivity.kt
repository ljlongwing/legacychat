package chat.fluffy.fluffychat

import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor.DartEntrypoint

import io.flutter.plugin.common.MethodChannel

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.speech.RecognizerIntent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsAnimationCompat
import androidx.core.view.WindowInsetsCompat

class MainActivity : FlutterFragmentActivity() {

    // LJ fork: tap-mic dictation via the system speech recognizer popup.
    private var dictateResult: MethodChannel.Result? = null
    private val dictateLauncher =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { r ->
            val text = r.data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
            dictateResult?.success(text)
            dictateResult = null
        }

    override fun attachBaseContext(base: Context) {
        super.attachBaseContext(base)
        LocalSms.activity = this
    }

    // LJ fork: if the keyboard closed while we were in the background, Flutter
    // can keep the old keyboard inset and leave a blank half-screen; re-send insets.
    // On resume the keyboard is often still animating closed, so also re-send
    // once that animation ends (seen 2026-12-13: hide(ime()) right after resume).
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Android shows its picture from when you left for up to a second on opening: an old
        // chat list, without the messages that came in since. Also blanks the recent apps card.
        if (Build.VERSION.SDK_INT >= 33) setRecentsScreenshotEnabled(false)
        // Engine is shared across activities; the newest activity owns the handler.
        MethodChannel(provideEngine(applicationContext).dartExecutor.binaryMessenger,
            "io.github.ljlongwing.legacychat/dictate").setMethodCallHandler { call, result ->
            if (call.method != "listen") return@setMethodCallHandler result.notImplemented()
            dictateResult?.success(null) // a previous popup never returned
            dictateResult = result
            try {
                dictateLauncher.launch(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    .putExtra(RecognizerIntent.EXTRA_PROMPT, "Speak your message"))
            } catch (e: ActivityNotFoundException) {
                dictateResult = null
                result.error("no_recognizer", "No speech recognizer on this phone", null)
            }
        }
        HomeWidget.handle(intent)
        // On the decor view, so the FlutterView keeps its own callback.
        ViewCompat.setWindowInsetsAnimationCallback(
            window.decorView,
            object : WindowInsetsAnimationCompat.Callback(DISPATCH_MODE_CONTINUE_ON_SUBTREE) {
                override fun onProgress(
                    insets: WindowInsetsCompat,
                    running: MutableList<WindowInsetsAnimationCompat>,
                ): WindowInsetsCompat = insets

                override fun onEnd(animation: WindowInsetsAnimationCompat) {
                    if (animation.typeMask and WindowInsetsCompat.Type.ime() != 0) refreshInsets()
                }
            },
        )
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        HomeWidget.handle(intent)
    }

    override fun onResume() {
        super.onResume()
        QuickReplyPopup.appVisible = true
        refreshInsets()
    }

    override fun onPause() {
        QuickReplyPopup.appVisible = false
        super.onPause()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) refreshInsets()
    }

    private fun refreshInsets() {
        window.decorView.post { ViewCompat.requestApplyInsets(window.decorView) }
    }

    override fun onDestroy() {
        if (LocalSms.activity === this) LocalSms.activity = null
        super.onDestroy()
    }


    override fun provideFlutterEngine(context: Context): FlutterEngine? {
        return provideEngine(getApplicationContext())
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        // do nothing, because the engine was been configured in provideEngine
    }

    // Prevent Flutter engine gets destroyed on back button close.
    override fun createFlutterFragment(): FlutterFragment =
        super.createFlutterFragment().apply {
            arguments?.putBoolean("destroy_engine_with_fragment", false)
        }

    companion object {
        var engine: FlutterEngine? = null
        fun provideEngine(context: Context): FlutterEngine {
            val eng = engine ?: FlutterEngine(context, emptyArray(), true, false).also {
                LocalSms.register(context, it)
                PhoneSms.register(context, it)
                Speaker.register(context, it)
                Clip.register(context, it)
                HomeWidget.register(context, it)
                NotifSettings.register(context, it)
                AppIcon.register(context, it)
                QuickReplyPopup.register(context, it)
            }
            engine = eng
            return eng
        }

        // Make push services run in the same engine.
        // https://codeberg.org/UnifiedPush/flutter-connector/src/branch/main/unifiedpush_android/android/src/main/kotlin/org/unifiedpush/flutter/connector/UnifiedPushService.kt#L17-L32
        fun provideRunningEngine(context: Context): FlutterEngine {
            var eng = engine
            if (eng == null) {
                eng = provideEngine(context)
                eng.getLocalizationPlugin().sendLocalesToFlutter(
                    context.getResources().getConfiguration())
                eng.getDartExecutor().executeDartEntrypoint(
                    DartEntrypoint.createDefault())
            }
            return eng
        }
    }
}
