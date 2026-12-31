import SwiftUI
import GateCore

public enum ViewPhase: Equatable, Sendable {
    case setup, testing, checking, connected, off, problem
}

public struct GateScreen: View {
    @Environment(\.colorScheme) private var theme
    public let phase: ViewPhase
    public let progress: Int
    public let note: String
    public let paired: Bool
    public let keyCopied: Bool
    public let tested: Bool
    public let preview: Bool
    private let primary: () -> Void
    private let copyKey: () -> Void
    private let configure: () -> Void
    private let inspect: () -> Void
    private let help: () -> Void
    private let choose: () -> Void
    private let quit: () -> Void
    public init(phase: ViewPhase, progress: Int = 0, note: String = "", paired: Bool = false,
                keyCopied: Bool = false, tested: Bool = false, preview: Bool = false,
                primary: @escaping () -> Void = {}, copyKey: @escaping () -> Void = {},
                configure: @escaping () -> Void = {}, inspect: @escaping () -> Void = {},
                help: @escaping () -> Void = {}, choose: @escaping () -> Void = {}, quit: @escaping () -> Void = {}) {
        self.phase = phase
        self.progress = progress
        self.note = note
        self.paired = paired
        self.keyCopied = keyCopied
        self.tested = tested
        self.preview = preview
        self.primary = primary
        self.copyKey = copyKey
        self.configure = configure
        self.inspect = inspect
        self.help = help
        self.choose = choose
        self.quit = quit
    }

