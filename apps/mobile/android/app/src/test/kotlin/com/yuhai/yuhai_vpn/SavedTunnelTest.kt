package com.yuhai.yuhai_vpn

import org.junit.Assert.*
import org.junit.Test

class SavedTunnelTest {
    private val config = """{"outbounds":[{"tag":"proxy","settings":{"password":"a\"b\\\\c"}}]}"""

    @Test fun writesAndReadsBack() {
        val t = SavedTunnel.read(SavedTunnel("830:12", "e1", "新加坡", 1_798_000_000_000, config).write())!!
        assertEquals("830:12", t.identity)
        assertEquals("e1", t.line)
        assertEquals("新加坡", t.place)
        assertEquals(1_798_000_000_000, t.since)
        assertEquals(config, t.config)
    }

    @Test fun ignoresAnythingDamaged() {
        val good = SavedTunnel("830:12", "", "", 1, config).write()
        assertNotNull(SavedTunnel.read(good))
        for (bad in listOf("", "null", "[]", "{}", good.dropLast(3), good.replace("830:12", "830 12"), good.replace("\"v\":1", "\"v\":2")))
            assertNull(bad, SavedTunnel.read(bad))
        assertNull(SavedTunnel.read(SavedTunnel("830:12", "e1", "", 1, "").write()))
    }
}
