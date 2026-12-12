package chat.fluffy.fluffychat

// LJ fork: offline texts. Reads SMS/MMS from the phone's own store (Google
// Messages writes there), sends plain SMS, and tells Dart when data is down,
// so LegacyChat can show texts the bridge can't deliver without internet.

import android.Manifest
import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.Telephony
import android.telephony.SmsManager
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

object LocalSms {
    private const val CHANNEL = "io.github.ljlongwing.legacychat/sms"
    private val PERMISSIONS = arrayOf(
        Manifest.permission.READ_SMS,
        Manifest.permission.RECEIVE_SMS,
        Manifest.permission.SEND_SMS,
        Manifest.permission.READ_PHONE_STATE,
        Manifest.permission.READ_PHONE_NUMBERS,
    )
    var activity: Activity? = null
    private var observer: ContentObserver? = null

    fun register(context: Context, engine: FlutterEngine) {
        val app = context.applicationContext
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "hasPermissions" -> result.success(hasPermissions(app))
                    "requestPermissions" -> {
                        activity?.let { ActivityCompat.requestPermissions(it, PERMISSIONS, 4711) }
                        result.success(null)
                    }
                    "online" -> result.success(isOnline(app))
                    "ownNumbers" -> result.success(if (hasPermissions(app)) ownNumbers(app) else emptyList())
                    "query" -> {
                        ensureObserver(app)
                        result.success(
                            if (hasPermissions(app)) query(app, call.argument<Number>("since")!!.toLong())
                            else emptyList<Map<String, Any?>>()
                        )
                    }
                    "send" -> {
                        val sms = if (android.os.Build.VERSION.SDK_INT >= 31)
                            app.getSystemService(SmsManager::class.java)
                        else @Suppress("DEPRECATION") SmsManager.getDefault()
                        val parts = sms.divideMessage(call.argument<String>("body")!!)
                        sms.sendMultipartTextMessage(call.argument<String>("address")!!, null, parts, null, null)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("sms", e.message, null)
            }
        }
        this.channel = channel
    }

    private var channel: MethodChannel? = null

    // Started on the first query, so it also works right after permission is granted.
    private fun ensureObserver(app: Context) {
        if (observer != null || !hasPermissions(app)) return
        observer = object : ContentObserver(Handler(Looper.getMainLooper())) {
            override fun onChange(selfChange: Boolean) {
                channel?.invokeMethod("changed", null)
            }
        }
        app.contentResolver.registerContentObserver(Uri.parse("content://mms-sms/"), true, observer!!)
    }

    fun hasPermissions(c: Context) = PERMISSIONS.all {
        ContextCompat.checkSelfPermission(c, it) == PackageManager.PERMISSION_GRANTED
    }

    fun isOnline(c: Context): Boolean {
        val cm = c.getSystemService(ConnectivityManager::class.java) ?: return false
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return false
        return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
    }

    /** Texts newer than [since] (ms): {id, inbound, addresses, body, ts}. */
    private fun query(c: Context, since: Long): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        val cr = c.contentResolver
        cr.query(
            Telephony.Sms.CONTENT_URI,
            arrayOf(Telephony.Sms._ID, Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE, Telephony.Sms.TYPE),
            "${Telephony.Sms.DATE} > ?", arrayOf(since.toString()), null,
        )?.use { cur ->
            while (cur.moveToNext()) {
                val type = cur.getInt(4)
                if (type != Telephony.Sms.MESSAGE_TYPE_INBOX && type != Telephony.Sms.MESSAGE_TYPE_SENT) continue
                out.add(mapOf(
                    "id" to "sms-${cur.getLong(0)}",
                    "inbound" to (type == Telephony.Sms.MESSAGE_TYPE_INBOX),
                    "addresses" to listOf(cur.getString(1) ?: ""),
                    "from" to cur.getString(1),
                    "body" to (cur.getString(2) ?: ""),
                    "ts" to cur.getLong(3),
                ))
            }
        }
        // MMS dates are in seconds.
        cr.query(
            Telephony.Mms.CONTENT_URI,
            arrayOf(Telephony.Mms._ID, Telephony.Mms.DATE, Telephony.Mms.MESSAGE_BOX),
            "${Telephony.Mms.DATE} > ?", arrayOf((since / 1000).toString()), null,
        )?.use { cur ->
            while (cur.moveToNext()) {
                val id = cur.getLong(0)
                val box = cur.getInt(2)
                if (box != Telephony.Mms.MESSAGE_BOX_INBOX && box != Telephony.Mms.MESSAGE_BOX_SENT) continue
                val body = mmsText(c, id)
                if (body.isBlank()) continue
                val addrs = mmsAddresses(c, id)
                out.add(mapOf(
                    "id" to "mms-$id",
                    "inbound" to (box == Telephony.Mms.MESSAGE_BOX_INBOX),
                    "addresses" to addrs.map { it.first }.distinct(),
                    "from" to addrs.firstOrNull { it.second == 137 }?.first,
                    "body" to body,
                    "ts" to cur.getLong(1) * 1000,
                ))
            }
        }
        return out
    }

    private fun mmsText(c: Context, id: Long): String {
        val sb = StringBuilder()
        c.contentResolver.query(
            Uri.parse("content://mms/part"), arrayOf("ct", "text"), "mid = ?", arrayOf(id.toString()), null,
        )?.use { cur ->
            while (cur.moveToNext()) {
                if (cur.getString(0) == "text/plain") sb.append(cur.getString(1) ?: "")
            }
        }
        return sb.toString()
    }

    /** (address, type) pairs; type 137 = sender. */
    private fun mmsAddresses(c: Context, id: Long): List<Pair<String, Int>> {
        val list = mutableListOf<Pair<String, Int>>()
        c.contentResolver.query(
            Uri.parse("content://mms/$id/addr"), arrayOf("address", "type"), null, null, null,
        )?.use { cur ->
            while (cur.moveToNext()) {
                val a = cur.getString(0) ?: continue
                if (a != "insert-address-token") list.add(a to cur.getInt(1))
            }
        }
        return list
    }

    @android.annotation.SuppressLint("MissingPermission")
    private fun ownNumbers(c: Context): List<String> {
        val sm = c.getSystemService(android.telephony.SubscriptionManager::class.java) ?: return emptyList()
        return (sm.activeSubscriptionInfoList ?: emptyList()).mapNotNull {
            @Suppress("DEPRECATION")
            if (android.os.Build.VERSION.SDK_INT >= 33) sm.getPhoneNumber(it.subscriptionId) else it.number
        }.filter { it.isNotBlank() }
    }
}

