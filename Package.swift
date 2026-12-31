// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ShellForClaude",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ShellGate", targets: ["ShellGate"]),
        .library(name: "GuardCore", targets: ["GuardCore"]),
        .executable(name: "ShellForClaude", targets: ["ShellForClaude"]),
        .executable(name: "RenderDemo", targets: ["RenderDemo"])
    ],
    targets: [
        .target(name:"SocketGuard"),
        .target(name: "GateCore", dependencies:["SocketGuard"]),
        .target(name: "SwiftTerm", path:"ThirdParty/SwiftTerm"),
        .executableTarget(name: "ShellGate", dependencies: ["GateCore","GateUI","SwiftTerm"]),
        .target(name: "GateUI", dependencies: ["GateCore"]),
        .executableTarget(name: "DrawGate", dependencies: ["GateUI","GateCore"]),
        .executableTarget(name: "GateLab", dependencies: ["GateCore"], path: "Tests/LauncherLab"),
        .testTarget(name: "GateCoreTests", dependencies: ["GateCore"]),
        .target(name: "GuardCore"),
        .target(name: "ShellUI", dependencies: ["GuardCore"]),
        .executableTarget(name: "ShellForClaude", dependencies: ["GuardCore", "ShellUI"]),
        .executableTarget(name: "RenderDemo", dependencies: ["GuardCore", "ShellUI"]),
        .testTarget(name: "GuardCoreTests", dependencies: ["GuardCore"])
    ],
    swiftLanguageModes: [.v6]
)
