import AppKit
import SwiftUI
import GateUI
import GateCore

private struct StatusActions: View {
    @Environment(\.openWindow) private var showWindow
    @ObservedObject var model: Coordinator
    var body: some View {
        Button("Показать Shell Gate") {
            showWindow(id:"gate")
            model.show()
        }
        if model.phase == .connected || model.phase == .checking {
            Button("Отключить", action:model.disconnect)
        } else if model.paired && model.phase != .testing {
            Button("Подключить", action:model.primary)
        }
        Divider()
        Button("Выбрать папку…",action:model.chooseProject).disabled(!model.paired || model.phase == .checking)
        Button("Выйти",action:model.quit)
    }
}

private struct GateApplication: App {
    @StateObject var model = Coordinator()
    var body: some Scene {
        Window("Shell Gate", id:"gate") {
            Group {
              if let host = model.code {
                CodeWindow(model:model,host:host)
              } else {
                GateScreen(phase:model.phase,progress:model.progress,note:model.note,paired:model.paired,
                       keyCopied:model.keyCopied,tested:model.tested,primary:model.primary,copyKey:model.copyKey,
                       configure:model.configure,inspect:model.inspect,help:model.help,choose:model.chooseProject,quit:model.quit)
              }
            }
            .onAppear { model.onOpen() }
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .defaultPosition(.center)
        .commands {
            CommandGroup(replacing:.newItem) {}
            CommandGroup(replacing:.help) { Button("О программе",action:model.help) }
        }
        MenuBarExtra("Shell Gate",systemImage:model.phase == .connected ? "checkmark.shield.fill" : "lock.shield") {
            StatusActions(model:model)
        }
    }
}

let arguments = CommandLine.arguments
if arguments.count == 2, arguments[1] == "--watch-transport" { exit(GuardProcess.run()) }
if arguments.count == 3, arguments[1] == "--probe", let port = UInt16(arguments[2]) {
    exit(PortGuard.probe(port:port) ? 0 : 1)
}
if arguments.count == 2, arguments[1] == "--check-mac" {
    do {
        let install = try Install.load()
        let channel = try Channel()
        guard install.verify(channel.bridge) else { throw GateError.isolation }
        print("OS process isolation confirmed")
        exit(0)
    } catch { print(error.localizedDescription); exit(1) }
}
if arguments.count == 2, arguments[1] == "--check-connection" {
    do {
        let install = try Install.load()
        let channel = try Channel()
        guard install.verify(channel.bridge) else { throw GateError.isolation }
        print("PASS isolation")
        guard install.validateClient() else { throw GateError.client }
        print("PASS Code signature")
        let pairing = Pairing(directory: FileManager.default.urls(for:.applicationSupportDirectory, in:.userDomainMask)[0]
            .appendingPathComponent("ShellGate",isDirectory:true))
        let conf = try pairing.load()
        for round in 1...2 {
            let id = channel.begin()
            defer { channel.revoke() }
            try channel.attach(id,profile:conf,key:pairing.key) { _ in }
            try channel.checkHTTPS(id,policy:install.rules)
            guard !channel.available else { throw GateError.isolation }
            try channel.authorize(id,proof:[.isolated,.pinned,.verified,.client])
            guard channel.available, channel.revoke(id), !channel.available else { throw GateError.lost }
            do {
                try channel.checkHTTPS(id,policy:install.rules)
                throw GateError.isolation
            } catch GateError.lost {}
            print("PASS round \(round) HTTPS + revoke")
        }
    } catch { print(error.localizedDescription); exit(1) }
    exit(0)
}
if arguments.dropFirst().contains(where: { $0.hasPrefix("--") }) { exit(64) }
GateApplication.main()
