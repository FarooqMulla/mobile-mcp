import Foundation

// MARK: - In-Process Model Context Protocol (MCP) Types for Mobile

public enum MCPPermissionStatus: String, Sendable, Codable, Equatable {
    case authorized
    case notDetermined = "not_determined"
    case denied
}

public enum MCPSystemCapability: String, Sendable, Codable, Equatable {
    case calendar = "ios.eventkit.calendar"
    case reminders = "ios.eventkit.reminders"
    case contacts = "ios.contacts"
    case health = "ios.healthkit"
    case location = "ios.corelocation"
    case clipboard = "ios.uipasteboard"
}

public struct MCPJSONSchemaProperty: Sendable, Codable, Equatable {
    public let type: String
    public let description: String

    public init(type: String, description: String) {
        self.type = type
        self.description = description
    }
}

public struct MCPToolSchema: Sendable, Codable, Equatable {
    public let name: String
    public let description: String
    public let capability: MCPSystemCapability
    public let properties: [String: MCPJSONSchemaProperty]
    public let required: [String]

    public init(
        name: String,
        description: String,
        capability: MCPSystemCapability,
        properties: [String: MCPJSONSchemaProperty],
        required: [String]
    ) {
        self.name = name
        self.description = description
        self.capability = capability
        self.properties = properties
        self.required = required
    }
}

public struct MCPResourceDescriptor: Sendable, Codable, Equatable {
    public let uri: String
    public let name: String
    public let mimeType: String
    public let capability: MCPSystemCapability

    public init(uri: String, name: String, mimeType: String, capability: MCPSystemCapability) {
        self.uri = uri
        self.name = name
        self.mimeType = mimeType
        self.capability = capability
    }
}

public struct MCPPromptTemplate: Sendable, Codable, Equatable {
    public let name: String
    public let description: String
    public let arguments: [String]

    public init(name: String, description: String, arguments: [String]) {
        self.name = name
        self.description = description
        self.arguments = arguments
    }
}

// MARK: - JSON-RPC 2.0 Request / Response Envelopes

public struct MCPJSONRPCRequest: Sendable, Codable, Equatable {
    public let jsonrpc: String
    public let id: String
    public let method: String
    public let params: [String: String]

    public init(id: String, method: String, params: [String: String] = [:]) {
        self.jsonrpc = "2.0"
        self.id = id
        self.method = method
        self.params = params
    }
}

public struct MCPJSONRPCError: Sendable, Codable, Equatable {
    public let code: Int
    public let message: String

    public init(code: Int, message: String) {
        self.code = code
        self.message = message
    }
}

public struct MCPJSONRPCResponse: Sendable, Codable, Equatable {
    public let jsonrpc: String
    public let id: String
    public let result: String?
    public let error: MCPJSONRPCError?

    public init(id: String, result: String? = nil, error: MCPJSONRPCError? = nil) {
        self.jsonrpc = "2.0"
        self.id = id
        self.result = result
        self.error = error
    }
}

// MARK: - MobileMCP Server & Client

public struct RegisteredMCPTool: Sendable {
    public let schema: MCPToolSchema
    public let handler: @Sendable ([String: String]) async throws -> String

    public init(
        schema: MCPToolSchema,
        handler: @escaping @Sendable ([String: String]) async throws -> String
    ) {
        self.schema = schema
        self.handler = handler
    }
}

public struct RegisteredMCPResource: Sendable {
    public let descriptor: MCPResourceDescriptor
    public let reader: @Sendable () async throws -> String

    public init(
        descriptor: MCPResourceDescriptor,
        reader: @escaping @Sendable () async throws -> String
    ) {
        self.descriptor = descriptor
        self.reader = reader
    }
}

