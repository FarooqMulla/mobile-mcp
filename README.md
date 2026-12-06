# MobileMCP (`mobile-mcp`)

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE) ![Swift 6](https://img.shields.io/badge/Swift-6-orange.svg) ![Kotlin 2.0](https://img.shields.io/badge/Kotlin-2.0-purple.svg) ![Platforms](https://img.shields.io/badge/platforms-iOS%20%7C%20Android-lightgrey.svg)

> **In-Process Model Context Protocol (MCP) Server & Client SDK for iOS (Swift 6) & Android (Kotlin):**  
> Brings the JSON-RPC 2.0 MCP specification (`initialize`, `tools/list`, `tools/call`, `resources/list`, `resources/read`, `resources/subscribe`, `prompts/list`, `roots/list`) to mobile apps with zero subprocesses, drop-in native capability adapters (`EventKit`/`CalendarContract`, `Contacts`, `HealthKit`/`Health Connect`, `CoreLocation`, `Clipboard`), OS permission preflight gates, and sandboxed URI path-traversal protection.

> **Status: reference implementation (v0.1.0).** The core logic is plain Swift (Foundation) and plain Kotlin (JVM) with unit tests. Platform integrations such as EventKit / CalendarContract, Contacts, HealthKit / Health Connect, CoreLocation and the clipboard are modeled as types and simulated in the tests; your app connects them to the real system APIs.
>
> **Free and open source:** released under the [MIT License](LICENSE), so you can use it in personal and commercial apps.

---

## Why Mobile Needs Its Own MCP SDK

Official Model Context Protocol (MCP) SDKs target desktop and server environments (`stdio` child processes, Node/Python runtimes). On **iOS** and **Android**, apps cannot spawn arbitrary `stdio` subprocesses due to sandbox rules, and every device resource is guarded by dynamic runtime OS permissions (`EKEventStore.authorizationStatus`, `CNContactStore`, `HealthKit` / Android `Health Connect`, `ActivityCompat.checkSelfPermission`).

`MobileMCP` brings the full JSON-RPC 2.0 MCP specification (`initialize`, `tools/list`, `tools/call`, `resources/list`, `resources/read`, `prompts/list`) into an **in-process, zero-subprocess** Swift & Kotlin library:

1. **In-Process JSON-RPC 2.0 Transport:** Zero IPC/socket overhead when bridging an in-app agent runtime (`OnDeviceReActAgent` or `HybridCloudDeviceCoordinator`) to local mobile tools and resources.
2. **OS Capability Permission Preflight:** Every tool and resource declares its `MCPSystemCapability` (`calendar`, `reminders`, `contacts`, `health`, `location`, `clipboard`). Before executing a handler, `MobileMCPServer` verifies whether the OS permission is `.authorized`, returning a structured MCP error (`-32001`) if permission is `.denied` or `.notDetermined`.
3. **Strict JSON Schema Validation:** Validates required tool parameters before invoking native iOS/Android APIs (`-32602` Invalid Params).

---

## How & Why This Is Useful for Mobile (iOS & Android)

| Mobile Constraint / Challenge | Why Desktop/Server MCP SDKs Fail on Mobile | How `mobile-mcp` Solves It on iOS & Android |
| :--- | :--- | :--- |
| **No `stdio` Child Processes Allowed** | Standard Python/Node MCP servers spawn child processes over `stdin`/`stdout`, which is forbidden by the iOS App Sandbox and Android SELinux policy. | Runs 100% **in-process**, over **AppGroup IPC / Android Binder**, or **loopback SSE** (`MCPTransportMode`) with zero subprocesses. |
| **Dynamic Runtime OS Permissions** | Desktop tools assume filesystem/API access is static; on mobile, `HealthKit`, `EventKit`, `Contacts`, and `CoreLocation` can be revoked by the user in Settings at any second. | Performs automatic **OS Capability Permission Preflight** on every `tools/call` and `resources/read`, returning standard JSON-RPC `-32001` when permission is `.denied` or `.notDetermined`. |
| **App Sandbox Path-Traversal Attacks** | Prompt injection could trick an agent into requesting `mobile://files/../../Library/Keychains` or outside the app container. | `MCPSubscriptionAndSecurityHub.isSafeSandboxedURI()` enforces `roots/list` sandboxed boundaries and blocks `..` or backslash traversal before touching disk. |
| **Stale Mobile Context (Calendar/Location Changes)** | Polling device APIs wastes battery. | Supports reactive MCP `resources/subscribe` and emits `notifications/resources/updated` JSON-RPC frames only when underlying mobile data changes. |

### Real-World Mobile Use Cases
- **Plug-and-Play Native Capabilities for Any Agent:** Expose `calendar.create_event`, `health.read_steps`, `mobile://contacts/favorites`, and `daily_briefing` prompts through a single standard MCP interface consumable by both local SLMs and cloud orchestrators.
- **Cross-Extension Sharing on Mobile:** Share an MCP server across a main iOS app and a Siri `AppIntent` / Widget extension via `.appGroupIPC`.

---

## 1. End-to-End Flow Diagram

```mermaid
%%{init: {'flowchart': {'curve': 'basis', 'nodeSpacing': 38, 'rankSpacing': 46}, 'theme': 'base', 'themeVariables': {'fontFamily': 'system-ui, -apple-system, sans-serif', 'lineColor': '#64748b'}}}%%
flowchart TD
    classDef entry fill:#0f172a,stroke:#38bdf8,stroke-width:2.5px,color:#f8fafc,rx:20,ry:20;
    classDef process fill:#1e293b,stroke:#818cf8,stroke-width:2px,color:#f8fafc,rx:14,ry:14;
    classDef guard fill:#1e1b4b,stroke:#f59e0b,stroke-width:2px,color:#fef3c7,rx:14,ry:14;
    classDef error fill:#3f1d2e,stroke:#f43f5e,stroke-width:2px,color:#ffe4e6,rx:14,ry:14;
    classDef success fill:#064e3b,stroke:#10b981,stroke-width:2.5px,color:#ecfdf5,rx:20,ry:20;

    Agent(["🤖 MobileMCPClient<br/>(In-App Agent or Hybrid Bridge)"]):::entry ==>|"JSON-RPC 2.0 Envelope<br/>(inProcess • appGroupIPC • loopbackSSE)"| Router("🔀 MobileMCPServer.handle()"):::process

    Router ==> Method{"MCP Method?"}:::guard
    Method ==>|"initialize"| Init("🪪 Return Server Name & Protocol<br/>(2025-03-26)"):::process
    Method ==>|"tools/list • resources/list • prompts/list"| Catalog("📚 Return Sorted Schemas & URIs"):::process

    Method ==>|"tools/call"| ToolLookup{"Tool Registered &<br/>Required Args Present?"}:::guard
    ToolLookup -.->|"Missing Tool (-32601)<br/>or Missing Arg (-32602)"| ErrResp(["🛑 Return JSON-RPC Error Envelope"]):::error
    ToolLookup ==>|"Valid Schema"| PermCheck{"🔐 OS Capability Permission<br/>== .authorized?"}:::guard

    Method ==>|"resources/read"| ResLookup{"Resource Registered?"}:::guard
    ResLookup -.->|"Not Found (-32601)"| ErrResp
    ResLookup ==>|"Found"| PermCheck

    PermCheck -.->|"Denied / NotDetermined"| PermErr(["🛑 Return -32001 Permission Error<br/>(Prompt Native OS Permission Sheet)"]):::error
    PermCheck ==>|"Authorized"| NativeAPI("📱 Invoke Native Mobile Adapter<br/>iOS: EventKit / HealthKit / Contacts / CoreLocation<br/>Android: CalendarContract / Health Connect / Contacts"):::process
    NativeAPI ==> OkResp(["✅ Return JSON-RPC 2.0 Result Envelope"]):::success

    subgraph SubscriptionsAndSandbox["🛡️ MCPSubscriptionAndSecurityHub (Sandbox Guard & Reactive Push)"]
        SubReq(["🔔 resources/subscribe(uri)"]):::entry ==> SandboxCheck{"isSafeSandboxedURI?<br/>(No '..' Traversal • Valid mobile:// Root)"}:::guard
        SandboxCheck -.->|"Unsafe URI"| RejectTraversal(["🛑 Reject Path Traversal"]):::error
        SandboxCheck ==>|"Safe Sandbox URI"| ActiveSub("📌 Register Active Subscriber"):::process
        OSChange(["⚡ Native EventKit / Contacts Change"]):::entry ==> ActiveSub
        ActiveSub ==> PushNotif(["📢 Emit notifications/resources/updated"]):::success
    end
```

---

## 2. Chronological Sequence Diagram

```mermaid
sequenceDiagram
    autonumber
    participant Agent as MobileMCPClient (In-App Agent)
    participant Server as MobileMCPServer
    participant Hub as MCPSubscriptionAndSecurityHub
    participant OS as iOS / Android Permission & Native APIs

    Agent->>Server: JSON-RPC initialize(id="init-1")
    Server-->>Agent: {"serverName":"MobileMCP-iOS","protocolVersion":"2025-03-26"}

    Agent->>Hub: subscribe(uri="mobile://calendar/today")
    Hub->>Hub: isSafeSandboxedURI("mobile://calendar/today") -> true
    Hub-->>Agent: Subscription Active

    Agent->>Hub: subscribe(uri="mobile://files/../../etc/passwd")
    Hub-->>Agent: Throws invalidResourceURI (Path Traversal Blocked!)

    Agent->>Server: tools/call(name="health.read_steps", args={})
    Server->>OS: Check MCPSystemCapability.health permission
    OS-->>Server: .denied
    Server-->>Agent: JSON-RPC Error (-32001: "Capability 'ios.healthkit' permission is denied")

    Note over Agent,OS: User grants HealthKit / Health Connect access in UI
    OS->>Server: setPermission(.authorized, for: .health)
    Agent->>Server: tools/call(name="health.read_steps", args={})
    Server->>OS: Query HealthKit / Health Connect step count
    OS-->>Server: {"steps":8420}
    Server-->>Agent: JSON-RPC Result {"steps":8420}

    OS->>Hub: Calendar Event Mutated on Device
    Hub-->>Agent: {"jsonrpc":"2.0","method":"notifications/resources/updated","params":{"uri":"mobile://calendar/today"}}
```

---

## 3. Video Walkthrough & Visualization Explanation

![MobileMCP Animated Walkthrough](assets/walkthrough.gif)

> 🎬 **Full HD Video Format:** [▶️ Watch / Download `assets/walkthrough.mp4` (1280×720 H.264 Video)](assets/walkthrough.mp4)

### Stage-by-Stage Video Walkthrough
1. **Stage 1 — In-Process Handshake (`initialize`):** Connects `MobileMCPClient` to `MobileMCPServer` in-process (or via `appGroupIPC`) without spawning forbidden `stdio` child processes on iOS or Android.
2. **Stage 2 — Sandbox Root & Path-Traversal Guard (`MCPSubscriptionAndSecurityHub`):** Allows `mobile://calendar/today` while blocking `mobile://files/../../etc/passwd` before touching the mobile filesystem.
3. **Stage 3 — OS Capability Permission Preflight (`MCPSystemCapability`):** Checks whether `HealthKit` / `Health Connect` is `.authorized`; returns standard JSON-RPC `-32001` when denied and succeeds immediately once permission is granted.
4. **Stage 4 — Schema Validation & Native Adapter Dispatch:** Verifies required parameters (`title`, `isoDate`) and executes native iOS `EventKit`/`Contacts` and Android `CalendarContract`/`ContactsContract` adapters.
5. **Stage 5 — Reactive Resource Change Push (`notifications/resources/updated`):** Pushes real-time JSON-RPC change notifications to subscribed agents whenever on-device calendar or contact data changes, eliminating battery-draining polling.

---

## Repository Structure

```text
mobile-mcp/
├── README.md
├── Package.swift                                    # Swift Package Manager manifest (sources live in ios/)
├── .gitignore
├── validate.sh                                   # Runs both iOS & Android test suites
├── ios/
│   ├── Package.swift                             # Swift 6.0 Package (iOS 17+ / macOS 14+)
│   ├── Sources/MobileMCP/
│   │   ├── MobileMCP.swift                       # Core JSON-RPC 2.0 MCP Server & Client + Permission Preflight
│   │   └── MCPTransportAndSubscriptions.swift    # Reactive Resource Subscriptions, Roots Sandbox Guard, Sampling
│   └── Tests/MobileMCPTests/
│       └── MobileMCPTests.swift                  # Swift Testing (@Test) suite
└── android/
    ├── settings.gradle.kts
    ├── build.gradle.kts                          # Kotlin 2.0.21 + JUnit 5
    ├── gradlew
    ├── src/main/kotlin/dev/mobileagents/mcp/
    │   ├── MobileMCP.kt                          # Core JSON-RPC 2.0 MCP Server & Client + Permission Preflight
    │   └── MCPTransportAndSubscriptions.kt       # Reactive Resource Subscriptions, Roots Sandbox Guard, Sampling
    └── src/test/kotlin/dev/mobileagents/mcp/
        └── MobileMCPTest.kt                      # Kotlin unit test suite
```

---

## Installation

### iOS (Swift Package Manager)

In Xcode, choose **File > Add Package Dependencies** and enter `https://github.com/FarooqMulla/mobile-mcp.git`, or add it to `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/FarooqMulla/mobile-mcp.git", branch: "main")
],
targets: [
    .target(name: "YourApp", dependencies: [
        .product(name: "MobileMCP", package: "mobile-mcp")
    ])
]
```

### Android (Gradle)

The Kotlin module is a plain JVM library, so any Android or Kotlin project can use it. Until it is published to a Maven repository, clone this repo next to your project and include it as a composite build:

```kotlin
// settings.gradle.kts
includeBuild("../mobile-mcp/android")

// app/build.gradle.kts
dependencies {
    implementation("dev.mobileagents:mobile-mcp:0.1.0")
}
```

---

## Quick Start

### iOS (Swift)

```swift
import MobileMCP

let server = await MobileMCPServer.standardMobileServer()
let client = MobileMCPClient(server: server)

let initResponse = await client.initialize()
let callResponse = await client.callTool(
    name: "calendar.create_event",
    arguments: ["title": "Sprint Demo", "isoDate": "2026-12-02T17:00:00Z"]
)
print(callResponse.result ?? "")
// {"created":true,"title":"Sprint Demo","isoDate":"2026-12-02T17:00:00Z"}
```

### Android (Kotlin)

```kotlin
import dev.mobileagents.mcp.*

val server = MobileMCPServer.standardMobileServer()
val client = MobileMCPClient(server)

val initResponse = client.initialize()
val callResponse = client.callTool(
    name = "calendar.create_event",
    arguments = mapOf("title" to "Sprint Demo", "isoDate" to "2026-12-02T17:00:00Z")
)
println(callResponse.result)
```

---

## Validation

Run the unified validation script from the repository root:

```bash
./validate.sh
```

- **iOS:** `cd ios && xcrun swift test`
- **Android:** `cd android && ./gradlew test`

---

## License

This project is free and open source under the [MIT License](LICENSE). You may use, copy, modify, merge, publish, distribute, sublicense and sell copies of the software, including in commercial apps, as long as the copyright notice and license text are kept. The software is provided "as is", without warranty of any kind.

## Contributing

Issues and pull requests are welcome. Please run `./validate.sh` before opening a pull request so both the Swift and Kotlin test suites pass.