/** Notifies about a text that arrives while data is down (push can't). */
class LocalSmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        if (!prefs.getBoolean("flutter.io.github.ljlongwing.offline_sms", false)) return
        if (!prefs.getBoolean("flutter.io.github.ljlongwing.device_notifications", true)) return
        if (LocalSms.isOnline(context)) return
        val msgs = Telephony.Sms.Intents.getMessagesFromIntent(intent) ?: return
        if (msgs.isEmpty()) return
        val number = msgs[0].displayOriginatingAddress ?: ""
        // Names come from Dart (sms_names: {last 10 digits: name}), cached while online.
        val from = try {
            org.json.JSONObject(prefs.getString("flutter.io.github.ljlongwing.sms_names", "{}")!!)
                .optString(number.filter { it.isDigit() }.takeLast(10), number)
        } catch (e: Exception) { number }
        val body = msgs.joinToString("") { it.displayMessageBody ?: "" }
        val nm = context.getSystemService(NotificationManager::class.java) ?: return
        nm.createNotificationChannel(
            NotificationChannel("offline_sms", "Offline texts", NotificationManager.IMPORTANCE_HIGH)
        )
        val open = PendingIntent.getActivity(
            context, 0,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE,
        )
        nm.notify(
            number.hashCode(),
            NotificationCompat.Builder(context, "offline_sms")
                .setSmallIcon(R.drawable.notifications_icon)
                .setContentTitle(from)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setContentIntent(open)
                .setAutoCancel(true)
                .build(),
        )
    }
}
