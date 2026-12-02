package dev.mobileagents.mcp

enum class MCPPermissionStatus(val wireName: String) {
    AUTHORIZED("authorized"),
    NOT_DETERMINED("not_determined"),
    DENIED("denied")
}

enum class MCPSystemCapability(val capabilityId: String) {
    CALENDAR("android.provider.CalendarContract"),
    REMINDERS("android.appfunctions.reminders"),
    CONTACTS("android.provider.ContactsContract"),
    HEALTH("androidx.health.connect"),
    LOCATION("android.location.FusedLocation"),
    CLIPBOARD("android.content.ClipboardManager")
}

data class MCPJSONSchemaProperty(
    val type: String,
    val description: String
)

data class MCPToolSchema(
    val name: String,
    val description: String,
    val capability: MCPSystemCapability,
    val properties: Map<String, MCPJSONSchemaProperty>,
    val required: List<String>
)

data class MCPResourceDescriptor(
    val uri: String,
    val name: String,
    val mimeType: String,
    val capability: MCPSystemCapability
)

data class MCPPromptTemplate(
    val name: String,
    val description: String,
    val arguments: List<String>
)

data class MCPJSONRPCRequest(
    val id: String,
    val method: String,
    val params: Map<String, String> = emptyMap(),
    val jsonrpc: String = "2.0"
)

data class MCPJSONRPCError(
    val code: Int,
    val message: String
)

data class MCPJSONRPCResponse(
    val id: String,
    val result: String? = null,
    val error: MCPJSONRPCError? = null,
    val jsonrpc: String = "2.0"
)

data class RegisteredMCPTool(
    val schema: MCPToolSchema,
    val handler: (Map<String, String>) -> String
)

data class RegisteredMCPResource(
    val descriptor: MCPResourceDescriptor,
    val reader: () -> String
)

