// Architecture experiment only. This file is not linked into Shell Gate.
// Validates descriptions in memory. Never instantiates or boots a virtual machine.
import Foundation
import Virtualization

let path = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
    .appendingPathComponent("check-" + UUID().uuidString + ".efi")
let store = try VZEFIVariableStore(creatingVariableStoreAt: path)

@MainActor func layout() -> VZVirtualMachineConfiguration {
    let c = VZVirtualMachineConfiguration()
    c.cpuCount = 2
    c.memorySize = 4 * 1024 * 1024 * 1024
    let boot = VZEFIBootLoader()
    boot.variableStore = store
    c.bootLoader = boot
    let display = VZVirtioGraphicsDeviceConfiguration()
    display.scanouts = [VZVirtioGraphicsScanoutConfiguration(widthInPixels: 1440, heightInPixels: 900)]
    c.graphicsDevices = [display]
    c.keyboards = [VZUSBKeyboardConfiguration()]
    c.pointingDevices = [VZUSBScreenCoordinatePointingDeviceConfiguration()]
    c.networkDevices = []
    c.socketDevices = [VZVirtioSocketDeviceConfiguration()]
    return c
}

func validForApple(_ config: VZVirtualMachineConfiguration) -> Bool {
    do { try config.validate(); return true }
    catch { print("Validation:", error.localizedDescription); return false }
}

func admitted(_ config: VZVirtualMachineConfiguration) -> Bool {
    // This checks only device layout. The socket peer and its forwarding policy
    // must be tested on the running guest before any claim about traffic.
    guard validForApple(config), config.networkDevices.isEmpty,
          config.directorySharingDevices.isEmpty,
          config.socketDevices.count == 1,
          config.socketDevices.first is VZVirtioSocketDeviceConfiguration else { return false }
    return true
}

let direct = layout()
let nic = VZVirtioNetworkDeviceConfiguration()
nic.attachment = VZNATNetworkDeviceAttachment()
direct.networkDevices = [nic]
let noChannel = layout()
noChannel.socketDevices = []
let extraShare = layout()
let fs = VZVirtioFileSystemDeviceConfiguration(tag: "test-only")
fs.share = VZMultipleDirectoryShare(directories: [:])
extraShare.directorySharingDevices = [fs]
let cases: [(String, Bool)] = [
    ("host supports virtual machines", VZVirtualMachine.isSupported),
    ("graphics and local socket accepted without a NIC", admitted(layout())),
    ("Apple control accepts an ordinary NAT layout", validForApple(direct)),
    ("Apple control accepts an omitted socket", validForApple(noChannel)),
    ("Apple control accepts an empty share device", validForApple(extraShare)),
    ("rejects a NAT attachment", !admitted(direct)),
    ("rejects absence of a communication device", !admitted(noChannel)),
    ("rejects an extra filesystem device", !admitted(extraShare))
]
for (name, ok) in cases { print(ok ? "PASS" : "FAIL", name) }
try FileManager.default.removeItem(at: path)
exit(cases.allSatisfy { $0.1 } ? 0 : 1)
