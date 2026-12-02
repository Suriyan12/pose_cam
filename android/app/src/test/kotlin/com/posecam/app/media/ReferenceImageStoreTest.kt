package com.posecam.app.media

import org.junit.Assert.assertEquals
import org.junit.Test

class ReferenceImageStoreTest {

    @Test
    fun sampleSize_keepsLongEdgeAtLeastTarget() {
        assertEquals(1, ReferenceImageStore.sampleSizeFor(2000, 1500, 2560))
        assertEquals(1, ReferenceImageStore.sampleSizeFor(4000, 3000, 2560)) // 4000/2 = 2000 < 2560
        assertEquals(2, ReferenceImageStore.sampleSizeFor(8160, 6120, 2560)) // 50 MP: /2 = 4080
        assertEquals(4, ReferenceImageStore.sampleSizeFor(12000, 16000, 2560)) // 200 MP portrait: /4 = 4000
    }

    @Test
    fun targetSize_clampsLongEdgeAndPreservesAspect() {
        assertEquals(2560 to 1920, ReferenceImageStore.targetSize(4080, 3060, 2560))
        assertEquals(1920 to 2560, ReferenceImageStore.targetSize(3000, 4000, 2560))
        assertEquals(1080 to 1350, ReferenceImageStore.targetSize(1080, 1350, 2560)) // never upscales
    }
}
