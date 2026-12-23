package chat.fluffy.fluffychat

// LJ fork: "Texts (Android phone)". This phone is the SMS/MMS network for the
// mautrix-phonesms bridge: a foreground service pushes the phone's texts to
// the bridge (via the LegacyChat add-on relay, as the signed-in Matrix user)
// and long-polls the bridge's outbox for texts to send. Works with any
// default texting app: it reads Android's shared message store.

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.database.ContentObserver
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.provider.ContactsContract
import android.provider.Telephony
import android.telephony.SmsManager
import android.util.Base64
import androidx.core.app.NotificationCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

object PhoneSms {
    private const val CHANNEL = "io.github.ljlongwing.legacychat/phonesms"
    const val PREFS = "phonesms"

    fun register(context: Context, engine: FlutterEngine) {
        val app = context.applicationContext
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    // Saves the account and (re)starts the service; also called on
                    // every app start while enabled, to refresh the access token.
                    "start" -> {
                        val token = call.argument<String>("token")
                        val old = prefs(app).getString("token", null)
                        // A new sign-in replaces the old one: sign that out.
                        // Only a sign-in the service made itself ("own_token"): the first
                        // version stored the app's, and signing that out signs out the app.
                        if (token != null && old != null && old != token && prefs(app).getBoolean("own_token", false)) signOut(app, old)
                        prefs(app).edit()
                            .putString("homeserver", call.argument<String>("homeserver"))
                            .apply { if (token != null) putString("token", token).putBoolean("own_token", true).remove("last_error") }
                            .putString("device", call.argument<String>("device") ?: Build.MODEL)
                            .putBoolean("enabled", true)
                            .apply()
                        start(app)
                        askBatteryExemption(app)
                        result.success(true)
                    }
                    "stop" -> {
                        if (prefs(app).getBoolean("own_token", false)) prefs(app).getString("token", null)?.let { signOut(app, it) }
                        // Reconnecting re-sends the last 30 days (the bridge skips what it has).
                        prefs(app).edit().putBoolean("enabled", false).remove("token")
                            .remove("sms_max").remove("mms_max").remove("since").apply()
                        app.stopService(Intent(app, PhoneSmsService::class.java))
                        result.success(true)
                    }
                    "hasPermissions" -> result.success(LocalSms.hasPermissions(app))
                    // Texts (required) plus contacts and notifications (optional).
                    "requestPermissions" -> {
                        val perms = mutableListOf(
                            android.Manifest.permission.READ_SMS, android.Manifest.permission.RECEIVE_SMS,
                            android.Manifest.permission.SEND_SMS, android.Manifest.permission.RECEIVE_MMS,
                            android.Manifest.permission.READ_PHONE_STATE, android.Manifest.permission.READ_PHONE_NUMBERS,
                            android.Manifest.permission.READ_CONTACTS,
                        )
                        if (Build.VERSION.SDK_INT >= 33) perms.add(android.Manifest.permission.POST_NOTIFICATIONS)
                        LocalSms.activity?.let { androidx.core.app.ActivityCompat.requestPermissions(it, perms.toTypedArray(), 4713) }
                        result.success(null)
                    }
                    "status" -> result.success(mapOf(
                        "enabled" to prefs(app).getBoolean("enabled", false),
                        "has_token" to (prefs(app).getString("token", null) != null),
                        "model" to Build.MODEL,
                        "permissions" to LocalSms.hasPermissions(app),
                        "last_error" to prefs(app).getString("last_error", null),
                        "last_sync" to prefs(app).getLong("last_sync", 0),
                    ))
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("phonesms", e.message, null)
            }
        }
    }

    /** Ends the service's own sign-in (best effort, off the main thread). */
    private fun signOut(c: Context, token: String) {
        val hs = prefs(c).getString("homeserver", null) ?: return
        Thread {
            try {
                val conn = URL(hs.trimEnd('/') + "/_matrix/client/v3/logout").openConnection() as HttpURLConnection
                conn.requestMethod = "POST"
                conn.setRequestProperty("Authorization", "Bearer $token")
                conn.doOutput = true
                conn.outputStream.use { it.write("{}".toByteArray()) }
                conn.responseCode
                conn.disconnect()
            } catch (_: Exception) {}
        }.start()
    }

    fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun start(c: Context) {
        val i = Intent(c, PhoneSmsService::class.java)
        if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i)
    }
}

/** Restarts the bridge service after a reboot or app update. */
/** Android won't let an app restart its background service after an update
 *  (MY_PACKAGE_REPLACED) unless it's exempt from battery optimization; without
 *  it, texts stop syncing after every LegacyChat update until the app is opened. */
