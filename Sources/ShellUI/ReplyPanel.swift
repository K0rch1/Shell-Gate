import SwiftUI
import GuardCore

/// An optional scenario in the existing demo window. Only the fixed sample
/// messages pass through the local socket. The user's draft stays in RAM.
public struct ReplyPanel: View {
    @Environment(\.colorScheme) private var scheme
    let example: ReplyExample
    let phase: Phase
    let onDraft: (@MainActor @Sendable (String) -> Void)?
    let back: () -> Void
    let act: (ReplyExample.Action) -> Void

    public init(example: ReplyExample, phase: Phase, onDraft: (@MainActor @Sendable (String) -> Void)? = nil,
                back: @escaping () -> Void = {}, act: @escaping (ReplyExample.Action) -> Void = { _ in }) {
        self.example = example
        self.phase = phase
        self.onDraft = onDraft
        self.back = back
        self.act = act
    }

    private var action: ReplyExample.Action { example.action(for: phase) }
    private var dark: Bool { scheme == .dark }
    private var ink: Color { dark ? Color(white: 0.955) : Color(red: 0.082, green: 0.127, blue: 0.16) }
    private var paper: Color {
        dark ? Color(red: 0.076, green: 0.097, blue: 0.12) : Color(red: 0.975, green: 0.978, blue: 0.983)
    }

    private var style: (symbol: String, color: Color, title: String, note: String, button: String) {
        switch action {
        case .check:
            let stopped = example.stage == .interrupted
            return ("wifi.slash", dark ? .orange : .coral, stopped ? "Ответ прерван" : "Связь прервана",
                    stopped ? "Канал закрыт. Полученный текст и черновик остались в окне." : "Связь прервалась после получения ответа.",
                    "Проверить снова")
        case .wait:
            if phase == .checking {
                return ("arrow.triangle.2.circlepath", .iris, "Проверяем связь",
                        "Старый запрос не отправляется повторно.", "Идёт проверка")
            }
            return ("text.bubble", .iris, "Получаем ответ",
                    example.requests == 1 ? "Через пару секунд связь прервётся." : "Получаем ответ на отдельный запрос.",
                    "Идёт обмен")
        case .newRequest:
            return ("wifi", dark ? .mint : .jade, "Связь восстановлена",
                    "Первый ответ остался неполным. Запрос не повторялся.", "Отправить новый тест")
        case .done:
            if example.stage == .completed {
                return ("checkmark", dark ? .mint : .jade, "Ответ получен",
                        "Новый запрос прошёл. Первый ответ остался в окне.", "К проверкам")
            }
            return ("wifi", dark ? .mint : .jade, "Связь восстановлена",
                    "Повторный обрыв прервал новый ответ. Заново ничего не отправлено.", "К проверкам")
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: back) {
                    Label("К проверкам", systemImage: "chevron.left")
                        .font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(.plain)
                .help("Выйти из примера и очистить тестовый черновик")
                Spacer()
                Text("Тестовый клиент").font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(ink.opacity(0.66))
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(ink.opacity(0.06), in: Capsule())
            }
            .frame(height: 25)
            Spacer(minLength: 8)
            Image(systemName: style.symbol)
                .font(.system(size: 25, weight: .semibold))
                .foregroundStyle(style.color)
                .frame(width: 59, height: 59)
                .background(style.color.opacity(0.105), in: Circle())
                .accessibilityHidden(true)
            Text(style.title)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .padding(.top, 10)
            Text(style.note)
                .multilineTextAlignment(.center)
                .font(.system(size: 13.5))
                .foregroundStyle(ink.opacity(0.75))
                .frame(height: 35, alignment: .top)
                .padding(.horizontal, 10)
                .padding(.top, 5)
            Spacer(minLength: 8)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Пример ответа").fontWeight(.semibold)
                    Spacer()
                    Text("\(example.parts.count) из 3 частей").monospacedDigit()
                        .foregroundStyle(ink.opacity(0.62))
                }
                Text(example.parts.isEmpty ? "Ждём первую часть…" : example.parts.joined())
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)
                Divider()
                HStack(spacing: 6) {
                    Image(systemName: "arrow.turn.down.right")
                    Text(example.newParts.isEmpty
                         ? (example.requests == 1 ? "Новых запросов нет" : "Новый запрос")
                         : example.newParts.joined())
                        .font(.system(size: 12))
                        .minimumScaleFactor(0.9)
                }
                .frame(height: 22)
                .foregroundStyle(ink.opacity(0.74))
            }
            .font(.system(size: 13))
            .padding(.horizontal, 15).padding(.vertical, 12)
            .background(dark ? Color.white.opacity(0.052) : Color.white, in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(ink.opacity(0.10), lineWidth: 1))
            HStack {
                Text("Черновик").fontWeight(.medium)
                Spacer()
                Text("Только в этом окне").foregroundStyle(ink.opacity(0.60))
            }
            .font(.system(size: 12))
            .padding(.top, 13).padding(.bottom, 6)
            Group {
                if let onDraft {
                    TextField("Тестовая заметка", text: Binding(get: { example.draft }, set: onDraft))
                        .textFieldStyle(.plain)
                        .accessibilityLabel("Тестовый черновик")
                } else {
                    Text(example.draft)
                }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
            .background(ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
            Spacer(minLength: 12)
            Button { act(action) } label: {
                Text(style.button).font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PrimaryStyle(background: ink, foreground: paper))
            .disabled(action == .wait)
            .opacity(action == .wait ? 0.5 : 1)
            .accessibilityIdentifier("exampleAction")
            Text("Демо на этом Mac без подключения к Claude")
                .font(.system(size: 11.5))
                .foregroundStyle(ink.opacity(0.65))
                .padding(.top, 12)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 25)
        .padding(.top, 10).padding(.bottom, 20)
        .frame(width: 398, height: 527)
        .background(paper.ignoresSafeArea())
    }
}
