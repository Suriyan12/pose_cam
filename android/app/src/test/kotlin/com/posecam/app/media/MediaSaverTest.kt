package com.posecam.app.media

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.text.SimpleDateFormat
import java.util.Locale

class MediaSaverTest {

    private val fmt = SimpleDateFormat("yyyy-MM-dd HH:mm:ss.SSS", Locale.US)

    @Test
    fun baseNames_areUniqueWithinOneSecond_andMatchTheBriefFormat() {
        val namer = BaseNamer()
        val a = namer.next(fmt.parse("2026-12-02 22:15:30.100")!!)
        val b = namer.next(fmt.parse("2026-12-02 22:15:30.400")!!)
        val c = namer.next(fmt.parse("2026-12-02 22:15:30.900")!!)
        val d = namer.next(fmt.parse("2026-12-02 22:15:31.000")!!)
        assertEquals("PoseCam_20261202_221530", a)
        assertEquals("PoseCam_20261202_221530_1", b)
        assertEquals("PoseCam_20261202_221530_2", c)
        assertEquals("PoseCam_20261202_221531", d)
    }

    @Test
    fun requiredBytes_coversJpegRawAndReserve() {
        val twelveMp = 4000L * 3000
        assertEquals(twelveMp + MediaSaver.RESERVE_BYTES, MediaSaver.requiredBytes(twelveMp, null))
        assertEquals(twelveMp + twelveMp * 2 + 1_000_000 + MediaSaver.RESERVE_BYTES, MediaSaver.requiredBytes(twelveMp, twelveMp))
    }

    @Test
    fun hasRoom_blocksOnlyWhenKnownToBeTooSmall() {
        assertTrue(MediaSaver.hasRoom(null, 100))
        assertTrue(MediaSaver.hasRoom(100, 100))
        assertFalse(MediaSaver.hasRoom(99, 100))
    }

    @Test
    fun dngOrientation_matchesJpegOrientation() {
        assertEquals(1, MediaSaver.exifOrientationFor(0))
        assertEquals(6, MediaSaver.exifOrientationFor(90))
        assertEquals(3, MediaSaver.exifOrientationFor(180))
        assertEquals(8, MediaSaver.exifOrientationFor(270))
        assertEquals(6, MediaSaver.exifOrientationFor(-270))
    }
}
