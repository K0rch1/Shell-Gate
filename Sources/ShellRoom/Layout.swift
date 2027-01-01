import Foundation
import Virtualization
import CryptoKit

enum RoomError: Error, LocalizedError {
    case badImage, blocked, installation, offline, busy, filesystem
    var errorDescription:String? {
        switch self {
        case .badImage: return "Проверка файлов не пройдена. Верните исходную сборку."
        case .blocked: return "Не удалось подтвердить изоляцию. Запуск остановлен."
        case .installation: return "Не удалось подготовить рабочую среду. Проверьте свободное место и повторите запуск."
        case .offline: return "Соединение закрыто."
        case .filesystem: return "После ошибки Linux диск оставлен для проверки."
        case .busy: return "Этот диск уже используется. Закройте другое окно Shell Gate VM."
        }
    }
}
enum Asset {
    static func valid(_ url:URL,_ expected:String) -> Bool {
        guard let file=try? FileHandle(forReadingFrom:url) else { return false }
        defer {try? file.close()}
        var digest=SHA256()
        do {
            while let b=try file.read(upToCount:1024*1024),!b.isEmpty { digest.update(data:b) }
        } catch {return false}
        return digest.finalize().map{String(format:"%02x",$0)}.joined()==expected
    }
}
struct LinuxFiles {
    let kernel:URL
    let initrd:URL
    private init(kernel:URL,initrd:URL){self.kernel=kernel;self.initrd=initrd}
    static func checked(_ directory:URL)throws ->LinuxFiles {
        let k=directory.appendingPathComponent("linux")
        let i=directory.appendingPathComponent("initrd")
        guard Asset.valid(k,"fa845c158b0004c949c9331107059e50ee3869ab0eabc7007e9daab1f6c6a395"),
              Asset.valid(i,"7a96c75f65a4aea99fa8d1be88bfe9c94ae814dd5cd78e9686345e87d15a372c") else {throw RoomError.badImage}
        return LinuxFiles(kernel:k,initrd:i)
    }
}

enum Layout {
    static func safe(_ c:VZVirtualMachineConfiguration) -> Bool {
        if #available(macOS 15, *), !c.usbControllers.isEmpty {return false}
        return c.networkDevices.isEmpty && c.socketDevices.count == 1 &&
        c.socketDevices[0] is VZVirtioSocketDeviceConfiguration &&
        c.directorySharingDevices.isEmpty && c.audioDevices.isEmpty
    }
    static func make(_ dir:URL,_ seed:URL,output:FileHandle?,memory:UInt64=4,linux:LinuxFiles?=nil) throws -> VZVirtualMachineConfiguration {
        let c=VZVirtualMachineConfiguration()
        c.cpuCount=2
        c.memorySize=memory * 1024 * 1024 * 1024
        if let linux {
            // Debian has no NIC. Skip only the guest's wait for one, for this boot.
            let loader=VZLinuxBootLoader(kernelURL:linux.kernel)
            loader.initialRamdiskURL=linux.initrd
            loader.commandLine="root=/dev/vda1 ro rootwait console=hvc0 console=tty0 loglevel=7 systemd.show_status=yes systemd.mask=systemd-networkd-wait-online.service"
            c.bootLoader=loader
        } else {
            let loader=VZEFIBootLoader()
            let nv=dir.appendingPathComponent("boot.efi")
            if FileManager.default.fileExists(atPath:nv.path) { loader.variableStore=VZEFIVariableStore(url:nv) }
            else {loader.variableStore=try VZEFIVariableStore(creatingVariableStoreAt:nv)}
            c.bootLoader=loader
        }
        c.entropyDevices=[VZVirtioEntropyDeviceConfiguration()]
        c.memoryBalloonDevices=[VZVirtioTraditionalMemoryBalloonDeviceConfiguration()]
        c.networkDevices=[]
        c.socketDevices=[VZVirtioSocketDeviceConfiguration()]
        let screen=VZVirtioGraphicsDeviceConfiguration()
        screen.scanouts=[VZVirtioGraphicsScanoutConfiguration(widthInPixels:1440,heightInPixels:900)]
        c.graphicsDevices=[screen]
        c.keyboards=[VZUSBKeyboardConfiguration()]
        c.pointingDevices=[VZUSBScreenCoordinatePointingDeviceConfiguration()]
        // Keep host caching explicit on Apple Silicon. Never weaken flush semantics.
        let disk=try VZDiskImageStorageDeviceAttachment(url:dir.appendingPathComponent("disk.raw"),readOnly:false,
                                                        cachingMode:.cached,synchronizationMode:.full)
        let media=try VZDiskImageStorageDeviceAttachment(url:seed,readOnly:true,
                                                         cachingMode:.cached,synchronizationMode:.full)
        c.storageDevices=[VZVirtioBlockDeviceConfiguration(attachment:disk),VZVirtioBlockDeviceConfiguration(attachment:media)]
        if let output {
            guard output.fileDescriptor >= 0 else {throw RoomError.installation}
            let tty=VZVirtioConsoleDeviceSerialPortConfiguration()
            tty.attachment=VZFileHandleSerialPortAttachment(fileHandleForReading:nil,fileHandleForWriting:output)
            c.serialPorts=[tty]
        }
        try c.validate()
        guard safe(c) else { throw RoomError.blocked }
        return c
    }
}
