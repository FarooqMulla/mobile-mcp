import Testing
@testable import MobileMCP

@Suite("MobileMCP Tests")
struct MobileMCPTests {

    @Test("Performs in-process MCP initialize, tools/list, tools/call, and resources/read")
    func executesInProcessMCPProtocolLifecycle() async {
        let server = await MobileMCPServer.standardMobileServer()
        let client = MobileMCPClient(server: server)

        let initResp = await client.initialize()
        #expect(initResp.error == nil)
        #expect(initResp.result?.contains("MobileMCP-iOS") == true)

        let toolsResp = await client.listTools()
        #expect(toolsResp.result == "[calendar.create_event,health.read_steps]")

        let callResp = await client.callTool(
            name: "calendar.create_event",
            arguments: ["title": "Sprint Demo", "isoDate": "2026-12-02T17:00:00Z"]
        )
        #expect(callResp.error == nil)
        #expect(callResp.result?.contains("Sprint Demo") == true)

        let resourceResp = await client.readResource(uri: "mobile://contacts/favorites")
        #expect(resourceResp.error == nil)
        #expect(resourceResp.result?.contains("Farooq Mulla") == true)
    }

    @Test("Enforces OS capability permission preflight and required argument validation")
    func enforcesOSPermissionsAndRequiredArguments() async {
        let server = await MobileMCPServer.standardMobileServer()
        let client = MobileMCPClient(server: server)

        // HealthKit is denied by default in standardMobileServer
        let deniedHealth = await client.callTool(name: "health.read_steps", arguments: [:])
        #expect(deniedHealth.error?.code == -32001)
        #expect(deniedHealth.error?.message.contains("denied") == true)

        // Grant HealthKit permission and retry
        await server.setPermission(.authorized, for: .health)
        let allowedHealth = await client.callTool(name: "health.read_steps", arguments: [:])
        #expect(allowedHealth.error == nil)
        #expect(allowedHealth.result == "{\"steps\":8420}")

        // Missing required 'isoDate' parameter
        let missingArg = await client.callTool(
            name: "calendar.create_event",
            arguments: ["title": "Missing Date"]
        )
        #expect(missingArg.error?.code == -32602)
    }

    @Test("Manages reactive resource subscriptions and blocks path traversal URIs")
    func managesResourceSubscriptionsAndBlocksTraversal() async throws {
        let hub = MCPSubscriptionAndSecurityHub()
        #expect(await hub.listRoots().count == 2)

        try await hub.subscribe(uri: "mobile://calendar/today")
        #expect(await hub.isSubscribed(uri: "mobile://calendar/today") == true)

        let notification = await hub.notifyResourceMutated(uri: "mobile://calendar/today")
        #expect(notification?.contains("notifications/resources/updated") == true)

        await #expect(throws: MCPSubscriptionError.invalidResourceURI("mobile://files/../../etc/passwd")) {
            try await hub.subscribe(uri: "mobile://files/../../etc/passwd")
        }
    }
}
