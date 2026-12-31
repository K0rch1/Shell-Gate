import SwiftUI
import GuardCore

public struct Panel: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let state: ScreenState
    private let action: () -> Void
    private let simulate: (Failure) -> Void
    private let pause: () -> Void
    private let beginExample: () -> Void
    private let testingMenu: Bool

    public init(state: ScreenState, testingMenu: Bool = true,
                action: @escaping () -> Void = {},
                simulate: @escaping (Failure) -> Void = { _ in }, pause: @escaping () -> Void = {},
                beginExample: @escaping () -> Void = {}) {
        self.state = state
        self.action = action
        self.simulate = simulate
        self.pause = pause
        self.beginExample = beginExample
        self.testingMenu = testingMenu
    }

    private var dark: Bool { scheme == .dark }
    private var ink: Color {
        dark ? Color(white: 0.955) : Color(red: 0.082, green: 0.127, blue: 0.16)
    }
    private var paper: Color {
        dark ? Color(red: 0.076, green: 0.097, blue: 0.12) : Color(red: 0.975, green: 0.978, blue: 0.983)
    }
    private var tint: Color {
        if state.reportsPaused { return .orange }
        switch state.phase {
        case .ready, .checking: return .iris
        case .online: return .jade
        case .blocked: return .coral
        }
    }
    private var glyph: String {
        if state.reportsPaused { return "clock.fill" }
        switch state.phase {
        case .ready: return "lock.fill"
        case .online: return "checkmark"
        case .checking: return "ellipsis"
        case .blocked: return "lock.fill"
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            header
            emblem
                .padding(.top, 10)
            Text(state.title)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(ink)
            Text(state.subtitle)
                .font(.system(size: 13.5))
                .foregroundStyle(ink.opacity(0.74))
                .multilineTextAlignment(.center)
                .frame(height: 34, alignment: .top)
                .padding(.top, 6)
                .padding(.horizontal, 3)
            checklist
            Button(action: action) {
                HStack(spacing: 8) {
                    Image(systemName: buttonImage).font(.system(size: 12, weight: .semibold))
                    Text(state.button).font(.system(size: 14, weight: .semibold))
                }
                .frame(maxWidth: .infinity, minHeight: 42)
                .contentShape(Rectangle())
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(PrimaryStyle(background: ink, foreground: paper))
            .accessibilityIdentifier("primary")
            .padding(.top, 18)
            Text(state.caption)
                .font(.system(size: 11.5))
                .foregroundStyle(ink.opacity(0.65))
                .padding(.top, 13)
                .accessibilityIdentifier("scope")
        }
        .padding(.horizontal, 25)
        .padding(.bottom, 20)
        .padding(.top, 10)
        .frame(width: 398)
        .background(paper.ignoresSafeArea())
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: state.phase)
    }

    private var buttonImage: String {
        switch state.phase {
        case .checking: "xmark"
        case .online: "stop.fill"
        case .ready: "play.fill"
        case .blocked: "arrow.clockwise"
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Shell for Claude")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ink)
            Text(state.label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ink.opacity(0.72))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(ink.opacity(0.064), in: Capsule())
            Spacer()
            if testingMenu {
                Menu {
                    Button("Обрыв во время ответа", action: beginExample)
                        .disabled(state.phase != .online || state.reportsPaused)
                    Divider()
                    Button("Обрыв соединения") { simulate(.offline) }
                    Button("Ручное отключение") { simulate(.manual) }
                    Button("Смена сети") { simulate(.networkChanged) }
                    Button("Сон Mac") { simulate(.sleep) }
                    Button("Отказ ограничителя") { simulate(.barrier) }
                    Button("Нет ответа") { simulate(.unreachable) }
                    Divider()
                    Button("Пропустить подтверждения", action: pause)
                        .disabled(state.phase != .online || state.reportsPaused)
                } label: { menuLabel }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Воспроизвести сбой в локальном тесте")
                .accessibilityIdentifier("faults")
            } else {
                menuLabel
            }
        }
        .frame(height: 25)
    }

    private var menuLabel: some View {
        HStack(spacing: 5) {
            Text("Сценарии").font(.system(size: 12, weight: .medium))
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
        }
        .foregroundStyle(ink.opacity(0.72))
    }

    private var emblem: some View {
        ZStack {
            RadialGradient(colors: [tint.opacity(0.14), tint.opacity(0)], center: .center, startRadius: 12, endRadius: 72)
            ForEach([96, 118], id: \.self) { d in
                Circle().stroke(tint.opacity(d == 96 ? 0.19 : 0.15), lineWidth: 1)
                    .frame(width: CGFloat(d), height: CGFloat(d))
            }
            Circle().trim(from: 0.05, to: 0.32).stroke(tint.opacity(0.70), style: .init(lineWidth: 2, lineCap: .round))
                .frame(width: 118, height: 118).rotationEffect(.degrees(-121))
            Circle().fill(tint).frame(width: 6, height: 6).offset(x: 58.5, y: -6)
            Seal(color: tint, symbol: glyph, length: 74)
        }
        .frame(height: 144)
        .accessibilityHidden(true)
    }

    private var checklist: some View {
        VStack(spacing: 0) {
            ForEach(state.rows) { row in
                if row.id != state.rows.first?.id {
                    Rectangle().fill(ink.opacity(0.076)).frame(height: 1).padding(.leading, 31)
                }
                HStack(spacing: 11) {
                    Image(systemName: row.symbol)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(ink.opacity(0.69))
                        .frame(width: 20)
                    Text(row.name)
                        .font(.system(size: 13.5, weight: .medium)).foregroundStyle(ink)
                    Spacer()
                    if row.check == .endpoint && state.phase == .online && !state.reportsPaused {
                        Text("×\(state.roundTrips)").monospacedDigit().font(.system(size: 12))
                            .foregroundStyle(ink.opacity(0.61))
                            .help("Успешных обменов данными за этот запуск")
                    }
                    status(row.status)
                        .frame(width: 19, height: 19)
                }
                .frame(height: 38)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 15).padding(.vertical, 3)
        .background(dark ? Color.white.opacity(0.052) : Color.white,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(ink.opacity(0.1), lineWidth: 1))
    }

    @ViewBuilder private func status(_ row: ScreenState.Row.Status) -> some View {
        switch row {
        case .idle:
            Circle().stroke(ink.opacity(0.17), lineWidth: 1.4).frame(width: 13, height: 13)
                .accessibilityLabel("Нет допуска")
        case .waiting:
            Image(systemName: "clock").font(.system(size: 14, weight: .medium))
                .foregroundStyle(tint).accessibilityLabel("Проверяем")
        case .failed:
            Image(systemName: "exclamationmark.circle.fill").font(.system(size: 16))
                .foregroundStyle(Color.coral).accessibilityLabel("Ошибка")
        case .passed:
            Image(systemName: "checkmark.circle.fill").font(.system(size: 16))
                .foregroundStyle(dark ? Color.mint : Color.jade).accessibilityLabel("Готово")
        }
    }
}

struct PrimaryStyle: ButtonStyle {
    let background: Color
    let foreground: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(foreground)
            .background(background.opacity(configuration.isPressed ? 0.75 : 1),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
