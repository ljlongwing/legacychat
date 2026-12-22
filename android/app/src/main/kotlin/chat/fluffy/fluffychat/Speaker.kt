package chat.fluffy.fluffychat

import android.content.Context
import android.net.Uri
import android.provider.ContactsContract.CommonDataKinds.StructuredName
import android.provider.ContactsContract.Data
import android.provider.ContactsContract.PhoneLookup
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * LJ fork: text-to-speech for "read aloud" (and auto-read while driving).
 * App-context based so it also works from a push with no activity.
 * speak = replace the queue and return when finished/stopped;
 * enqueue = add to the queue, return at once; stop = silence everything.
 * Utterance ids carry a generation so callbacks from a flushed queue are ignored.
 */
object Speaker {
    private const val CHANNEL = "io.github.ljlongwing.legacychat/speak"
    private val main = Handler(Looper.getMainLooper())
    private var tts: TextToSpeech? = null
    private var ready = false
    private val pending = mutableListOf<() -> Unit>()
    private var speakResult: MethodChannel.Result? = null
    private var gen = 0
    private var seq = 0
    private var lastUtterance = ""

    fun register(context: Context, engine: FlutterEngine) {
        val app = context.applicationContext
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> speak(app, call.arguments<List<String>>() ?: emptyList(), result)
                "enqueue" -> {
                    // [who/where, message]: pause between the parts and after the message.
                    val parts = (call.arguments<List<String>>() ?: emptyList()).filter { it.isNotBlank() }
                    if (parts.isNotEmpty()) withTts(app) {
                        parts.forEachIndexed { i, s ->
                            tts?.speak(s, TextToSpeech.QUEUE_ADD, null, "q${seq++}")
                            tts?.playSilentUtterance(if (i == parts.size - 1) 1200 else 500, TextToSpeech.QUEUE_ADD, "q${seq++}")
                        }
                    }
                    result.success(null)
                }
                "dnd" -> {
                    // True = stay quiet. In "priority only" mode a chat marked Priority in
                    // Android (long-press its notification → Priority) still gets through.
                    val nm = app.getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
                    val filter = nm.currentInterruptionFilter
                    val roomId = call.arguments<String>()
                    val priority = filter == android.app.NotificationManager.INTERRUPTION_FILTER_PRIORITY &&
                        roomId != null && android.os.Build.VERSION.SDK_INT >= 30 &&
                        // shortcut: assumes the phone's priority mode lets priority conversations through (Android's default).
                        nm.notificationChannels.any { it.conversationId == roomId && it.isImportantConversation }
                    result.success(filter > android.app.NotificationManager.INTERRUPTION_FILTER_ALL && !priority)
                }
                "phonetic" -> {
                    val number = call.argument<String>("number")
                    val name = call.argument<String>("name")
                    Thread {
                        val r = phoneticName(app, number, name)
                        main.post { result.success(r) }
                    }.start()
                }
                "stop" -> {
                    pending.clear()
                    tts?.stop()
                    finish()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** The phone contact's "Phonetic name", found by number, else by exact name. */
    private fun phoneticName(c: Context, number: String?, name: String?): String? {
        try {
            val cr = c.contentResolver
            var contactId: Long? = null
            if (!number.isNullOrBlank()) {
                cr.query(Uri.withAppendedPath(PhoneLookup.CONTENT_FILTER_URI, Uri.encode(number)),
                    arrayOf(PhoneLookup.CONTACT_ID), null, null, null)?.use {
                    if (it.moveToFirst()) contactId = it.getLong(0)
                }
            }
            // shortcut: name fallback (other networks) needs the exact contact name; fuzzy match if that misses too often.
            val (sel, args) = when {
                contactId != null -> "${Data.CONTACT_ID} = ? AND ${Data.MIMETYPE} = ?" to
                    arrayOf(contactId.toString(), StructuredName.CONTENT_ITEM_TYPE)
                !name.isNullOrBlank() -> "${Data.DISPLAY_NAME} = ? COLLATE NOCASE AND ${Data.MIMETYPE} = ?" to
                    arrayOf(name, StructuredName.CONTENT_ITEM_TYPE)
                else -> return null
            }
            cr.query(Data.CONTENT_URI, arrayOf(StructuredName.PHONETIC_GIVEN_NAME,
                StructuredName.PHONETIC_MIDDLE_NAME, StructuredName.PHONETIC_FAMILY_NAME), sel, args, null)?.use { cur ->
                while (cur.moveToNext()) {
                    val s = (0..2).mapNotNull { cur.getString(it)?.trim()?.ifEmpty { null } }.joinToString(" ")
                    if (s.isNotEmpty()) return s
                }
            }
        } catch (_: Exception) {} // no contacts permission
        return null
    }

    private fun finish() {
        speakResult?.success(null)
        speakResult = null
    }

    private val listener = object : UtteranceProgressListener() {
        override fun onStart(id: String) {}
        override fun onDone(id: String) {
            main.post { if (id == lastUtterance) finish() }
        }
        override fun onStop(id: String, interrupted: Boolean) {
            main.post { if (id.startsWith("g$gen-")) finish() }
        }
        @Deprecated("Deprecated in Java")
        override fun onError(id: String) {
            main.post { if (id.startsWith("g$gen-")) { tts?.stop(); finish() } }
        }
    }

    private fun speak(app: Context, texts: List<String>, result: MethodChannel.Result) {
        finish()
        speakResult = result
        val g = ++gen
        if (texts.isEmpty()) return finish()
        withTts(app) {
            texts.forEachIndexed { i, s ->
                tts?.speak(s, if (i == 0) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD, null, "g$g-$i")
            }
            lastUtterance = "g$g-${texts.size - 1}"
        }
    }

    private fun withTts(app: Context, action: () -> Unit) {
        if (ready) return action()
        pending.add(action)
        if (tts != null) return // still starting up
        tts = TextToSpeech(app) { status ->
            main.post {
                if (status == TextToSpeech.SUCCESS) {
                    ready = true
                    tts?.setOnUtteranceProgressListener(listener)
                    pending.forEach { it() }
                } else {
                    tts = null
                    speakResult?.error("no_tts", "Text-to-speech isn't available", null)
                    speakResult = null
                }
                pending.clear()
            }
        }
    }
}
