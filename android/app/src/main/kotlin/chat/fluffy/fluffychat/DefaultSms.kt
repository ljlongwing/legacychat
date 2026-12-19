package chat.fluffy.fluffychat

// LJ fork: LegacyChat as the phone's default texting app (optional, per
// phone). Android then stops saving texts itself and hands them only to us:
// incoming SMS (SMS_DELIVER) and MMS download notices (WAP_PUSH_DELIVER) must
// be saved to the phone's message store here, and so must what we send. The
// texts service (PhoneSmsBridge) then syncs the store to Matrix as before.
// No RCS: only Google's own app gets that.

import android.app.Activity
import android.app.PendingIntent
import android.app.Service
import android.app.role.RoleManager
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.provider.Telephony
import android.telephony.SmsManager
import android.telephony.SubscriptionManager
import android.util.Log
import java.io.File

object DefaultSms {
    private const val TAG = "DefaultSms"

    fun isDefault(c: Context): Boolean =
        if (Build.VERSION.SDK_INT >= 29) c.getSystemService(RoleManager::class.java)?.isRoleHeld(RoleManager.ROLE_SMS) == true
        else Telephony.Sms.getDefaultSmsPackage(c) == c.packageName

    /** The system prompt to become the texting app, or null if not offered. */
    fun requestIntent(c: Context): Intent? =
        if (Build.VERSION.SDK_INT >= 29) {
            val rm = c.getSystemService(RoleManager::class.java)
            if (rm != null && rm.isRoleAvailable(RoleManager.ROLE_SMS) && !rm.isRoleHeld(RoleManager.ROLE_SMS))
                rm.createRequestRoleIntent(RoleManager.ROLE_SMS) else null
        } else Intent(Telephony.Sms.Intents.ACTION_CHANGE_DEFAULT)
            .putExtra(Telephony.Sms.Intents.EXTRA_PACKAGE_NAME, c.packageName)

    fun smsManager(c: Context, subId: Int): SmsManager {
        val base = if (Build.VERSION.SDK_INT >= 31) c.getSystemService(SmsManager::class.java)
        else @Suppress("DEPRECATION") SmsManager.getDefault()
        return if (subId >= 0 && Build.VERSION.SDK_INT >= 31) base.createForSubscriptionId(subId) else base
    }

    fun subId(i: Intent) = i.getIntExtra(SubscriptionManager.EXTRA_SUBSCRIPTION_INDEX, i.getIntExtra("subscription", -1))

    // --- saving to the phone's message store -------------------------------------

    fun saveSms(c: Context, type: Int, address: String, body: String, date: Long, dateSent: Long, subId: Int): Uri? {
        val v = ContentValues().apply {
            put(Telephony.Sms.ADDRESS, address)
            put(Telephony.Sms.BODY, body)
            put(Telephony.Sms.DATE, date)
            put(Telephony.Sms.DATE_SENT, dateSent)
            put(Telephony.Sms.TYPE, type)
            val mine = type != Telephony.Sms.MESSAGE_TYPE_INBOX
            put(Telephony.Sms.READ, if (mine) 1 else 0)
            put(Telephony.Sms.SEEN, if (mine) 1 else 0)
            if (subId >= 0) put(Telephony.Sms.SUBSCRIPTION_ID, subId)
        }
        return c.contentResolver.insert(Telephony.Sms.CONTENT_URI, v)
    }

