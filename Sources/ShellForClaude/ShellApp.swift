import AppKit
import GuardCore
import ShellUI
import SwiftUI

@main struct ShellApp: App {
    @NSApplicationDelegateAdaptor(ClosingDelegate.self) private var delegate
    @StateObject private var session = DemoController()

    var body: some Scene {
        Window("Shell for Claude", id: "demo") {
            ZStack {
                if let example = session.example {
                    ReplyPanel(example: example, phase: session.phase,
                               onDraft: session.editDraft, back: session.dismissExample) { action in
                        switch action {
                        case .check: session.start()
                        case .newRequest: session.requestExample()
                        case .done: session.dismissExample()
                        case .wait: break
                        }
                    }
                } else {
                    Panel(state: ScreenState(phase: session.phase, completed: session.completed,
                                             roundTrips: session.roundTrips, reportsPaused: session.reportsPaused),
                          action: session.performAction, simulate: session.inject, pause: session.suspendReports,
                          beginExample: session.beginExample)
                }
            }
                .onAppear { if session.phase == .ready { session.start() } }
                .onDisappear { session.stop() }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in
                    session.interrupt(.sleep)
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
                    session.interrupt(.sleep)
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    session.stop()
                }
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .defaultPosition(.center)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .help) {
                Button("О локальном тесте") {
                    let alert = NSAlert()
                    alert.messageText = "Демонстрация на этом Mac"
                    alert.informativeText = "Условия подключения смоделированы. Программа передаёт тестовые данные внутри Mac. Она не подключает VPN, не открывает Claude и не ограничивает доступ других программ к интернету.\n\nВыберите «Сценарии» → «Обрыв во время ответа». После обрыва проверьте связь и попробуйте отдельный новый запрос. Черновик хранится лишь до выхода из примера."
                    alert.addButton(withTitle: "Понятно")
                    alert.runModal()
                }
            }
        }
    }
}

final class ClosingDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
