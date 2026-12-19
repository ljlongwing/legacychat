package chat.fluffy.fluffychat

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.ByteArrayOutputStream

class MmsPduTest {
    @Test
    fun readsADownloadedMessage() {
        // A send-req we build, turned into a retrieve-conf with a sender and date.
        val body = MmsPdu.sendReq(
            listOf("+17195550100", "+13035550199"),
            listOf(MmsPdu.Part("text/plain", "text_0.txt", "Hi 👋".toByteArray()),
                MmsPdu.Part("image/jpeg", "pic.jpg", byteArrayOf(1, 2, 3, 4))),
            "T1",
        )
        val pdu = ByteArrayOutputStream().apply {
            write(0x8C); write(0x84)                            // m-retrieve-conf
            write(0x8B); write("mid-1".toByteArray()); write(0) // Message-ID
            write(0x85); write(4); write(byteArrayOf(0x67, 0x00, 0x00, 0x01)) // Date
            val from = "+15125550123/TYPE=PLMN".toByteArray()
            write(0x89); write(from.size + 2); write(0x80); write(from); write(0) // From
            write(body, 2, body.size - 2)                       // rest of the send-req
        }.toByteArray()
        val m = MmsPdu.parse(pdu)
        assertEquals(0x84, m.messageType)
        assertEquals("+15125550123", m.from)
        assertEquals(listOf("+17195550100", "+13035550199"), m.to)
        assertEquals(0x67000001L, m.date)
        assertEquals("mid-1", m.messageId)
        assertEquals(2, m.parts.size)
        assertEquals("text/plain", m.parts[0].mime)
        assertEquals("Hi 👋", String(m.parts[0].data))
        assertEquals("image/jpeg", m.parts[1].mime)
        assertEquals("pic.jpg", m.parts[1].name)
        assertArrayEquals(byteArrayOf(1, 2, 3, 4), m.parts[1].data)
    }

    @Test
    fun readsADownloadNotice() {
        val pdu = ByteArrayOutputStream().apply {
            write(0x8C); write(0x82)                                    // m-notification-ind
            write(0x98); write("TX9".toByteArray()); write(0)            // Transaction-ID
            write(0x8D); write(0x92)
            write(0x88); write(5); write(0x81); write(3); write(byteArrayOf(0x01, 0x51, 0x80.toByte())) // Expiry (skipped)
            write(0x83); write("http://mmsc.example/abc".toByteArray()); write(0) // Content-Location
        }.toByteArray()
        val n = MmsPdu.parse(pdu)
        assertEquals(0x82, n.messageType)
        assertEquals("TX9", n.transactionId)
        assertEquals("http://mmsc.example/abc", n.contentLocation)
    }
}