    private var dark: Bool { theme == .dark }
    private var fg: Color { dark ? Color(white: 0.966) : Color(red: 0.075, green: 0.13, blue: 0.17) }
    private var bg: Color { dark ? Color(red: 0.074, green: 0.099, blue: 0.126) : Color(red: 0.972, green: 0.977, blue: 0.985) }
    private var jade: Color { dark ? .mint : Color(red: 0.018, green: 0.50, blue: 0.39) }
    private var tone: Color {
        switch phase {
        case .connected: return jade
        case .problem: return dark ? .orange : Color(red: 0.79, green: 0.24, blue: 0.15)
        case .off: return fg.opacity(0.7)
        default: return dark ? Color(red: 0.48, green: 0.7, blue: 1) : Color(red: 0.16, green: 0.35, blue: 0.75)
        }
    }
    private var setup: Bool { phase == .setup }
    private var busy: Bool { phase == .checking || phase == .testing }
    private var texts: (String,String,String) {
        switch phase {
        case .setup:
            let label = ClientPolicy.pairAction(hasKey:keyCopied) == .copy
                ? "Скопировать открытый ключ" : "Выбрать файл подключения"
            return ("key.fill", "Первый запуск", label)
        case .testing: return ("macbook", "Проверяем Mac", "Идёт проверка")
        case .checking: return ("arrow.triangle.2.circlepath", "Подключение", "Отменить")
        case .connected: return ("checkmark.shield.fill", "Канал открыт", "Отключить")
        case .off: return ("lock.fill", "Канал закрыт", "Подключить")
        case .problem: return ("exclamationmark.shield.fill", "Запуск приостановлен", paired ? "Проверить снова" : "К настройке")
        }
    }
    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "lock.shield.fill").foregroundStyle(tone)
                Text("Shell Gate").font(.system(size: 15, weight: .semibold))
                Spacer()
                if preview { menuIcon }
                else {
                    Menu {
                        if paired { Button("Выбрать папку…",action:choose).disabled(busy) }
                        Button("Настроить подключение", action: configure).disabled(busy || phase == .connected)
                        Button("Проверить этот Mac", action: inspect).disabled(busy || phase == .connected)
                        Button("Как это работает", action: help)
                        Divider()
                        Button("Выйти", action: quit)
                    } label: { menuIcon }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel("Дополнительные действия")
                }
            }
            .frame(height: 26)
            Spacer(minLength: 12)
            ZStack {
                Circle().stroke(tone.opacity(0.14), lineWidth: 1).frame(width: 100, height: 100)
                Circle().fill(tone.opacity(0.09)).frame(width: 82, height: 82)
                Image(systemName: texts.0).font(.system(size: 34, weight: .semibold)).foregroundStyle(tone)
            }.frame(height: 102).accessibilityHidden(true)
            Text(texts.1).font(.system(size: 24, weight: .bold, design: .rounded))
                .padding(.top, 14)
            Text(note).font(.system(size: 13.5)).foregroundStyle(fg.opacity(0.74)).multilineTextAlignment(.center)
                .frame(height: 53, alignment: .top).padding(.top, 7)
            Spacer(minLength: 10)
            VStack(spacing: 0) {
                if setup {
                    row("macbook","Изоляция на этом Mac", done: tested, pending: false)
                    line
                    if keyCopied {
                        Button(action: copyKey) {
                            row("key","Скопировать ключ ещё раз",done:true,pending:false,clickable:true)
                        }.buttonStyle(.plain)
                    } else {
                        row("key","Открытый ключ",done:false,pending:false)
                    }
                    line
                    row("doc.text","Файл подключения",done: paired,pending:false)
                } else {
                    let rows = [("macbook","Изоляция на Mac"), ("lock","Ключ сервера"), ("arrow.left.arrow.right","Выход в Германии"), ("macwindow","Claude Code")]
                    ForEach(rows.indices, id: \.self) { index in
                        if index > 0 { line }
                        row(rows[index].0,rows[index].1,done:index < progress, pending:busy && index == progress)
                    }
                }
            }
            .padding(.horizontal,14).padding(.vertical,5)
            .background(dark ? .white.opacity(0.055) : .white, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(fg.opacity(0.09),lineWidth: 1))
            Spacer(minLength: 14)
            Button(action: primary) {
                Text(texts.2).font(.system(size: 14,weight:.semibold))
                    .frame(maxWidth:.infinity,minHeight:43)
                    .contentShape(Rectangle())
            }
            .buttonStyle(GateButton(background:fg, foreground:bg))
            .disabled(phase == .testing)
            Text(setup ? "Только для поддерживаемых регионов" : "Действует только при запуске из Shell Gate")
                .font(.system(size: 11.5)).foregroundStyle(fg.opacity(0.7)).padding(.top,12)
        }
        .padding(.horizontal,24).padding(.top,12).padding(.bottom,20)
        .frame(width:398, height:525)
        .foregroundStyle(fg)
        .background(bg.ignoresSafeArea())
    }

    private var menuIcon: some View {
        Image(systemName:"ellipsis.circle").font(.system(size:17)).foregroundStyle(fg.opacity(0.65))
    }
    private var line: some View {
        Rectangle().fill(fg.opacity(0.07)).frame(height:1).padding(.leading,31)
    }
    private func row(_ symbol: String, _ title: String, done: Bool, pending: Bool, clickable: Bool = false) -> some View {
        HStack(spacing:10) {
            Image(systemName:symbol).font(.system(size:14)).frame(width:20).foregroundStyle(fg.opacity(0.68))
            Text(title).font(.system(size:13.5,weight:.medium)).foregroundStyle(clickable ? tone : fg)
            Spacer()
            if pending { ProgressView().controlSize(.small) }
            else if done { Image(systemName:"checkmark.circle.fill").foregroundStyle(jade) }
            else if clickable { Image(systemName:"doc.on.doc").foregroundStyle(tone) }
            else { Circle().stroke(fg.opacity(0.21),lineWidth:1.4).frame(width:13,height:13) }
        }
        .frame(height:38).contentShape(Rectangle())
    }
}
private struct GateButton: ButtonStyle {
    let background: Color, foreground: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(foreground).background(background.opacity(configuration.isPressed ? 0.73 : 1),
            in: RoundedRectangle(cornerRadius:12))
    }
}
