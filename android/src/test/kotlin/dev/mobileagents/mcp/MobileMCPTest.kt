package dev.mobileagents.mcp

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class MobileMCPTest {

    @Test
    fun executesInProcessMCPProtocolLifecycle() {
        val server = MobileMCPServer.standardMobileServer()
        val client = MobileMCPClient(server)

        val initResp = client.initialize()
        assertNull(initResp.error)
        assertTrue(initResp.result!!.contains("MobileMCP-Android"))

        val toolsResp = client.listTools()
        assertEquals("[calendar.create_event,health.read_steps]", toolsResp.result)

        val callResp = client.callTool(
            name = "calendar.create_event",
            arguments = mapOf("title" to "Sprint Demo", "isoDate" to "2026-12-02T17:00:00Z")
        )
        assertNull(callResp.error)
        assertTrue(callResp.result!!.contains("Sprint Demo"))

        val resourceResp = client.readResource(uri = "mobile://contacts/favorites")
        assertNull(resourceResp.error)
        assertTrue(resourceResp.result!!.contains("Farooq Mulla"))
    }

    @Test
    fun enforcesOSPermissionsAndRequiredArguments() {
        val server = MobileMCPServer.standardMobileServer()
        val client = MobileMCPClient(server)

        val deniedHealth = client.callTool(name = "health.read_steps", arguments = emptyMap())
        assertEquals(-32001, deniedHealth.error?.code)
        assertTrue(deniedHealth.error!!.message.contains("denied"))

        server.setPermission(MCPPermissionStatus.AUTHORIZED, MCPSystemCapability.HEALTH)
        val allowedHealth = client.callTool(name = "health.read_steps", arguments = emptyMap())
        assertNull(allowedHealth.error)
        assertEquals("{\"steps\":8420}", allowedHealth.result)

        val missingArg = client.callTool(
            name = "calendar.create_event",
            arguments = mapOf("title" to "Missing Date")
        )
        assertEquals(-32602, missingArg.error?.code)
    }

    @Test
    fun managesResourceSubscriptionsAndBlocksTraversal() {
        val hub = MCPSubscriptionAndSecurityHub()
        assertEquals(2, hub.listRoots().size)

        hub.subscribe("mobile://calendar/today")
        assertTrue(hub.isSubscribed("mobile://calendar/today"))

        val notification = hub.notifyResourceMutated("mobile://calendar/today")
        assertTrue(notification!!.contains("notifications/resources/updated"))

        var threw = false
        try {
            hub.subscribe("mobile://files/../../etc/passwd")
        } catch (_: IllegalArgumentException) {
            threw = true
        }
        assertTrue(threw)
    }
}
