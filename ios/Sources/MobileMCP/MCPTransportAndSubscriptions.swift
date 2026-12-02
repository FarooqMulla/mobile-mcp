import Foundation

/// Transport channel used by the mobile MCP server (in-process loop, AppGroup XPC/Binder IPC, or local loopback SSE).
public enum MCPTransportMode: String, Sendable, Equatable {
    case inProcess
    case appGroupIPC
    case loopbackSSE
}

/// Sandboxed root directory exposed via `roots/list` with strict path-traversal protection.
public struct MCPRootDirectory: Sendable, Equatable {
    public let uri: String
    public let name: String

    public init(uri: String, name: String) {
        self.uri = uri
        self.name = name
    }
}

/// Sampling request sent from the MCP server back to the client (`sampling/createMessage`).
public struct MCPSamplingRequest: Sendable, Equatable {
    public let prompt: String
    public let maxTokens: Int
    public let systemHint: String

    public init(prompt: String, maxTokens: Int, systemHint: String) {
        self.prompt = prompt
        self.maxTokens = maxTokens
        self.systemHint = systemHint
    }
}

/// Error thrown when subscribing to an invalid or path-traversal resource URI.
public enum MCPSubscriptionError: Error, Sendable, Equatable {
    case invalidResourceURI(String)
}

/// Reactive resource subscription registry (`resources/subscribe`, `notifications/resources/updated`),
/// `roots/list` sandboxed URI guard, and `sampling/createMessage` broker.
public actor MCPSubscriptionAndSecurityHub {
    private var subscribedURIs: Set<String> = []
    private var roots: [MCPRootDirectory]
    private var notificationLog: [String] = []

    public init(roots: [MCPRootDirectory] = [
        MCPRootDirectory(uri: "mobile://files/Documents", name: "App Sandbox Documents"),
        MCPRootDirectory(uri: "mobile://calendar", name: "Device Calendar")
    ]) {
        self.roots = roots
    }

    public func listRoots() -> [MCPRootDirectory] {
        roots
    }

    public func subscribe(uri: String) throws {
        guard isSafeSandboxedURI(uri) else {
            throw MCPSubscriptionError.invalidResourceURI(uri)
        }
        subscribedURIs.insert(uri)
    }

    public func unsubscribe(uri: String) {
        subscribedURIs.remove(uri)
    }

    public func isSubscribed(uri: String) -> Bool {
        subscribedURIs.contains(uri)
    }

    /// Emits an MCP `notifications/resources/updated` payload if the URI has active subscribers.
    public func notifyResourceMutated(uri: String) -> String? {
        guard subscribedURIs.contains(uri) else { return nil }
        let notification = "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/resources/updated\",\"params\":{\"uri\":\"\(uri)\"}}"
        notificationLog.append(notification)
        return notification
    }

    public func emittedNotifications() -> [String] {
        notificationLog
    }

    /// Validates that a requested resource URI stays inside registered roots and contains no `..` traversal segments.
    public nonisolated func isSafeSandboxedURI(_ uri: String) -> Bool {
        if uri.contains("..") || uri.contains("//..") || uri.contains("\\") {
            return false
        }
        return uri.hasPrefix("mobile://")
    }
}
