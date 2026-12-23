package chat.fluffy.fluffychat

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.net.Uri
import android.provider.ContactsContract.CommonDataKinds.StructuredName
import android.provider.ContactsContract.Data
import android.provider.ContactsContract.PhoneLookup
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * LJ fork: text-to-speech for "read aloud" (and auto-read while driving).
 * App-context based so it also works from a push with no activity.
 * speak = replace the queue and return when finished/stopped;
 * enqueue = read after anything already waiting, return at once;
 * stop = silence everything, or with room ids only those chats' new messages.
 * Music and audiobooks pause while it reads. Pressing play (on headphones too) starts
 * them again, which ends the reading.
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

    /** A new message to read: [who/where, text]. One at a time goes to Android, so one chat's can be dropped. */
    private class Incoming(val room: String?, val parts: List<String>)
    private val waiting = ArrayDeque<Incoming>()
    private var current: Incoming? = null
    private var currentEnd = ""

    fun register(context: Context, engine: FlutterEngine) {
        val app = context.applicationContext
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> speak(app, call.arguments<List<String>>() ?: emptyList(), result)
                "enqueue" -> {
                    val parts = (call.argument<List<String>>("parts") ?: emptyList()).filter { it.isNotBlank() }
                    if (parts.isNotEmpty()) waiting.add(Incoming(call.argument("room"), parts))
                    // The speech app can die mid-message without telling us; don't wait for it forever.
                    if (currentEnd.isNotEmpty() && tts?.isSpeaking == false) current = null
                    readNext(app)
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
                "headphones" -> result.success(headphones(app))
                "phonetic" -> {
                    val number = call.argument<String>("number")
                    val name = call.argument<String>("name")
                    Thread {
                        val r = phoneticName(app, number, name)
                        main.post { result.success(r) }
                    }.start()
                }
                "stop" -> {
                    val rooms = call.arguments<List<String>>()
                    if (rooms == null) {
                        stopAll(app)
                    } else {
                        waiting.removeAll { it.room in rooms }
                        if (current != null && current?.room in rooms) {
                            current = null
                            tts?.stop()
                            readNext(app)
                        }
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /**
     * Anything speech plays through other than the phone's own speaker. A watch only shows up
     * as a call device (BLUETOOTH_SCO), so that type alone doesn't count.
     */
    private fun headphones(app: Context): Boolean {
        val types = setOf(
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, AudioDeviceInfo.TYPE_HEARING_AID, AudioDeviceInfo.TYPE_BLE_HEADSET,
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES, AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_USB_HEADSET)
        return app.getSystemService(AudioManager::class.java)
            .getDevices(AudioManager.GET_DEVICES_OUTPUTS).any { it.type in types }
    }

    /** Headphones came off mid-message: stop, rather than carry on out loud. */
    private val unplugged = object : BroadcastReceiver() {
        override fun onReceive(c: Context, intent: Intent) = stopAll(c.applicationContext)
    }
    private var watching = false

    private fun watchUnplug(app: Context, on: Boolean) {
        if (on == watching) return
        watching = on
        if (on) app.registerReceiver(unplugged, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY))
        else app.unregisterReceiver(unplugged)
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

    private fun readNext(app: Context) {
        if (current != null || speakResult != null) return
        val msg = waiting.removeFirstOrNull() ?: return unhold(app)
        current = msg
        currentEnd = ""
        withTts(app) { hold(app) {
            if (current !== msg) return@hold // stopped while speech was starting up
            // Pause between the parts and after the message.
            msg.parts.forEachIndexed { i, s ->
                tts?.speak(s, TextToSpeech.QUEUE_ADD, null, "q${seq++}")
                currentEnd = "q${seq++}"
                tts?.playSilentUtterance(if (i == msg.parts.size - 1) 1200 else 500, TextToSpeech.QUEUE_ADD, currentEnd)
            }
        } }
    }

    private fun stopAll(app: Context) {
        pending.clear()
        waiting.clear()
        current = null
        tts?.stop()
        finish()
        unhold(app)
    }

    // Pausing other audio: Android 15+ only allows it from a foreground service (or on screen).
    private var focus: AudioFocusRequest? = null
    private var service: Service? = null
    private var starting = false
    private var held: (() -> Unit)? = null

    /** Pauses whatever is playing, then runs [action]. Reads over it if Android says no. */
    private fun hold(app: Context, action: () -> Unit) {
        watchUnplug(app, true)
        // shortcut: Android 7 reads over other audio; needs the old focus API if anyone still uses it.
        if (Build.VERSION.SDK_INT < 26) return action()
        if (service != null) {
            takeFocus(app)
            return action()
        }
        held = action
        if (starting) return
        starting = true
        try {
            app.startForegroundService(Intent(app, SpeakService::class.java))
        } catch (e: Exception) {
            Log.w("Speaker", "Can't pause other audio", e)
            starting = false
            held = null
            takeFocus(app) // still works while the app is on screen
            action()
        }
    }

    fun onServiceStarted(s: Service) {
        starting = false
        service = s
        val action = held
        held = null
        if (current == null && speakResult == null) return unhold(s.applicationContext)
        takeFocus(s.applicationContext)
        action?.invoke()
    }

    fun onServiceGone(s: Service) {
        if (service === s) service = null
    }

    private fun takeFocus(app: Context) {
        if (focus != null || Build.VERSION.SDK_INT < 26) return
        val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
            .setAudioAttributes(AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
            .setOnAudioFocusChangeListener({ change ->
                // Something else started playing for good, e.g. they pressed play.
                if (change == AudioManager.AUDIOFOCUS_LOSS) stopAll(app)
            }, main)
            .build()
        val granted = app.getSystemService(AudioManager::class.java).requestAudioFocus(request)
        if (granted == AudioManager.AUDIOFOCUS_REQUEST_GRANTED) focus = request
        else Log.w("Speaker", "Can't pause other audio: refused")
    }

    /** Nothing left to read: lets the other audio carry on. */
    private fun unhold(app: Context) {
        if (current != null || speakResult != null) return
        watchUnplug(app, false)
        focus?.let { app.getSystemService(AudioManager::class.java).abandonAudioFocusRequest(it) }
        focus = null
        // While it's still starting, stopping it would crash; onServiceStarted comes back here.
        service?.stopSelf()
        service = null
    }

    /** True if [id] ended the new message being read. */
    private fun endedCurrent(id: String): Boolean {
        if (current == null || id != currentEnd) return false
        current = null
        return true
    }

    private fun listener(app: Context) = object : UtteranceProgressListener() {
        override fun onStart(id: String) {}
        override fun onDone(id: String) {
            main.post {
                if (id == lastUtterance) finish()
                if (id == lastUtterance || endedCurrent(id)) readNext(app)
            }
        }
        override fun onStop(id: String, interrupted: Boolean) {
            main.post { if (id.startsWith("g$gen-")) finish() }
        }
        @Deprecated("Deprecated in Java")
        override fun onError(id: String) {
            main.post {
                if (id.startsWith("g$gen-")) { tts?.stop(); finish(); readNext(app) }
                else if (endedCurrent(id)) readNext(app)
            }
        }
    }

    private fun speak(app: Context, texts: List<String>, result: MethodChannel.Result) {
        finish()
        waiting.clear()
        current = null
        speakResult = result
        val g = ++gen
        if (texts.isEmpty()) {
            finish()
            return unhold(app)
        }
        withTts(app) { hold(app) {
            if (speakResult !== result) return@hold // stopped while speech was starting up
            texts.forEachIndexed { i, s ->
                tts?.speak(s, if (i == 0) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD, null, "g$g-$i")
            }
            lastUtterance = "g$g-${texts.size - 1}"
        } }
    }

    private fun withTts(app: Context, action: () -> Unit) {
        if (ready) return action()
        pending.add(action)
        if (tts != null) return // still starting up
        tts = TextToSpeech(app) { status ->
            main.post {
                if (status == TextToSpeech.SUCCESS) {
                    ready = true
                    tts?.setOnUtteranceProgressListener(listener(app))
                    pending.forEach { it() }
                } else {
                    tts = null
                    waiting.clear()
                    current = null
                    speakResult?.error("no_tts", "Text-to-speech isn't available", null)
                    speakResult = null
                    unhold(app)
                }
                pending.clear()
            }
        }
    }
}

/** Runs only while something is read aloud, so Android lets [Speaker] pause other audio. */
class SpeakService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel("reading_aloud", "Reading messages aloud", NotificationManager.IMPORTANCE_MIN))
        val builder = Notification.Builder(this, "reading_aloud")
            .setSmallIcon(R.drawable.notifications_icon).setContentTitle("Reading messages aloud")
        // Only shown if the reading takes longer than 10 seconds.
        if (Build.VERSION.SDK_INT >= 31) builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_DEFERRED)
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIFICATION_ID, builder.build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_REMOTE_MESSAGING)
        } else startForeground(NOTIFICATION_ID, builder.build())
        Speaker.onServiceStarted(this)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        Speaker.onServiceGone(this)
        super.onDestroy()
    }

    private companion object { const val NOTIFICATION_ID = 7341 }
}
