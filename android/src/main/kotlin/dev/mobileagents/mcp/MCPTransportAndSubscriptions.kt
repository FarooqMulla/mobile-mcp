package dev.mobileagents.mcp

enum class MCPTransportMode {
    IN_PROCESS,
    APP_GROUP_IPC,
    LOOPBACK_SSE
}

data class MCPRootDirectory(
    val uri: String,
    val name: String
)

data class MCPSamplingRequest(
    val prompt: String,
    val maxTokens: Int,
    val systemHint: String
)

/**
 * Reactive resource subscription registry (`resources/subscribe`, `notifications/resources/updated`),
 * `roots/list` sandboxed URI guard, and `sampling/createMessage` broker.
 */
class MCPSubscriptionAndSecurityHub(
    private val roots: List<MCPRootDirectory> = listOf(
        MCPRootDirectory("mobile://files/Documents", "App Sandbox Documents"),
        MCPRootDirectory("mobile://calendar", "Device Calendar")
    )
) {
    private val subscribedURIs = mutableSetOf<String>()
    private val notificationLog = mutableListOf<String>()

    fun listRoots(): List<MCPRootDirectory> = roots

    fun subscribe(uri: String) {
        if (!isSafeSandboxedURI(uri)) {
            throw IllegalArgumentException("Path traversal or untrusted root rejected: $uri")
        }
        subscribedURIs.add(uri)
    }

    fun unsubscribe(uri: String) {
        subscribedURIs.remove(uri)
    }

    fun isSubscribed(uri: String): Boolean = subscribedURIs.contains(uri)

    fun notifyResourceMutated(uri: String): String? {
        if (!subscribedURIs.contains(uri)) return null
        val notification = """{"jsonrpc":"2.0","method":"notifications/resources/updated","params":{"uri":"$uri"}}"""
        notificationLog.add(notification)
        return notification
    }

    fun emittedNotifications(): List<String> = notificationLog.toList()

    fun isSafeSandboxedURI(uri: String): Boolean {
        if (uri.contains("..") || uri.contains("//..") || uri.contains("\\")) {
            return false
        }
        return uri.startsWith("mobile://")
    }
}