class MobileMCPServer(
    val serverName: String = "MobileMCP-Android",
    val protocolVersion: String = "2025-03-26",
    initialPermissions: Map<MCPSystemCapability, MCPPermissionStatus> = mapOf(
        MCPSystemCapability.CALENDAR to MCPPermissionStatus.AUTHORIZED,
        MCPSystemCapability.REMINDERS to MCPPermissionStatus.AUTHORIZED,
        MCPSystemCapability.CONTACTS to MCPPermissionStatus.AUTHORIZED,
        MCPSystemCapability.HEALTH to MCPPermissionStatus.DENIED,
        MCPSystemCapability.LOCATION to MCPPermissionStatus.AUTHORIZED,
        MCPSystemCapability.CLIPBOARD to MCPPermissionStatus.AUTHORIZED
    )
) {
    private val permissions = initialPermissions.toMutableMap()
    private val tools = linkedMapOf<String, RegisteredMCPTool>()
    private val resources = linkedMapOf<String, RegisteredMCPResource>()
    private val prompts = linkedMapOf<String, MCPPromptTemplate>()

    @Synchronized
    fun setPermission(status: MCPPermissionStatus, capability: MCPSystemCapability) {
        permissions[capability] = status
    }

    @Synchronized
    fun registerTool(tool: RegisteredMCPTool) {
        tools[tool.schema.name] = tool
    }

    @Synchronized
    fun registerResource(resource: RegisteredMCPResource) {
        resources[resource.descriptor.uri] = resource
    }

    @Synchronized
    fun registerPrompt(prompt: MCPPromptTemplate) {
        prompts[prompt.name] = prompt
    }

    @Synchronized
    fun handle(request: MCPJSONRPCRequest): MCPJSONRPCResponse {
        return when (request.method) {
            "initialize" -> MCPJSONRPCResponse(
                id = request.id,
                result = "{\"serverName\":\"$serverName\",\"protocolVersion\":\"$protocolVersion\"}"
            )
            "tools/list" -> {
                val names = tools.values.map { it.schema.name }.sorted().joinToString(",")
                MCPJSONRPCResponse(id = request.id, result = "[$names]")
            }
            "tools/call" -> {
                val name = request.params["name"]
                val tool = if (name != null) tools[name] else null
                if (tool == null) {
                    return MCPJSONRPCResponse(
                        id = request.id,
                        error = MCPJSONRPCError(-32601, "Tool not found")
                    )
                }
                val status = permissions[tool.schema.capability] ?: MCPPermissionStatus.NOT_DETERMINED
                if (status != MCPPermissionStatus.AUTHORIZED) {
                    return MCPJSONRPCResponse(
                        id = request.id,
                        error = MCPJSONRPCError(
                            -32001,
                            "Capability '${tool.schema.capability.capabilityId}' permission is ${status.wireName}"
                        )
                    )
                }
                for (reqKey in tool.schema.required) {
                    if (!request.params.containsKey(reqKey)) {
                        return MCPJSONRPCResponse(
                            id = request.id,
                            error = MCPJSONRPCError(-32602, "Missing required argument '$reqKey'")
                        )
                    }
                }
                try {
                    MCPJSONRPCResponse(id = request.id, result = tool.handler(request.params))
                } catch (e: Exception) {
                    MCPJSONRPCResponse(
                        id = request.id,
                        error = MCPJSONRPCError(-32000, e.message ?: "Execution failed")
                    )
                }
            }
            "resources/list" -> {
                val uris = resources.values.map { it.descriptor.uri }.sorted().joinToString(",")
                MCPJSONRPCResponse(id = request.id, result = "[$uris]")
            }
            "resources/read" -> {
                val uri = request.params["uri"]
                val resource = if (uri != null) resources[uri] else null
                if (resource == null) {
                    return MCPJSONRPCResponse(
                        id = request.id,
                        error = MCPJSONRPCError(-32601, "Resource not found")
                    )
                }
                val status = permissions[resource.descriptor.capability] ?: MCPPermissionStatus.NOT_DETERMINED
                if (status != MCPPermissionStatus.AUTHORIZED) {
                    return MCPJSONRPCResponse(
                        id = request.id,
                        error = MCPJSONRPCError(
                            -32001,
                            "Capability '${resource.descriptor.capability.capabilityId}' permission is ${status.wireName}"
                        )
                    )
                }
                MCPJSONRPCResponse(id = request.id, result = resource.reader())
            }
            "prompts/list" -> {
                val names = prompts.keys.sorted().joinToString(",")
                MCPJSONRPCResponse(id = request.id, result = "[$names]")
            }
            else -> MCPJSONRPCResponse(
                id = request.id,
                error = MCPJSONRPCError(-32601, "Method '${request.method}' not supported")
            )
        }
    }

    companion object {
        fun standardMobileServer(): MobileMCPServer {
            val server = MobileMCPServer()
            server.registerTool(
                RegisteredMCPTool(
                    schema = MCPToolSchema(
                        name = "calendar.create_event",
                        description = "Create a CalendarContract event on Android",
                        capability = MCPSystemCapability.CALENDAR,
                        properties = mapOf(
                            "title" to MCPJSONSchemaProperty("string", "Event title"),
                            "isoDate" to MCPJSONSchemaProperty("string", "ISO-8601 start time")
                        ),
                        required = listOf("title", "isoDate")
                    ),
                    handler = { params ->
                        "{\"created\":true,\"title\":\"${params["title"] ?: ""}\",\"isoDate\":\"${params["isoDate"] ?: ""}\"}"
                    }
                )
            )
            server.registerTool(
                RegisteredMCPTool(
                    schema = MCPToolSchema(
                        name = "health.read_steps",
                        description = "Read today's step count from Health Connect",
                        capability = MCPSystemCapability.HEALTH,
                        properties = emptyMap(),
                        required = emptyList()
                    ),
                    handler = { "{\"steps\":8420}" }
                )
            )
            server.registerResource(
                RegisteredMCPResource(
                    descriptor = MCPResourceDescriptor(
                        uri = "mobile://contacts/favorites",
                        name = "Favorite Contacts",
                        mimeType = "application/json",
                        capability = MCPSystemCapability.CONTACTS
                    ),
                    reader = { "[{\"name\":\"Farooq Mulla\",\"role\":\"Mobile Lead\"}]" }
                )
            )
            server.registerPrompt(
                MCPPromptTemplate(
                    name = "daily_briefing",
                    description = "Summarize today's calendar and top reminders",
                    arguments = listOf("date")
                )
            )
            return server
        }
    }
}

class MobileMCPClient(private val server: MobileMCPServer) {
    fun initialize(): MCPJSONRPCResponse =
        server.handle(MCPJSONRPCRequest(id = "init-1", method = "initialize"))

    fun listTools(): MCPJSONRPCResponse =
        server.handle(MCPJSONRPCRequest(id = "tools-1", method = "tools/list"))

    fun callTool(
        id: String = "call-1",
        name: String,
        arguments: Map<String, String>
    ): MCPJSONRPCResponse {
        val params = arguments.toMutableMap()
        params["name"] = name
        return server.handle(MCPJSONRPCRequest(id = id, method = "tools/call", params = params))
    }

    fun readResource(id: String = "res-1", uri: String): MCPJSONRPCResponse =
        server.handle(MCPJSONRPCRequest(id = id, method = "resources/read", params = mapOf("uri" to uri)))
}
