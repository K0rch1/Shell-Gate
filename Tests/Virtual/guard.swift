import Foundation
import Virtualization

@main struct Validate {
    @MainActor static func main() throws {
        let c = VZVirtualMachineConfiguration()
        c.socketDevices = [VZVirtioSocketDeviceConfiguration()]
        precondition(Layout.safe(c))
        let nic = VZVirtioNetworkDeviceConfiguration()
        nic.attachment = VZNATNetworkDeviceAttachment()
        c.networkDevices = [nic]
        precondition(!Layout.safe(c))
        c.networkDevices = []
        c.socketDevices = []
        precondition(!Layout.safe(c))
        c.socketDevices = [VZVirtioSocketDeviceConfiguration()]
        c.directorySharingDevices = [VZVirtioFileSystemDeviceConfiguration(tag:"fake")]
        precondition(!Layout.safe(c))
        print("PASS rejects ordinary networking, missing socket and host filesystem")
    }
}