    /**
     * Saves an MMS: [box] inbox or sent, [from] the sender (inbox), [to] the
     * other people; parts as (mime, name, bytes). Returns the row id.
     */
    fun saveMms(
        c: Context, box: Int, from: String?, to: List<String>, cc: List<String>,
        parts: List<MmsPdu.Part>, dateSec: Long, subject: String?, messageId: String?, subId: Int,
    ): Long? {
        val others = (listOfNotNull(from) + to + cc).filter { it.isNotBlank() }.toSet()
        val thread = Telephony.Threads.getOrCreateThreadId(c, others.ifEmpty { setOf("unknown") })
        val v = ContentValues().apply {
            put(Telephony.Mms.THREAD_ID, thread)
            put(Telephony.Mms.MESSAGE_BOX, box)
            put(Telephony.Mms.MESSAGE_TYPE, if (box == Telephony.Mms.MESSAGE_BOX_INBOX) 132 else 128)
            put(Telephony.Mms.DATE, dateSec)
            put(Telephony.Mms.DATE_SENT, dateSec)
            put(Telephony.Mms.READ, if (box == Telephony.Mms.MESSAGE_BOX_INBOX) 0 else 1)
            put(Telephony.Mms.SEEN, if (box == Telephony.Mms.MESSAGE_BOX_INBOX) 0 else 1)
            put(Telephony.Mms.CONTENT_TYPE, "application/vnd.wap.multipart.related")
            put(Telephony.Mms.MMS_VERSION, 0x12)
            if (!subject.isNullOrEmpty()) { put(Telephony.Mms.SUBJECT, subject); put(Telephony.Mms.SUBJECT_CHARSET, 106) }
            if (messageId != null) put(Telephony.Mms.MESSAGE_ID, messageId)
            if (subId >= 0) put(Telephony.Mms.SUBSCRIPTION_ID, subId)
        }
        val uri = c.contentResolver.insert(Telephony.Mms.CONTENT_URI, v) ?: return null
        val id = uri.lastPathSegment?.toLongOrNull() ?: return null
        fun addr(a: String, type: Int) = c.contentResolver.insert(Uri.parse("content://mms/$id/addr"), ContentValues().apply {
            put(Telephony.Mms.Addr.ADDRESS, a); put(Telephony.Mms.Addr.TYPE, type); put(Telephony.Mms.Addr.CHARSET, 106)
        })
        addr(from ?: "insert-address-token", 137)
        to.forEach { addr(it, 151) }
        cc.forEach { addr(it, 130) }
        for ((i, p) in parts.withIndex()) {
            // The store keeps text and the SMIL layout in its text column; media in a file.
            val asText = p.mime.startsWith("text/") || p.mime == "application/smil"
            val pv = ContentValues().apply {
                put(Telephony.Mms.Part.MSG_ID, id)
                put(Telephony.Mms.Part.SEQ, i)
                put(Telephony.Mms.Part.CONTENT_TYPE, p.mime)
                put(Telephony.Mms.Part.NAME, p.name)
                put(Telephony.Mms.Part.CONTENT_LOCATION, p.name)
                put(Telephony.Mms.Part.CONTENT_ID, "<${p.name}>")
                if (asText) {
                    put(Telephony.Mms.Part.CHARSET, 106)
                    put(Telephony.Mms.Part.TEXT, String(p.data, Charsets.UTF_8))
                }
            }
            val partUri = c.contentResolver.insert(Uri.parse("content://mms/$id/part"), pv) ?: continue
            if (!asText) try {
                c.contentResolver.openOutputStream(partUri)?.use { it.write(p.data) }
            } catch (e: Exception) {
                Log.e(TAG, "MMS part ${p.mime}", e)
            }
        }
        return id
    }

    // --- incoming MMS: download, save, acknowledge --------------------------------

    const val DOWNLOADED = "io.github.ljlongwing.legacychat.MMS_DOWNLOADED"

