import AppKit
import SwiftUI
import GateUI

_ = NSApplication.shared.setActivationPolicy(.prohibited)
@MainActor func render() throws {
    let folder = URL(fileURLWithPath: CommandLine.arguments[1])
    let items: [(String,ViewPhase,Int,String)] = [
        ("setup",.setup,0,"Передайте открытый ключ тому, кто настраивает сервер. Затем выберите полученный файл."),
        ("pair",.setup,0,"Открытый ключ скопирован. Отправьте его тому, кто настраивает подключение."),
        ("online",.connected,4,"Соединение установлено. Управление доступно в строке меню."),
        ("blocked",.problem,0,"Подключение прервалось. Повторите проверку."),
        ("stopped",.off,0,"Передача остановлена. Оболочка не закрывает окно клиента.")
    ]
    for (file,phase,n,note) in items {
        for scheme: ColorScheme in [.light,.dark] {
            let view = GateScreen(phase:phase,progress:n,note:note,paired:phase != .setup,keyCopied:file == "pair",tested:true,preview:true)
                .environment(\.colorScheme,scheme)
            let renderer = ImageRenderer(content:view)
            renderer.scale = 2
            guard let cg = renderer.cgImage,
                  let data = NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:]) else { exit(1) }
            try data.write(to:folder.appendingPathComponent("gate-" + file + (scheme == .dark ? "-dark" : "") + ".png"))
        }
    }
}
try render()
