import AppKit
import Foundation
import GateCore
import GateUI
import SwiftUI
import SwiftTerm

@MainActor
final class CodeHost: NSObject, LocalProcessTerminalViewDelegate {
    let terminal: LocalProcessTerminalView
    let project: URL
    let executable: URL
    let purpose: CodeSession.Purpose
    var ended: ((Int32?) -> Void)?
    var running: Bool { terminal.process.running }
    init(project: URL, executable: URL, purpose: CodeSession.Purpose) {
        self.purpose = purpose
        self.project = project
        self.executable = executable
        terminal = LocalProcessTerminalView(frame: CGRect(x:0,y:0,width:922,height:570))
        super.init()
        terminal.font = .monospacedSystemFont(ofSize:14, weight:.regular)
        terminal.nativeBackgroundColor = NSColor(srgbRed:0.061,green:0.079,blue:0.108,alpha:1)
        terminal.nativeForegroundColor = NSColor(srgbRed:0.925,green:0.945,blue:0.976,alpha:1)
        terminal.optionAsMetaKey = false
        terminal.processDelegate = self
        terminal.setAccessibilityLabel("Claude Code")
    }
    func start(_ plan: CodeSession) {
        terminal.startProcess(executable:plan.program, args:plan.arguments,
            environment:plan.env.map { $0.key + "=" + $0.value },currentDirectory:project.path)
    }
    func end() {
        ended = nil
        if running { terminal.terminate() }
    }
    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func processTerminated(source: TerminalView, exitCode: Int32?) { ended?(exitCode) }
    func processFailedToStart(source: TerminalView, error: LocalProcessError) { ended?(nil) }
}

private struct CodePane: NSViewRepresentable {
    let host: CodeHost
    func makeNSView(context:Context) -> LocalProcessTerminalView {
        let view = host.terminal
        DispatchQueue.main.async { [weak view] in
            guard let view, let window = view.window else { return }
            if window.frame.width < 715 {
                let size = window.screen?.visibleFrame.size ?? NSSize(width:1150,height:820)
                window.setContentSize(NSSize(width:min(970,size.width - 38),height:min(672,size.height - 70)))
                window.center()
            }
            window.makeFirstResponder(view)
        }
        return view
    }
    func updateNSView(_ nsView: LocalProcessTerminalView, context:Context) {}
}

struct CodeWindow: View {
    @ObservedObject var model: Coordinator
    let host: CodeHost
    private var up: Bool { model.phase == .connected }
    private var waiting: Bool { model.phase == .checking }
    private var caption: String {
        if waiting { return "Проверка" }
        if !up { return "Канал закрыт" }
        return model.observedReply ? "Есть обмен" : "Сервер готов"
    }
    private var accent: SwiftUI.Color {
        if waiting { return .blue }
        if !up { return .orange }
        return model.observedReply ? .mint : .cyan
    }
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                Image(systemName:"lock.shield.fill").foregroundStyle(accent)
                    .font(.system(size:18))
                Text("Shell Gate").font(.system(size:15,weight:.semibold))
                Divider().frame(height:18)
                Button(action:model.chooseProject) {
                    Label(host.purpose == .login ? "Вход в Claude" : host.project.lastPathComponent,
                          systemImage:host.purpose == .login ? "person.crop.circle" : "folder")
                        .lineLimit(1).truncationMode(.middle).frame(maxWidth:270,alignment:.leading)
                }
                .disabled(waiting || host.purpose == .login).buttonStyle(.plain)
                .help("Выбрать папку проекта")
                Spacer(minLength:8)
                HStack(spacing:6) {
                    Circle().fill(accent).frame(width:7,height:7)
                    Text(caption).font(.system(size:12,weight:.medium))
                }.help("Ключ сервера, адрес и страна DE проверены при подключении. Внешний адрес проверяется каждые 40 секунд. Вход и подписка проверяются отдельно.")
                if host.purpose == .project {
                    Button("Войти…", action:model.login).disabled(!up)
                        .help("Войти в собственный аккаунт через официальный Claude Code")
                } else {
                    Button("Вернуться",action:model.cancelLogin)
                }
                Button(waiting ? "Отменить" : (up ? "Отключить" : "Подключить"), action:model.primary)
                    .controlSize(.regular)
                Menu {
                    Button("Открыть папку в Finder") { NSWorkspace.shared.open(host.project) }
                    Button("Сменить папку…",action:model.chooseProject).disabled(waiting)
                    Button("Как это работает",action:model.help)
                    Divider()
                    Button("Выйти",action:model.quit)
                } label: {
                    Image(systemName:"ellipsis.circle").font(.system(size:16))
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Дополнительные действия")
            }.padding(.horizontal,18).frame(height:52)
            Divider()
            if up && host.purpose == .login {
                Text("Завершите вход в браузере. После подтверждения Code откроется сам.")
                    .font(.system(size:13,weight:.medium)).frame(maxWidth:.infinity)
                    .padding(.vertical,9).background(SwiftUI.Color.blue.opacity(0.1))
            } else if !up {
                HStack(spacing:10) {
                    Image(systemName:waiting ? "arrow.triangle.2.circlepath" : "lock.fill")
                    Text(model.note).font(.system(size:13,weight:.medium)).lineLimit(2)
                    Spacer()
                }
                .foregroundStyle(accent).padding(.horizontal,18).padding(.vertical,10)
                .background(accent.opacity(0.08))
            }
            CodePane(host:host)
                .id(ObjectIdentifier(host))
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                .padding(.top,14).padding(.horizontal,16).padding(.bottom,8)
                .background(SwiftUI.Color(red:0.061,green:0.079,blue:0.108))
            Divider()
            HStack {
                Text("Claude Code").fontWeight(.medium)
                Spacer()
                Text("↑ ↓  Выбор      ↵  Подтвердить      ⌘V  Вставить")
            }.font(.system(size:12)).foregroundStyle(.secondary)
                .padding(.horizontal,18).frame(height:32)
        }
        .preferredColorScheme(.dark)
        .frame(minWidth:700,idealWidth:970,maxWidth:.infinity,minHeight:440,idealHeight:672,maxHeight:.infinity)
    }
}