    fun download(c: Context, notice: ByteArray, subId: Int) {
        val n = MmsPdu.parse(notice)
        if (n.messageType != 0x82) return // not a download notice
        val location = n.contentLocation ?: return
        val dir = File(c.cacheDir, "mms").apply { mkdirs() }
        val file = File(dir, "in_${System.nanoTime()}.pdu")
        val uri = androidx.core.content.FileProvider.getUriForFile(c, "${c.packageName}.mmsfiles", file)
        for (pkg in listOf("com.android.phone", "com.android.mms.service")) {
            c.grantUriPermission(pkg, uri, Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        }
        val done = Intent(DOWNLOADED).setClass(c, MmsDownloadedReceiver::class.java)
            .putExtra("file", file.path).putExtra("location", location)
            .putExtra("txn", n.transactionId).putExtra("sub", subId)
        val pi = PendingIntent.getBroadcast(c, file.path.hashCode(), done, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        smsManager(c, subId).downloadMultimediaMessage(c, location, uri, null, pi)
    }

    /** Saves a downloaded M-Retrieve.conf; true if it was saved. */
    fun saveRetrieved(c: Context, pdu: ByteArray, subId: Int): Boolean {
        val m = MmsPdu.parse(pdu)
        if (m.messageType != 0x84) return false
        val own = ownNumbers(c)
        fun mine(a: String) = own.any { o -> o.filter { it.isDigit() }.takeLast(10) == a.filter { it.isDigit() }.takeLast(10) }
        val to = m.to.filterNot(::mine)
        val cc = m.cc.filterNot(::mine)
        val date = m.date ?: (System.currentTimeMillis() / 1000)
        return saveMms(c, Telephony.Mms.MESSAGE_BOX_INBOX, m.from, to, cc, m.parts, date, m.subject, m.messageId, subId) != null
    }

    /** Tells the carrier the message was fetched (else it may resend the notice). */
    fun notifyResp(c: Context, txn: String, subId: Int) {
        val dir = File(c.cacheDir, "mms").apply { mkdirs() }
        val file = File(dir, "resp_${System.nanoTime()}.pdu").apply { writeBytes(MmsPdu.notifyRespInd(txn)) }
        val uri = androidx.core.content.FileProvider.getUriForFile(c, "${c.packageName}.mmsfiles", file)
        for (pkg in listOf("com.android.phone", "com.android.mms.service")) {
            c.grantUriPermission(pkg, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        try {
            smsManager(c, subId).sendMultimediaMessage(c, uri, null, null, null)
        } catch (e: Exception) {
            Log.w(TAG, "notify-resp", e)
        }
    }

    @android.annotation.SuppressLint("MissingPermission")
    fun ownNumbers(c: Context): List<String> = try {
        val sm = c.getSystemService(SubscriptionManager::class.java)
        (sm?.activeSubscriptionInfoList ?: emptyList()).mapNotNull {
            (if (Build.VERSION.SDK_INT >= 33) sm.getPhoneNumber(it.subscriptionId) else @Suppress("DEPRECATION") it.number)
                ?.ifEmpty { null }
        }
    } catch (_: Exception) { emptyList() }
}

/** Incoming SMS, delivered only to the default texting app: save it. */
class SmsDeliverReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        if (i.action != Telephony.Sms.Intents.SMS_DELIVER_ACTION) return
        val msgs = Telephony.Sms.Intents.getMessagesFromIntent(i) ?: return
        if (msgs.isEmpty()) return
        // One intent = one message, possibly in several parts.
        val first = msgs[0]
        DefaultSms.saveSms(
            c, Telephony.Sms.MESSAGE_TYPE_INBOX, first.displayOriginatingAddress ?: first.originatingAddress ?: "",
            msgs.joinToString("") { it.displayMessageBody ?: "" },
            System.currentTimeMillis(), first.timestampMillis, DefaultSms.subId(i),
        )
    }
}

/** MMS download notice, delivered only to the default texting app: fetch it. */
class MmsWapPushDeliverReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        if (i.action != Telephony.Sms.Intents.WAP_PUSH_DELIVER_ACTION) return
        val data = i.getByteArrayExtra("data") ?: return
        try {
            DefaultSms.download(c, data, DefaultSms.subId(i))
        } catch (e: Exception) {
            Log.e("DefaultSms", "download", e)
        }
    }
}

/** The carrier download finished: save the message, then acknowledge it. */
class MmsDownloadedReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        val file = File(i.getStringExtra("file") ?: return)
        val sub = i.getIntExtra("sub", -1)
        val result = resultCode // after goAsync() it always reads 0
        val pending = goAsync()
        Thread {
            try {
                if (result == Activity.RESULT_OK && file.exists() &&
                    DefaultSms.saveRetrieved(c, file.readBytes(), sub)) {
                    i.getStringExtra("txn")?.let { DefaultSms.notifyResp(c, it, sub) }
                } else {
                    Log.w("DefaultSms", "MMS download failed: result $result, file ${file.exists()}")
                }
            } catch (e: Exception) {
                Log.e("DefaultSms", "save MMS", e)
            } finally {
                file.delete()
                pending.finish()
            }
        }.start()
    }
}

/** "Reply with a message" from the incoming-call screen: send and save. */
class HeadlessSmsSendService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val text = intent?.getStringExtra(Intent.EXTRA_TEXT)
        val to = intent?.data?.schemeSpecificPart?.substringBefore('?')
            ?.split(',', ';')?.map { Uri.decode(it).trim() }?.filter { it.isNotEmpty() }
        if (!text.isNullOrEmpty() && !to.isNullOrEmpty()) {
            val sub = intent.let(DefaultSms::subId)
            val sms = DefaultSms.smsManager(this, sub)
            for (a in to) {
                try {
                    sms.sendMultipartTextMessage(a, null, sms.divideMessage(text), null, null)
                    if (DefaultSms.isDefault(this)) {
                        val now = System.currentTimeMillis()
                        DefaultSms.saveSms(this, Telephony.Sms.MESSAGE_TYPE_SENT, a, text, now, now, sub)
                    }
                } catch (e: Exception) {
                    Log.e("DefaultSms", "respond via message", e)
                }
            }
        }
        stopSelf(startId)
        return START_NOT_STICKY
    }
}

/** sms:/smsto: links ("Message" in Contacts): open that person's texts chat. */
class SmsComposeActivity : Activity() {
    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        val number = intent?.data?.schemeSpecificPart?.substringBefore('?')
            ?.split(',', ';')?.firstOrNull()?.let { Uri.decode(it).trim() }
        if (!number.isNullOrEmpty()) LocalSms.compose(number)
        startActivity(Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT))
        finish()
    }
}