public actor MobileMCPServer {
    public let serverName: String
    public let protocolVersion: String
    private var permissions: [MCPSystemCapability: MCPPermissionStatus]
    private var tools: [String: RegisteredMCPTool] = [:]
    private var resources: [String: RegisteredMCPResource] = [:]
    private var prompts: [String: MCPPromptTemplate] = [:]

    public init(
        serverName: String = "MobileMCP-iOS",
        protocolVersion: String = "2025-03-26",
        permissions: [MCPSystemCapability: MCPPermissionStatus] = [
            .calendar: .authorized,
            .reminders: .authorized,
            .contacts: .authorized,
            .health: .denied,
            .location: .authorized,
            .clipboard: .authorized
        ]
    ) {
        self.serverName = serverName
        self.protocolVersion = protocolVersion
        self.permissions = permissions
    }

    public func setPermission(_ status: MCPPermissionStatus, for capability: MCPSystemCapability) {
        permissions[capability] = status
    }

    public func registerTool(_ tool: RegisteredMCPTool) {
        tools[tool.schema.name] = tool
    }

    public func registerResource(_ resource: RegisteredMCPResource) {
        resources[resource.descriptor.uri] = resource
    }

    public func registerPrompt(_ prompt: MCPPromptTemplate) {
        prompts[prompt.name] = prompt
    }

    public func handle(_ request: MCPJSONRPCRequest) async -> MCPJSONRPCResponse {
        switch request.method {
        case "initialize":
            return MCPJSONRPCResponse(
                id: request.id,
                result: "{\"serverName\":\"\(serverName)\",\"protocolVersion\":\"\(protocolVersion)\"}"
            )

        case "tools/list":
            let names = tools.values.map(\.schema.name).sorted().joined(separator: ",")
            return MCPJSONRPCResponse(id: request.id, result: "[\(names)]")

        case "tools/call":
            guard let name = request.params["name"], let tool = tools[name] else {
                return MCPJSONRPCResponse(
                    id: request.id,
                    error: MCPJSONRPCError(code: -32601, message: "Tool not found")
                )
            }
            let status = permissions[tool.schema.capability] ?? .notDetermined
            guard status == .authorized else {
                return MCPJSONRPCResponse(
                    id: request.id,
                    error: MCPJSONRPCError(
                        code: -32001,
                        message: "Capability '\(tool.schema.capability.rawValue)' permission is \(status.rawValue)"
                    )
                )
            }
            for reqKey in tool.schema.required where request.params[reqKey] == nil {
                return MCPJSONRPCResponse(
                    id: request.id,
                    error: MCPJSONRPCError(code: -32602, message: "Missing required argument '\(reqKey)'")
                )
            }
            do {
                let output = try await tool.handler(request.params)
                return MCPJSONRPCResponse(id: request.id, result: output)
            } catch {
                return MCPJSONRPCResponse(
                    id: request.id,
                    error: MCPJSONRPCError(code: -32000, message: String(describing: error))
                )
            }

        case "resources/list":
            let uris = resources.values.map(\.descriptor.uri).sorted().joined(separator: ",")
            return MCPJSONRPCResponse(id: request.id, result: "[\(uris)]")

        case "resources/read":
            guard let uri = request.params["uri"], let resource = resources[uri] else {
                return MCPJSONRPCResponse(
                    id: request.id,
                    error: MCPJSONRPCError(code: -32601, message: "Resource not found")
                )
            }
            let status = permissions[resource.descriptor.capability] ?? .notDetermined
            guard status == .authorized else {
                return MCPJSONRPCResponse(
                    id: request.id,
                    error: MCPJSONRPCError(
                        code: -32001,
                        message: "Capability '\(resource.descriptor.capability.rawValue)' permission is \(status.rawValue)"
                    )
                )
            }
            do {
                let content = try await resource.reader()
                return MCPJSONRPCResponse(id: request.id, result: content)
            } catch {
                return MCPJSONRPCResponse(
                    id: request.id,
                    error: MCPJSONRPCError(code: -32000, message: String(describing: error))
                )
            }

        case "prompts/list":
            let names = prompts.keys.sorted().joined(separator: ",")
            return MCPJSONRPCResponse(id: request.id, result: "[\(names)]")

        default:
            return MCPJSONRPCResponse(
                id: request.id,
                error: MCPJSONRPCError(code: -32601, message: "Method '\(request.method)' not supported")
            )
        }
    }

    public static func standardMobileServer() async -> MobileMCPServer {
        let server = MobileMCPServer()
        await server.registerTool(
            RegisteredMCPTool(
                schema: MCPToolSchema(
                    name: "calendar.create_event",
                    description: "Create an EventKit calendar event on iOS",
                    capability: .calendar,
                    properties: [
                        "title": MCPJSONSchemaProperty(type: "string", description: "Event title"),
                        "isoDate": MCPJSONSchemaProperty(type: "string", description: "ISO-8601 start time")
                    ],
                    required: ["title", "isoDate"]
                ),
                handler: { params in
                    "{\"created\":true,\"title\":\"\(params["title"] ?? "")\",\"isoDate\":\"\(params["isoDate"] ?? "")\"}"
                }
            )
        )
        await server.registerTool(
            RegisteredMCPTool(
                schema: MCPToolSchema(
                    name: "health.read_steps",
                    description: "Read today's step count from HealthKit",
                    capability: .health,
                    properties: [:],
                    required: []
                ),
                handler: { _ in
                    "{\"steps\":8420}"
                }
            )
        )
        await server.registerResource(
            RegisteredMCPResource(
                descriptor: MCPResourceDescriptor(
                    uri: "mobile://contacts/favorites",
                    name: "Favorite Contacts",
                    mimeType: "application/json",
                    capability: .contacts
                ),
                reader: {
                    "[{\"name\":\"Farooq Mulla\",\"role\":\"Mobile Lead\"}]"
                }
            )
        )
        await server.registerPrompt(
            MCPPromptTemplate(
                name: "daily_briefing",
                description: "Summarize today's calendar and top reminders",
                arguments: ["date"]
            )
        )
        return server
    }
}

public struct MobileMCPClient: Sendable {
    private let server: MobileMCPServer

    public init(server: MobileMCPServer) {
        self.server = server
    }

    public func initialize() async -> MCPJSONRPCResponse {
        await server.handle(MCPJSONRPCRequest(id: "init-1", method: "initialize"))
    }

    public func listTools() async -> MCPJSONRPCResponse {
        await server.handle(MCPJSONRPCRequest(id: "tools-1", method: "tools/list"))
    }

    public func callTool(id: String = "call-1", name: String, arguments: [String: String]) async -> MCPJSONRPCResponse {
        var params = arguments
        params["name"] = name
        return await server.handle(MCPJSONRPCRequest(id: id, method: "tools/call", params: params))
    }

    public func readResource(id: String = "res-1", uri: String) async -> MCPJSONRPCResponse {
        await server.handle(MCPJSONRPCRequest(id: id, method: "resources/read", params: ["uri": uri]))
    }
}
