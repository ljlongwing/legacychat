package chat.fluffy.fluffychat

// LJ fork: MMS PDUs (OMA MMS encapsulation 1.2, WAP binary headers).
// Builds "M-Send.req" (recipients + a multipart/mixed body of text and media;
// the phone fills in our own number) and "M-NotifyResp.ind"; reads download
// notices and downloaded messages ("M-Retrieve.conf") when LegacyChat is the
// default texting app.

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

    // --- M-NotifyResp.ind: "retrieved", sent after downloading ------------------

    fun notifyRespInd(transactionId: String): ByteArray {
        val out = ByteArrayOutputStream()
        out.write(0x8C); out.write(0x83)                 // X-Mms-Message-Type: m-notifyresp-ind
        out.write(0x98); text(out, transactionId)       // X-Mms-Transaction-ID
        out.write(0x8D); out.write(0x92)                 // X-Mms-MMS-Version: 1.2
        out.write(0x95); out.write(0x81)                 // X-Mms-Status: retrieved
        out.write(0x91); out.write(0x81)                 // X-Mms-Report-Allowed: no
        return out.toByteArray()
    }

    // --- reading -----------------------------------------------------------------

    class Parsed {
        var messageType = 0
        var transactionId: String? = null
        var contentLocation: String? = null
        var from: String? = null
        val to = mutableListOf<String>()
        val cc = mutableListOf<String>()
        var date: Long? = null
        var subject: String? = null
        var messageId: String? = null
        val parts = mutableListOf<Part>()
    }

    private val wellKnownMime = mapOf(
        0x00 to "*/*", 0x01 to "text/*", 0x02 to "text/html", 0x03 to "text/plain",
        0x06 to "text/x-vCalendar", 0x07 to "text/x-vCard", 0x1C to "image/*", 0x1D to "image/gif",
        0x1E to "image/jpeg", 0x1F to "image/tiff", 0x20 to "image/png", 0x21 to "image/vnd.wap.wbmp",
        0x23 to "application/vnd.wap.multipart.mixed", 0x26 to "application/vnd.wap.multipart.alternative",
        0x33 to "application/vnd.wap.multipart.related",
    )

    private class Reader(val b: ByteArray, var pos: Int = 0) {
        fun more() = pos < b.size
        fun peek() = b[pos].toInt() and 0xFF
        fun byte() = b[pos++].toInt() and 0xFF
        fun uintvar(): Long {
            var v = 0L
            while (true) { val x = byte(); v = (v shl 7) or (x and 0x7F).toLong(); if (x and 0x80 == 0) return v }
        }
        /** Value-length: short (0..30) or 31 + uintvar. */
        fun valueLength(): Int { val x = byte(); return if (x == 31) uintvar().toInt() else x }
        fun textString(): String {
            if (more() && (peek() == 0x7F || peek() == 0x22)) pos++ // quote
            val start = pos
            while (more() && b[pos].toInt() != 0) pos++
            val s = String(b, start, pos - start, Charsets.UTF_8)
            if (more()) pos++ // NUL
            return s
        }
        fun longInteger(): Long { val n = byte(); var v = 0L; repeat(n) { v = (v shl 8) or byte().toLong() }; return v }
        fun integer(): Long = if (peek() >= 0x80) (byte() and 0x7F).toLong() else longInteger()
        /** Encoded-string-value: plain text, or length + charset + text. */
        fun encodedString(): String {
            if (peek() > 31) return textString()
            val len = valueLength(); val end = pos + len
            val charset = integer()
            val start = pos
            var stop = end
            if (stop > start && b[stop - 1].toInt() == 0) stop--
            if (stop > start && (b[start].toInt() and 0xFF) == 0x7F) pos = start + 1
            val cs = when (charset) { 1000L -> Charsets.UTF_16; 4L -> Charsets.ISO_8859_1; 3L -> Charsets.US_ASCII; else -> Charsets.UTF_8 }
            val s = String(b, pos, stop - pos, cs)
            pos = end
            return s
        }
        fun skipValue() {
            val x = peek()
            when {
                x <= 30 -> { pos++; pos += x }
                x == 31 -> { pos++; pos += uintvar().toInt() }
                x < 128 -> textString()
                else -> pos++
            }
        }
    }

    private fun address(s: String) = s.substringBefore("/TYPE=").trim()

    fun parse(pdu: ByteArray): Parsed {
        val m = Parsed()
        val r = Reader(pdu)
        while (r.more()) {
            val field = r.peek()
            if (field < 0x80) { r.textString(); r.textString(); continue } // application header
            r.pos++
            when (field) {
                0x8C -> m.messageType = r.byte()
                0x98 -> m.transactionId = r.textString()
                0x83 -> m.contentLocation = r.textString()
                0x8B -> m.messageId = r.textString()
                0x96 -> m.subject = r.encodedString()
                0x97 -> m.to.add(address(r.encodedString()))
                0x82 -> m.cc.add(address(r.encodedString()))
                0x85 -> m.date = r.longInteger()
                0x89 -> {
                    val len = r.valueLength(); val end = r.pos + len
                    if (r.byte() == 0x80) m.from = address(r.encodedString())
                    r.pos = end
                }
                0x84 -> { // Content-Type: the last header, the body follows
                    contentType(r)
                    if (m.messageType == 0x84) readParts(r, m.parts)
                    return m
                }
                else -> r.skipValue()
            }
        }
        return m
    }

    /** Content-type value; returns (mime, charset, name). */
    private fun contentType(r: Reader): Triple<String, Long, String?> {
        val x = r.peek()
        if (x >= 0x80) return Triple(wellKnownMime[r.byte() and 0x7F] ?: "application/octet-stream", 106, null)
        if (x > 31) return Triple(r.textString(), 106, null)
        val len = r.valueLength(); val end = r.pos + len
        val mime = if (r.peek() >= 0x80) wellKnownMime[r.byte() and 0x7F] ?: "application/octet-stream"
            else if (r.peek() > 31) r.textString() else { r.integer(); "application/octet-stream" }
        var charset = 106L
        var name: String? = null
        while (r.pos < end) {
            when (val p = r.peek()) {
                0x81 -> { r.pos++; charset = r.integer() }          // charset
                0x85, 0x97 -> { r.pos++; name = r.textString() }    // name
                else -> if (p >= 0x80) { r.pos++; r.skipValue() } else { r.textString(); r.textString() }
            }
        }
        r.pos = end
        return Triple(mime, charset, name)
    }

    private fun readParts(r: Reader, out: MutableList<Part>) {
        val count = r.uintvar().toInt()
        repeat(count) {
            val headLen = r.uintvar().toInt()
            val dataLen = r.uintvar().toInt()
            val headEnd = r.pos + headLen
            val (mime, charset, ctName) = contentType(r)
            var name = ctName
            while (r.pos < headEnd) {
                val f = r.peek()
                if (f < 0x80) { r.textString(); r.textString(); continue }
                r.pos++
                when (f) {
                    0x8E -> name = name ?: r.textString()           // Content-Location
                    0xC0 -> { val id = r.textString(); name = name ?: id.trim('<', '>') } // Content-ID
                    else -> r.skipValue()
                }
            }
            r.pos = headEnd
            var data = r.b.copyOfRange(r.pos, minOf(r.pos + dataLen, r.b.size))
            r.pos += dataLen
            if (mime.startsWith("text/") && charset != 106L) {
                val cs = when (charset) { 1000L -> Charsets.UTF_16; 4L -> Charsets.ISO_8859_1; else -> Charsets.US_ASCII }
                data = String(data, cs).toByteArray(Charsets.UTF_8)
            }
            out.add(Part(mime, name ?: "part$it", data))
        }
    }
}
