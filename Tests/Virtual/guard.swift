import Foundation
import Virtualization

@main struct Validate {
    @MainActor static func main() throws {
        let fm=FileManager.default
        let dir=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? fm.removeItem(at:dir)}
        let seed=dir.appendingPathComponent("seed.iso")
        for url in [dir.appendingPathComponent("disk.raw"),seed] {
            try Data(repeating:0,count:4*1024*1024).write(to:url)
        }
        let vm=try Layout.make(dir,seed,output:nil)
        let disks=vm.storageDevices.compactMap { ($0 as? VZVirtioBlockDeviceConfiguration)?.attachment as? VZDiskImageStorageDeviceAttachment }
        precondition(disks.count==2 && !disks[0].isReadOnly && disks[1].isReadOnly)
        for d in disks {print("disk cache",d.cachingMode.rawValue,"sync",d.synchronizationMode.rawValue,"read-only",d.isReadOnly)}
        guard disks.allSatisfy({$0.cachingMode == .cached && $0.synchronizationMode == .full}) else {
            print("FAIL expected cached and full for both attachments")
            try fm.removeItem(at:dir)
            exit(2)
        }
        print("PASS cached and full, system writable and installer read-only")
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
