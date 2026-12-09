package com.mindfullock.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HeartbeatPayloadTest {

    @Test
    fun shouldSendHeartbeat_requiresCommitmentModeAndAllCredentials() {
        assertFalse(HeartbeatLogic.shouldSendHeartbeat(false, "dev-1", "secret-1234", "https://jeda-backend.vercel.app/api"))
        assertFalse(HeartbeatLogic.shouldSendHeartbeat(true, "", "secret-1234", "https://jeda-backend.vercel.app/api"))
        assertFalse(HeartbeatLogic.shouldSendHeartbeat(true, "dev-1", null, "https://jeda-backend.vercel.app/api"))
        assertFalse(HeartbeatLogic.shouldSendHeartbeat(true, "dev-1", "secret-1234", "invalid-url"))
        assertTrue(HeartbeatLogic.shouldSendHeartbeat(true, "dev-1", "secret-1234", "https://jeda-backend.vercel.app/api"))
    }

    @Test
    fun buildHeartbeatEndpoint_stripsTrailingSlashCleanly() {
        assertEquals(
            "https://jeda-backend.vercel.app/api/devices/heartbeat",
            HeartbeatLogic.buildHeartbeatEndpoint("https://jeda-backend.vercel.app/api/")
        )
        assertEquals(
            "https://jeda-backend.vercel.app/api/devices/heartbeat",
            HeartbeatLogic.buildHeartbeatEndpoint("https://jeda-backend.vercel.app/api")
        )
    }

    @Test
    fun buildHeartbeatPayload_producesValidJsonWithExpectedFields() {
        val raw = HeartbeatLogic.buildHeartbeatPayload("dev-abc", "sec-xyz")
        assertEquals("{\"device_id\":\"dev-abc\",\"device_secret\":\"sec-xyz\"}", raw)

        val escaped = HeartbeatLogic.buildHeartbeatPayload("dev\"1", "sec\\2")
        assertEquals("{\"device_id\":\"dev\\\"1\",\"device_secret\":\"sec\\\\2\"}", escaped)
    }
}
