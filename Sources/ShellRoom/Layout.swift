import Foundation
import Virtualization
import CryptoKit

enum RoomError: Error, LocalizedError {
    case badImage, blocked, installation, offline, busy
    var errorDescription:String? {
        switch self {
        case .badImage: return "Проверка файлов не пройдена. Верните исходную сборку."
        case .blocked: return "Не удалось подтвердить изоляцию. Запуск остановлен."
        case .installation: return "Не удалось подготовить рабочую среду. Проверьте свободное место и повторите запуск."
        case .offline: return "Соединение закрыто."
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
enum Layout {
    static func safe(_ c:VZVirtualMachineConfiguration) -> Bool {
        if #available(macOS 15, *), !c.usbControllers.isEmpty {return false}
        return c.networkDevices.isEmpty && c.socketDevices.count == 1 &&
        c.socketDevices[0] is VZVirtioSocketDeviceConfiguration &&
        c.directorySharingDevices.isEmpty && c.audioDevices.isEmpty
    }
    static func make(_ dir:URL,_ seed:URL,output:FileHandle?,memory:UInt64=4) throws -> VZVirtualMachineConfiguration {
        let c=VZVirtualMachineConfiguration()
        c.cpuCount=2
        c.memorySize=memory * 1024 * 1024 * 1024
        let loader=VZEFIBootLoader()
        let nv=dir.appendingPathComponent("boot.efi")
        if FileManager.default.fileExists(atPath:nv.path) { loader.variableStore=VZEFIVariableStore(url:nv) }
        else {loader.variableStore=try VZEFIVariableStore(creatingVariableStoreAt:nv)}
        c.bootLoader=loader
        c.entropyDevices=[VZVirtioEntropyDeviceConfiguration()]
        c.memoryBalloonDevices=[VZVirtioTraditionalMemoryBalloonDeviceConfiguration()]
        c.networkDevices=[]
        c.socketDevices=[VZVirtioSocketDeviceConfiguration()]
        let screen=VZVirtioGraphicsDeviceConfiguration()
        screen.scanouts=[VZVirtioGraphicsScanoutConfiguration(widthInPixels:1440,heightInPixels:900)]
        c.graphicsDevices=[screen]
        c.keyboards=[VZUSBKeyboardConfiguration()]
        c.pointingDevices=[VZUSBScreenCoordinatePointingDeviceConfiguration()]
        let disk=try VZDiskImageStorageDeviceAttachment(url:dir.appendingPathComponent("disk.raw"),readOnly:false)
        let media=try VZDiskImageStorageDeviceAttachment(url:seed,readOnly:true)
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
