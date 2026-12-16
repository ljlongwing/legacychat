package chat.fluffy.fluffychat

// LJ fork: builds the MMS "M-Send.req" PDU (OMA MMS encapsulation 1.2, WAP
// binary headers) that SmsManager.sendMultimediaMessage sends to the
// carrier. Only what sending needs: recipients, and a multipart/mixed body of
// text and media parts. The phone fills in our own number (insert-address-token).

import java.io.ByteArrayOutputStream

/** Own subclass: plugins declare androidx FileProvider too, and the manifest merges by class name. */
class MmsFileProvider : androidx.core.content.FileProvider()

object MmsPdu {
    class Part(val mime: String, val name: String, val data: ByteArray)

    fun sendReq(to: List<String>, parts: List<Part>, transactionId: String): ByteArray {
        val out = ByteArrayOutputStream()
        out.write(0x8C); out.write(0x80)                 // X-Mms-Message-Type: m-send-req
        out.write(0x98); text(out, transactionId)       // X-Mms-Transaction-ID
        out.write(0x8D); out.write(0x92)                 // X-Mms-MMS-Version: 1.2
        out.write(0x89); out.write(0x01); out.write(0x81) // From: insert-address-token
        for (a in to) {
            out.write(0x97)                             // To
            text(out, if (a.contains('@')) a else a.filter { it.isDigit() || it == '+' } + "/TYPE=PLMN")
        }
        out.write(0x86); out.write(0x81)                 // X-Mms-Delivery-Report: no
        out.write(0x90); out.write(0x81)                 // X-Mms-Read-Report: no
        out.write(0x84); out.write(0xA3)                 // Content-Type: application/vnd.wap.multipart.mixed
        uintvar(out, parts.size.toLong())
        for (p in parts) {
            val head = ByteArrayOutputStream()
            contentType(head, p.mime, p.name)
            head.write(0x8E); text(head, p.name)         // Content-Location
            val h = head.toByteArray()
            uintvar(out, h.size.toLong())
            uintvar(out, p.data.size.toLong())
            out.write(h)
            out.write(p.data)
        }
        return out.toByteArray()
    }

    private fun contentType(out: ByteArrayOutputStream, mime: String, name: String) {
        val v = ByteArrayOutputStream()
        if (mime == "text/plain") {
            v.write(0x83)                               // text/plain
            v.write(0x81); v.write(0xEA)                 // charset=utf-8
        } else {
            text(v, mime)
            if (name.isNotEmpty()) { v.write(0x85); text(v, name) } // name=
        }
        val b = v.toByteArray()
        if (b.size < 31) out.write(b.size) else { out.write(0x1F); uintvar(out, b.size.toLong()) }
        out.write(b)
    }

    private fun text(out: ByteArrayOutputStream, s: String) {
        val b = s.toByteArray(Charsets.UTF_8)
        if (b.isNotEmpty() && (b[0].toInt() and 0xFF) >= 0x80) out.write(0x7F) // quote
        out.write(b); out.write(0)
    }

    fun uintvar(out: ByteArrayOutputStream, value: Long) {
        var v = value
        val groups = ArrayList<Int>()
        do { groups.add((v and 0x7F).toInt()); v = v shr 7 } while (v > 0)
        for (i in groups.indices.reversed()) out.write(if (i > 0) groups[i] or 0x80 else groups[i])
    }
}