fun askBatteryExemption(context: Context) {
    val pm = context.getSystemService(Context.POWER_SERVICE) as android.os.PowerManager
    if (pm.isIgnoringBatteryOptimizations(context.packageName)) return
    val activity = LocalSms.activity ?: return
    try {
        activity.startActivity(
            Intent(android.provider.Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                .setData(android.net.Uri.parse("package:" + context.packageName))
        )
    } catch (e: Exception) {
        android.util.Log.w("PhoneSms", "battery exemption prompt failed", e)
    }
}

class PhoneSmsBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (!PhoneSms.prefs(context).getBoolean("enabled", false)) return
        try {
            PhoneSms.start(context)
        } catch (e: Exception) {
            // Android may refuse a background start; the app restarts it when opened.
            android.util.Log.w("PhoneSms", "start after boot/update failed", e)
        }
    }
}

class PhoneSmsService : Service() {
    private lateinit var worker: Handler
    private var observer: ContentObserver? = null
    @Volatile private var running = true
    private var poller: Thread? = null
    // Bodies being sent from Matrix right now: their "sent" rows come back
    // through the bridge's own send result, not as new messages.
    private val sending = java.util.Collections.synchronizedSet(mutableSetOf<String>())

    companion object {
        const val DELIVERED = "io.github.ljlongwing.legacychat.SMS_DELIVERED"
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel("phonesms", "Texts sync", NotificationManager.IMPORTANCE_MIN))
        val open = PendingIntent.getActivity(this, 0, packageManager.getLaunchIntentForPackage(packageName), PendingIntent.FLAG_IMMUTABLE)
        val n: Notification = NotificationCompat.Builder(this, "phonesms")
            .setSmallIcon(R.drawable.notifications_icon)
            .setContentTitle("Texts sync to LegacyChat")
            .setContentText("Your texts show up in LegacyChat on all your devices")
            .setOngoing(true)
            .setContentIntent(open)
            .build()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(41, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_REMOTE_MESSAGING)
        } else {
            startForeground(41, n)
        }
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(deliveryReceiver, IntentFilter(DELIVERED), RECEIVER_NOT_EXPORTED)
        else registerReceiver(deliveryReceiver, IntentFilter(DELIVERED))
        val t = HandlerThread("phonesms-upload").apply { start() }
        worker = Handler(t.looper)
        worker.post { setUp() }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int = START_STICKY

    override fun onDestroy() {
        running = false
        try { unregisterReceiver(deliveryReceiver) } catch (_: Exception) {}
        lateReceivers.forEach { stopListening(it) }
        observer?.let { contentResolver.unregisterContentObserver(it) }
        poller?.interrupt()
        worker.looper.quitSafely()
        super.onDestroy()
    }

    private val prefs get() = PhoneSms.prefs(this)

    private fun setUp() {
        try {
            api("POST", "register", JSONObject().put("device", prefs.getString("device", Build.MODEL)))
        } catch (e: Exception) {
            fail("register", e)
            worker.postDelayed({ setUp() }, 60_000)
            return
        }
        // First run: the last 30 days, oldest first, so chats fill in order.
        if (prefs.getLong("sms_max", -1) < 0) {
            prefs.edit().putLong("sms_max", 0).putLong("mms_max", 0)
                .putLong("since", System.currentTimeMillis() - 30L * 86_400_000).apply()
        }
        syncNow()
        observer = object : ContentObserver(worker) {
            override fun onChange(selfChange: Boolean) {
                worker.removeCallbacks(syncRunnable)
                worker.postDelayed(syncRunnable, 1500) // rows arrive in bursts
            }
        }
        contentResolver.registerContentObserver(Uri.parse("content://mms-sms/"), true, observer!!)
        poller = Thread { pollLoop() }.apply { isDaemon = true; start() }
        worker.post { sendContacts() }
    }

    private val syncRunnable = Runnable { syncNow() }

    // --- phone → bridge ------------------------------------------------------

    private val sendLock = Any()

    private fun syncNow() = synchronized(sendLock) { syncLocked() }

    private fun syncLocked() {
        try {
            val since = prefs.getLong("since", 0)
            val own = ownNumbers()
            var smsMax = prefs.getLong("sms_max", 0)
            var mmsMax = prefs.getLong("mms_max", 0)
            val batch = JSONArray()
            fun flush() {
                if (batch.length() == 0) return
                api("POST", "messages", JSONObject().put("messages", batch))
                prefs.edit().putLong("sms_max", smsMax).putLong("mms_max", mmsMax)
                    .putLong("last_sync", System.currentTimeMillis()).remove("last_error").apply()
                while (batch.length() > 0) batch.remove(0)
            }
            // SMS and MMS merged by date, oldest first: the bridge posts in
            // arrival order, so a backlog sent SMS-then-MMS came out jumbled.
            val smsCur = contentResolver.query(
                Telephony.Sms.CONTENT_URI,
                arrayOf(Telephony.Sms._ID, Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE, Telephony.Sms.TYPE),
                "${Telephony.Sms._ID} > ? AND ${Telephony.Sms.DATE} > ?",
                arrayOf(smsMax.toString(), since.toString()), "${Telephony.Sms._ID} ASC",
            )
            val mmsCur = contentResolver.query(
                Telephony.Mms.CONTENT_URI,
                arrayOf(Telephony.Mms._ID, Telephony.Mms.DATE, Telephony.Mms.MESSAGE_BOX),
                "${Telephony.Mms._ID} > ? AND ${Telephony.Mms.DATE} > ?",
                arrayOf(mmsMax.toString(), (since / 1000).toString()), "${Telephony.Mms._ID} ASC",
            )
            smsCur.use { sc -> mmsCur.use { mc ->
                var smsLeft = sc?.moveToNext() == true
                var mmsLeft = mc?.moveToNext() == true
                var mmsInBatch = 0
                while (smsLeft || mmsLeft) {
                    if (smsLeft && (!mmsLeft || sc!!.getLong(3) <= mc!!.getLong(1) * 1000)) {
                        val cur = sc!!
                        val id = cur.getLong(0)
                        val type = cur.getInt(4)
                        val address = cur.getString(1) ?: ""
                        val body = cur.getString(2) ?: ""
                        if (type == Telephony.Sms.MESSAGE_TYPE_OUTBOX || type == Telephony.Sms.MESSAGE_TYPE_QUEUED) {
                            smsLeft = false // not final yet: the rest waits for the next sync
                            continue
                        }
                        smsMax = id
                        if ((type == Telephony.Sms.MESSAGE_TYPE_INBOX || type == Telephony.Sms.MESSAGE_TYPE_SENT) &&
                            !(type == Telephony.Sms.MESSAGE_TYPE_SENT && sending.contains(body))) {
                            batch.put(JSONObject()
                                .put("id", "sms:$id").put("ts", cur.getLong(3))
                                .put("addresses", JSONArray().put(address))
                                .put("from", if (type == Telephony.Sms.MESSAGE_TYPE_INBOX) address else "")
                                .put("body", body))
                        }
                        smsLeft = cur.moveToNext()
                    } else {
                        val cur = mc!!
                        val id = cur.getLong(0)
                        val box = cur.getInt(2)
                        val ts = cur.getLong(1) * 1000
                        if (box == Telephony.Mms.MESSAGE_BOX_OUTBOX) {
                            mmsLeft = false
                            continue
                        }
                        mmsMax = id
                        mmsLeft = cur.moveToNext()
                        if (box != Telephony.Mms.MESSAGE_BOX_INBOX && box != Telephony.Mms.MESSAGE_BOX_SENT) continue
                        val addrs = LocalSms.mmsAddresses(this, id)
                        val from = addrs.firstOrNull { it.second == 137 }?.first ?: ""
                        val notOwn = addrs.map { it.first }.filter { a -> own.none { sameNumber(it, a) } }.distinct()
                        // Email-to-text (e.g. number@tmomail.net) arrives as an MMS from your own
                        // number: keep it, in a chat with that number, like the phone's own app.
                        val selfOnly = notOwn.isEmpty() && box == Telephony.Mms.MESSAGE_BOX_INBOX
                        val others = if (selfOnly) listOf(from.ifEmpty { addrs.firstOrNull()?.first ?: "" }).filter { it.isNotEmpty() } else notOwn
                        if (others.isEmpty()) continue
                        val (body, parts) = mmsContent(id)
                        if (box == Telephony.Mms.MESSAGE_BOX_SENT && parts.length() == 0 && sending.contains(body)) continue
                        batch.put(JSONObject()
                            .put("id", "mms:$id").put("ts", ts)
                            .put("addresses", JSONArray(others))
                            .put("from", if (selfOnly) others[0] else if (box == Telephony.Mms.MESSAGE_BOX_INBOX && own.none { sameNumber(it, from) }) from else "")
                            .put("body", body).put("parts", parts))
                        mmsInBatch++
                    }
                    // MMS carry pictures: smaller batches.
                    if (batch.length() >= 50 || mmsInBatch >= 5) {
                        flush()
                        mmsInBatch = 0
                    }
                }
            } }
            flush()
            syncReads(since, own)
        } catch (e: Exception) {
            fail("sync", e)
            worker.removeCallbacks(syncRunnable)
            worker.postDelayed(syncRunnable, 60_000)
        }
    }

    /**
     * Conversations read on the phone (in its texting app) → read in Matrix.
     * Per thread, the newest read incoming text; sent when it moves.
     */
    private fun syncReads(since: Long, own: List<String>) {
        val marks = JSONObject(prefs.getString("read_marks", null) ?: "{}")
        val receipts = JSONArray()
        val newest = HashMap<String, Triple<Long, Long, List<String>?>>() // key → (row, ts ms, addresses)
        contentResolver.query(
            Telephony.Sms.CONTENT_URI,
            arrayOf(Telephony.Sms._ID, Telephony.Sms.THREAD_ID, Telephony.Sms.ADDRESS, Telephony.Sms.DATE),
            "${Telephony.Sms.TYPE} = ? AND ${Telephony.Sms.READ} = 1 AND ${Telephony.Sms.DATE} > ?",
            arrayOf(Telephony.Sms.MESSAGE_TYPE_INBOX.toString(), since.toString()), "${Telephony.Sms._ID} ASC",
        )?.use { cur ->
            while (cur.moveToNext()) newest["s:${cur.getLong(1)}"] = Triple(cur.getLong(0), cur.getLong(3), listOf(cur.getString(2) ?: ""))
        }
        contentResolver.query(
            Telephony.Mms.CONTENT_URI,
            arrayOf(Telephony.Mms._ID, Telephony.Mms.THREAD_ID, Telephony.Mms.DATE),
            "${Telephony.Mms.MESSAGE_BOX} = ? AND ${Telephony.Mms.READ} = 1 AND ${Telephony.Mms.DATE} > ?",
            arrayOf(Telephony.Mms.MESSAGE_BOX_INBOX.toString(), (since / 1000).toString()), "${Telephony.Mms._ID} ASC",
        )?.use { cur ->
            while (cur.moveToNext()) newest["m:${cur.getLong(1)}"] = Triple(cur.getLong(0), cur.getLong(2) * 1000, null)
        }
        for ((key, v) in newest) {
            if (marks.optLong(key, 0) >= v.first) continue
            val addresses = v.third ?: LocalSms.mmsAddresses(this, v.first).map { it.first }
                .filter { a -> own.none { sameNumber(it, a) } }.distinct()
            if (addresses.isEmpty() || addresses[0].isEmpty()) continue
            receipts.put(JSONObject()
                .put("id", (if (key.startsWith("s:")) "sms:" else "mms:") + v.first)
                .put("addresses", JSONArray(addresses)).put("ts", v.second))
            marks.put(key, v.first)
        }
        if (receipts.length() == 0) return
        api("POST", "receipts", JSONObject().put("receipts", receipts))
        prefs.edit().putString("read_marks", marks.toString()).apply()
    }

    private fun partDurationMs(partId: Long): Long? = try {
        MediaMetadataRetriever().run {
            try {
                setDataSource(this@PhoneSmsService, Uri.parse("content://mms/part/$partId"))
                extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()
            } finally {
                release()
            }
        }
    } catch (e: Exception) {
        null
    }

    private fun mmsContent(id: Long): Pair<String, JSONArray> {
        val text = StringBuilder()
        val parts = JSONArray()
        contentResolver.query(
            Uri.parse("content://mms/part"), arrayOf("_id", "ct", "text", "name", "cl"), "mid = ?", arrayOf(id.toString()), null,
        )?.use { cur ->
            while (cur.moveToNext()) {
                val ct = cur.getString(1) ?: continue
                when {
                    ct == "text/plain" -> text.append(cur.getString(2) ?: "")
                    ct == "application/smil" -> {}
                    ct.startsWith("image/") || ct.startsWith("video/") || ct.startsWith("audio/") || ct == "text/x-vcard" -> {
                        val bytes = readPart(cur.getLong(0)) ?: continue
                        val part = JSONObject()
                            .put("mime", ct)
                            .put("name", cur.getString(3) ?: cur.getString(4) ?: "")
                            .put("data", Base64.encodeToString(bytes, Base64.NO_WRAP))
                        // Length for voice memos and videos, so the player shows it before download.
                        if (ct.startsWith("audio/") || ct.startsWith("video/")) {
                            partDurationMs(cur.getLong(0))?.let { part.put("duration", it) }
                        }
                        parts.put(part)
                    }
                }
            }
        }
        return text.toString() to parts
    }

    private fun readPart(partId: Long): ByteArray? = try {
        contentResolver.openInputStream(Uri.parse("content://mms/part/$partId"))?.use { input ->
            val out = ByteArrayOutputStream()
            input.copyTo(out)
            out.toByteArray().takeIf { it.size <= 8 * 1024 * 1024 }
        }
    } catch (_: Exception) { null }

    /** Names for the numbers in recent texts, from the phone's contacts. */
    private fun sendContacts() {
        try {
            val names = JSONObject()
            contentResolver.query(
                ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                arrayOf(ContactsContract.CommonDataKinds.Phone.NUMBER, ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME),
                null, null, null,
            )?.use { cur ->
                while (cur.moveToNext()) {
                    val n = cur.getString(0) ?: continue
                    val name = cur.getString(1) ?: continue
                    names.put(n, name)
                }
            }
            if (names.length() > 0) api("POST", "contacts", JSONObject().put("names", names))
        } catch (_: SecurityException) {
            // No contacts permission: numbers only.
        } catch (e: Exception) {
            fail("contacts", e)
        }
        worker.postDelayed({ sendContacts() }, 12 * 3_600_000L)
    }

    // --- bridge → phone ------------------------------------------------------

    private fun pollLoop() {
        while (running) {
            try {
                // reads=1: this app understands read_up_to items (older ones would send them as blank texts).
                val items = api("GET", "outbox?wait=40&reads=1", null, readTimeoutMs = 55_000).optJSONArray("items") ?: JSONArray()
                serverReached()
                for (i in 0 until items.length()) {
                    val item = items.getJSONObject(i)
                    val readUpTo = item.optLong("read_up_to", 0)
                    if (readUpTo > 0) {
                        markRead(item.getJSONArray("addresses").let { a -> (0 until a.length()).map { a.getString(it) } }, readUpTo)
                        continue
                    }
                    // Held until the bridge knows the sent row's ID, so a sync can't
                    // report our own send back as a new message.
                    synchronized(sendLock) {
                        val result = try {
                            send(item)
                        } catch (e: Exception) {
                            JSONObject().put("ok", false).put("error", e.message ?: e.toString())
                        }
                        result.put("txn_id", item.getString("txn_id"))
                        if (!result.optBoolean("ok")) result.put("phone_state", phoneState())
                        api("POST", "result", result)
                    }
                }
            } catch (e: InterruptedException) {
                return
            } catch (e: Exception) {
                fail("outbox", e)
                serverUnreachable()
                try { Thread.sleep(15_000) } catch (_: InterruptedException) { return }
            }
        }
    }

    /**
     * Read in Matrix → read in the phone's texting app. Only the default
     * texting app may change the read flag; otherwise Android ignores it.
     */
    private fun markRead(addresses: List<String>, upToMs: Long) {
        try {
            val thread = Telephony.Threads.getOrCreateThreadId(this, addresses.toSet())
            val read = ContentValues().apply {
                put(Telephony.Sms.READ, 1)
                put(Telephony.Sms.SEEN, 1)
            }
            // +1 s: the bridged message's time and the phone's row can differ slightly.
            val n = contentResolver.update(
                Telephony.Sms.CONTENT_URI, read,
                "${Telephony.Sms.THREAD_ID} = ? AND ${Telephony.Sms.READ} = 0 AND ${Telephony.Sms.DATE} <= ?",
                arrayOf(thread.toString(), (upToMs + 1_000).toString()),
            ) + contentResolver.update(
                Telephony.Mms.CONTENT_URI, read,
                "${Telephony.Mms.THREAD_ID} = ? AND ${Telephony.Mms.READ} = 0 AND ${Telephony.Mms.DATE} <= ?",
                arrayOf(thread.toString(), (upToMs / 1000 + 1).toString()),
            )
            android.util.Log.i("PhoneSmsBridge", "marked $n read (texting app: ${DefaultSms.isDefault(this)})")
        } catch (e: Exception) {
            fail("read", e)
        }
    }

    private fun send(item: JSONObject): JSONObject {
        val addresses = item.getJSONArray("addresses").let { a -> (0 until a.length()).map { a.getString(it) } }
        val body = item.optString("body", "")
        val parts = item.optJSONArray("parts") ?: JSONArray()
        if (addresses.size != 1 || parts.length() > 0) return sendMms(item, addresses, body, parts)
        val sms = if (Build.VERSION.SDK_INT >= 31) getSystemService(SmsManager::class.java)
        else @Suppress("DEPRECATION") SmsManager.getDefault()
        val pieces = sms.divideMessage(body)
        val action = "io.github.ljlongwing.legacychat.SMS_SENT." + item.getString("txn_id")
        val latch = CountDownLatch(pieces.size)
        val started = System.currentTimeMillis()
        var error: String? = null
        var timedOut = false
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(c: Context, i: Intent) {
                val late = synchronized(latch) {
                    if (resultCode != Activity.RESULT_OK) error = "the phone couldn't send it (error $resultCode)"
                    latch.countDown()
                    timedOut && latch.count == 0L
                }
                if (late) {
                    stopListening(this)
                    worker.post { lateAnswer(item.getString("txn_id"), addresses[0], body, started, error) }
                }
            }
        }
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(receiver, IntentFilter(action), RECEIVER_NOT_EXPORTED)
        else registerReceiver(receiver, IntentFilter(action))
        sending.add(body)
        try {
            val intents = ArrayList((pieces.indices).map {
                PendingIntent.getBroadcast(this, it, Intent(action).setPackage(packageName), PendingIntent.FLAG_IMMUTABLE)
            })
            // Delivery report for the last part: the carrier adds the status PDU, so mutable.
            val txn = item.getString("txn_id")
            val delivered = ArrayList((pieces.indices).map {
                if (it != pieces.size - 1) null
                else PendingIntent.getBroadcast(
                    this, (txn.hashCode() and 0x7FFFFFFF),
                    Intent(DELIVERED).setPackage(packageName).putExtra("txn", txn).putExtra("address", addresses[0]),
                    PendingIntent.FLAG_MUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                )
            })
            sms.sendMultipartTextMessage(addresses[0], null, pieces, intents, delivered)
            if (!latch.await(90, TimeUnit.SECONDS)) synchronized(latch) { timedOut = latch.count > 0 }
        } finally {
            if (!timedOut) unregisterReceiver(receiver)
        }
        if (timedOut) {
            // A stuck phone can still send it once it recovers: keep listening,
            // so it doesn't stay "Not sent" (and get sent twice).
            // shortcut: forgotten if this service restarts, save the pending sends if that matters.
            lateReceivers.add(receiver)
            worker.postDelayed({ if (lateReceivers.contains(receiver)) { stopListening(receiver); sending.remove(body) } }, 24 * 3_600_000L)
            // The bridge looks for "no answer from".
            return JSONObject().put("ok", false).put("error", "no answer from the phone's radio in 90 seconds")
        }
        if (error != null) {
            sending.remove(body)
            return JSONObject().put("ok", false).put("error", error)
        }
        return JSONObject().put("ok", true).put("message_id", saveSent(item.getString("txn_id"), addresses[0], body, started))
    }

    private val lateReceivers = java.util.concurrent.CopyOnWriteArraySet<BroadcastReceiver>()

    private fun stopListening(r: BroadcastReceiver) {
        lateReceivers.remove(r)
        try { unregisterReceiver(r) } catch (_: IllegalArgumentException) {}
    }

    /** The radio's answer to a text already reported as "no answer". */
    private fun lateAnswer(txn: String, address: String, body: String, started: Long, error: String?) {
        val result = JSONObject().put("txn_id", txn).put("ok", error == null)
        if (error == null) {
            result.put("message_id", synchronized(sendLock) { saveSent(txn, address, body, started) })
        } else {
            sending.remove(body)
            result.put("error", "$error, ${(System.currentTimeMillis() - started) / 1000} seconds later").put("phone_state", phoneState())
        }
        postLate(result, 40)
    }

    /** Retried for 20 minutes: a phone that just recovered may not have data yet. */
    private fun postLate(result: JSONObject, tries: Int) {
        try {
            api("POST", "result", result)
        } catch (e: Exception) {
            fail("late result", e)
            if (tries > 1) worker.postDelayed({ postLate(result, tries - 1) }, 30_000)
        }
    }

    /** What the phone was doing when a text failed, for the bridge's log. */
    private fun phoneState(): String {
        fun read(f: () -> Any?): Any? = try { f() } catch (_: Exception) { null }
        val tm = getSystemService(android.telephony.TelephonyManager::class.java)
        val cm = getSystemService(android.net.ConnectivityManager::class.java)
        @Suppress("MissingPermission")
        return listOf(
            "airplane" to read { android.provider.Settings.Global.getInt(contentResolver, android.provider.Settings.Global.AIRPLANE_MODE_ON) == 1 },
            "service" to read { tm.serviceState?.state }, // 0 = in service
            "voice_net" to read { tm.voiceNetworkType }, // 18 = Wi-Fi calling
            "signal" to read { if (Build.VERSION.SDK_INT >= 28) tm.signalStrength?.level else null }, // 0-4
            "wifi" to read { cm.getNetworkCapabilities(cm.activeNetwork)?.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI) },
            "texting_app" to read { DefaultSms.isDefault(this) },
        ).joinToString(" ") { "${it.first}=${it.second}" }
    }

    /** Files a sent text the way the phone would and returns its message id ("" if unknown). */
    private fun saveSent(txn: String, address: String, body: String, started: Long): String {
        // Android saves sent texts for other apps; the default texting app saves its own.
        android.util.Log.i("DefaultSms", "sent SMS; texting app: ${DefaultSms.isDefault(this)}")
        if (DefaultSms.isDefault(this)) {
            DefaultSms.saveSms(this, Telephony.Sms.MESSAGE_TYPE_SENT, address, body, started, started, -1)
        }
        // The row Android wrote for it, so the bridge recognizes it later.
        Thread.sleep(500)
        val rowId = contentResolver.query(
            Telephony.Sms.CONTENT_URI, arrayOf(Telephony.Sms._ID),
            "${Telephony.Sms.TYPE} = ? AND ${Telephony.Sms.BODY} = ? AND ${Telephony.Sms.DATE} >= ?",
            arrayOf(Telephony.Sms.MESSAGE_TYPE_SENT.toString(), body, (started - 5_000).toString()),
            "${Telephony.Sms._ID} DESC",
        )?.use { cur ->
            // Not a row that belongs to another send of the same words (a retry).
            generateSequence { if (cur.moveToNext()) cur.getLong(0) else null }.firstOrNull { !sentIds.containsValue("sms:$it") }
        }
        worker.postDelayed({ sending.remove(body) }, 30_000)
        val id = rowId?.let { "sms:$it" } ?: ""
        if (id.isNotEmpty()) noteSent(txn, id)
        return id
    }

    // --- delivery reports (1:1 SMS) -------------------------------------------

    private val sentIds = java.util.concurrent.ConcurrentHashMap<String, String>()     // txn → message id
    private val earlyDelivered = java.util.concurrent.ConcurrentHashMap<String, String>() // txn → address

    private val deliveryReceiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            val txn = i.getStringExtra("txn") ?: return
            val address = i.getStringExtra("address") ?: return
            val pdu = i.getByteArrayExtra("pdu") ?: return
            val status = android.telephony.SmsMessage.createFromPdu(pdu, i.getStringExtra("format"))?.status ?: return
            if (status != 0) return // 0x20+ = still trying, 0x40+ = failed: no checkmark
            val id = sentIds[txn]
            if (id == null) earlyDelivered[txn] = address else postDelivered(id, address)
        }
    }

    private fun noteSent(txn: String, id: String) {
        sentIds[txn] = id
        earlyDelivered.remove(txn)?.let { postDelivered(id, it) }
    }

    private fun postDelivered(id: String, address: String) = worker.post {
        try {
            api("POST", "receipts", JSONObject().put("receipts", JSONArray().put(
                JSONObject().put("id", id).put("addresses", JSONArray().put(address)).put("delivered", true))))
        } catch (e: Exception) {
            fail("delivery report", e)
        }
    }

    // --- MMS: pictures, and anything to more than one person -----------------------

    private fun sendMms(item: JSONObject, addresses: List<String>, body: String, parts: JSONArray): JSONObject {
        val txn = item.getString("txn_id")
        val sms = if (Build.VERSION.SDK_INT >= 31) getSystemService(SmsManager::class.java)
        else @Suppress("DEPRECATION") SmsManager.getDefault()
        @Suppress("DEPRECATION")
        val maxSize = sms.carrierConfigValues?.getInt(SmsManager.MMS_CONFIG_MAX_MESSAGE_SIZE)?.takeIf { it > 0 } ?: 1_000_000
        val textBytes = body.toByteArray()
        val media = (0 until parts.length()).map { parts.getJSONObject(it) }
        val budget = ((maxSize * 0.85).toInt() - textBytes.size - 2_000) / media.size.coerceAtLeast(1)
        val pduParts = mutableListOf<MmsPdu.Part>()
        if (body.isNotEmpty()) pduParts.add(MmsPdu.Part("text/plain", "text_0.txt", textBytes))
        for ((i, p) in media.withIndex()) {
            var mime = p.optString("mime", "application/octet-stream")
            var name = p.optString("name", "").ifEmpty { "file_$i" }
            var data = Base64.decode(p.getString("data"), Base64.DEFAULT)
            if (data.size > budget && mime.startsWith("image/") && mime != "image/gif") {
                data = shrinkImage(data, budget) ?: data
                mime = "image/jpeg"
                name = name.substringBeforeLast('.') + ".jpg"
            }
            if (data.size > budget) {
                return JSONObject().put("ok", false).put("error",
                    "$name is too big to text (${data.size / 1024} KB; your carrier allows about ${maxSize / 1024} KB)")
            }
            pduParts.add(MmsPdu.Part(mime, name.replace(Regex("[^A-Za-z0-9._-]"), "_"), data))
        }
        val dir = java.io.File(cacheDir, "mms").apply { mkdirs() }
        val file = java.io.File(dir, "$txn.pdu")
        file.writeBytes(MmsPdu.sendReq(addresses, pduParts, "T$txn"))
        val uri = androidx.core.content.FileProvider.getUriForFile(this, "$packageName.mmsfiles", file)
        for (pkg in listOf("com.android.phone", "com.android.mms.service")) {
            grantUriPermission(pkg, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val action = "io.github.ljlongwing.legacychat.MMS_SENT.$txn"
        val latch = CountDownLatch(1)
        var error: String? = null
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(c: Context, i: Intent) {
                if (resultCode != Activity.RESULT_OK) {
                    val http = i.getIntExtra(SmsManager.EXTRA_MMS_HTTP_STATUS, 0)
                    error = "the phone couldn't send the picture message (error $resultCode${if (http > 0) ", carrier HTTP $http" else ""})"
                }
                latch.countDown()
            }
        }
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(receiver, IntentFilter(action), RECEIVER_NOT_EXPORTED)
        else registerReceiver(receiver, IntentFilter(action))
        val started = System.currentTimeMillis()
        try {
            val pi = PendingIntent.getBroadcast(this, 0, Intent(action).setPackage(packageName), PendingIntent.FLAG_IMMUTABLE)
            sms.sendMultimediaMessage(this, uri, null, null, pi)
            if (!latch.await(3, TimeUnit.MINUTES)) error = "no answer from the carrier in 3 minutes"
        } finally {
            unregisterReceiver(receiver)
            file.delete()
        }
        if (error != null) return JSONObject().put("ok", false).put("error", error)
        // Android saves the sent MMS for apps that aren't the default texting app.
        android.util.Log.i("DefaultSms", "sent MMS; texting app: ${DefaultSms.isDefault(this)}")
        if (DefaultSms.isDefault(this)) {
            DefaultSms.saveMms(this, Telephony.Mms.MESSAGE_BOX_SENT, null, addresses, emptyList(), pduParts,
                started / 1000, null, null, -1)
        }
        Thread.sleep(1_000)
        val rowId = contentResolver.query(
            Telephony.Mms.CONTENT_URI, arrayOf(Telephony.Mms._ID),
            "${Telephony.Mms.MESSAGE_BOX} = ? AND ${Telephony.Mms.DATE} >= ?",
            arrayOf(Telephony.Mms.MESSAGE_BOX_SENT.toString(), (started / 1000 - 5).toString()),
            "${Telephony.Mms._ID} DESC",
        )?.use { if (it.moveToFirst()) it.getLong(0) else null }
        return JSONObject().put("ok", true).put("message_id", rowId?.let { "mms:$it" } ?: "")
    }

    /** JPEG at most 1600 px on the long side, quality lowered until it fits [budget] bytes. */
    private fun shrinkImage(data: ByteArray, budget: Int): ByteArray? {
        val src = android.graphics.BitmapFactory.decodeByteArray(data, 0, data.size) ?: return null
        var side = 1600
        while (side >= 320) {
            val scale = minOf(1f, side.toFloat() / maxOf(src.width, src.height))
            val bmp = if (scale < 1f) android.graphics.Bitmap.createScaledBitmap(src, (src.width * scale).toInt(), (src.height * scale).toInt(), true) else src
            for (q in intArrayOf(85, 70, 55)) {
                val out = ByteArrayOutputStream()
                bmp.compress(android.graphics.Bitmap.CompressFormat.JPEG, q, out)
                if (out.size() <= budget) return out.toByteArray()
            }
            side = side * 3 / 4
        }
        return null
    }

    // --- helpers -------------------------------------------------------------

    private fun ownNumbers(): List<String> = try {
        @Suppress("MissingPermission")
        val sm = getSystemService(android.telephony.SubscriptionManager::class.java)
        (sm?.activeSubscriptionInfoList ?: emptyList()).mapNotNull { info ->
            if (Build.VERSION.SDK_INT >= 33) sm.getPhoneNumber(info.subscriptionId).ifEmpty { null }
            else @Suppress("DEPRECATION") info.number?.ifEmpty { null }
        }
    } catch (_: Exception) { emptyList() }

    private fun sameNumber(a: String, b: String): Boolean {
        val da = a.filter { it.isDigit() }.takeLast(10)
        val db = b.filter { it.isDigit() }.takeLast(10)
        return da.length >= 7 && da == db
    }

    // --- "texts aren't syncing" warning ---------------------------------------
    // Only when the phone has internet: without it the phone's own icon says so.

    private var lastReached = System.currentTimeMillis()
    private var warned = false

    private fun serverReached() {
        lastReached = System.currentTimeMillis()
        if (warned) {
            warned = false
            getSystemService(NotificationManager::class.java).cancel(42)
        }
    }

    private fun serverUnreachable() {
        if (warned || System.currentTimeMillis() - lastReached < 5 * 60_000 || !LocalSms.isOnline(this)) return
        warned = true
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel("phonesms_alert", "Texts not syncing", NotificationManager.IMPORTANCE_DEFAULT))
        val open = PendingIntent.getActivity(this, 0, packageManager.getLaunchIntentForPackage(packageName), PendingIntent.FLAG_IMMUTABLE)
        nm.notify(42, NotificationCompat.Builder(this, "phonesms_alert")
            .setSmallIcon(R.drawable.notifications_icon)
            .setContentTitle("Texts aren't syncing to LegacyChat")
            .setContentText("This phone has internet but can't reach your LegacyChat server. Texts still arrive here.")
            .setContentIntent(open)
            .setAutoCancel(true)
            .build())
    }

    private fun fail(where: String, e: Exception) {
        android.util.Log.w("PhoneSms", "$where failed", e)
        prefs.edit().putString("last_error", "$where: ${e.message ?: e}").apply()
    }

    private fun api(method: String, path: String, body: JSONObject?, readTimeoutMs: Int = 60_000): JSONObject {
        val hs = prefs.getString("homeserver", null) ?: error("not set up")
        val token = prefs.getString("token", null) ?: error("not set up")
        val conn = URL(hs.trimEnd('/') + "/_lj/bridge/phonesms/v3/phone/" + path).openConnection() as HttpURLConnection
        try {
            conn.requestMethod = method
            conn.connectTimeout = 20_000
            conn.readTimeout = readTimeoutMs
            conn.setRequestProperty("Authorization", "Bearer $token")
            if (body != null) {
                conn.doOutput = true
                conn.setRequestProperty("Content-Type", "application/json")
                conn.outputStream.use { it.write(body.toString().toByteArray()) }
            }
            val code = conn.responseCode
            val text = (if (code in 200..299) conn.inputStream else conn.errorStream)?.bufferedReader()?.readText() ?: ""
            if (code !in 200..299) error("HTTP $code ${text.take(200)}")
            return if (text.isBlank()) JSONObject() else JSONObject(text)
        } finally {
            conn.disconnect()
        }
    }
}
