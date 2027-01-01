import AppKit
import Virtualization
import Darwin

// This file is linked only into a separate temporary QA bundle.
@MainActor enum WindowProbe {
    nonisolated static func log(_ event:String) {print(event);fflush(stdout)}
    static func check(_ window:NSWindow,_ room:RoomWindow){
        guard let root=window.contentView else {exit(40)}
        func flatten(_ view:NSView)->[NSView] { [view] + view.subviews.flatMap(flatten) }
        func visible(_ view:NSView) ->Bool {!view.isHiddenOrHasHiddenAncestor && view.frame.width>0}
        func button(_ title:String)->NSButton? {
            flatten(root).compactMap{$0 as? NSButton}.first{$0.title==title && visible($0)}
        }
        func label(_ part:String)->Bool{
            flatten(root).compactMap{$0 as? NSTextField}.contains{$0.stringValue.contains(part) && visible($0)}
        }
        func video()->Bool {
            flatten(root).compactMap{$0 as? VZVirtualMachineView}.contains{visible($0) && $0.virtualMachine?.state == .running}
        }
        var step=0
        var ticks=0
        let newVolume = !FileManager.default.fileExists(atPath:CommandLine.arguments[1]+"/disk.raw")
        let interrupt=CommandLine.arguments.contains("--interrupt")
        let limit = newVolume || interrupt ? 3200 : 250
        var cutAt=0
        var resumeAt=0
        var attempts=0
        var progressSeen=false
        var signedReport=false
        var preview=false
        _ = Timer.scheduledTimer(withTimeInterval:0.5,repeats:true) { timer in
            MainActor.assumeIsolated {
                ticks+=1
                root.layoutSubtreeIfNeeded()
                if ticks>limit || label("Запуск остановлен") {
                    log("FAIL window did not reach state \(step)")
                    room.leave()
                    timer.invalidate()
                    return
                }
                switch step {
                case 0:
                    if label("Первое подключение") && button("Скопировать открытый ключ") != nil && button("Выбрать профиль…") != nil && !video(){
                        guard button("Журнал") != nil else {log("FAIL missing journal");room.leave();timer.invalidate();return}
                        log("PASS unpaired screen without guest")
                        step=1
                        room.prepare()
                    }
                case 1:
                    let disk=URL(fileURLWithPath:CommandLine.arguments[1])
                    if !preview,let open=button("Экран Debian") {
                        open.performClick(nil)
                        guard let back=button("К этапам"),video(),window.firstResponder !== room.displayForTest,
                              !room.displayForTest.acceptsFirstResponder && !room.displayForTest.capturesSystemKeys else {
                            log("FAIL console not visible or accepts input");room.leave();timer.invalidate();return
                        }
                        back.performClick(nil)
                        guard !video() else {log("FAIL console did not hide");room.leave();timer.invalidate();return}
                        preview=true
                        log("PASS read-only Debian preview and return")
                    }
                    if !progressSeen && label("Шаг ") && !video() {
                        log("PASS stage and elapsed time visible")
                        progressSeen=true
                    }
                    if !signedReport,let text=try? String(contentsOf:disk.appendingPathComponent("Diagnostics/Latest.txt"),encoding:.utf8),
                       text.contains("Shell Gate VM 0.9.2"),text.contains("Этап"),!text.contains("/Users/"),!text.contains("ssh-") {
                        signedReport=true
                        log("PASS automatic local progress report")
                    }
                    if interrupt {
                        let percent=flatten(root).compactMap{$0 as? NSTextField}.filter{visible($0) && $0.stringValue.hasPrefix("Загрузка Claude")}.compactMap{Int($0.stringValue.filter{$0.isNumber})}.first
                        if let percent,percent>=6,cutAt==0,let b=button("Отключить"){
                            cutAt=percent
                            resumeAt=ticks+14
                            log("PASS interrupted download at \(percent)")
                            b.performClick(nil)
                            return
                        }
                        if ticks>=resumeAt,let b=button("Подключиться"),attempts<3 {
                            log("PASS retry button during install")
                            attempts+=1
                            resumeAt=ticks+24
                            b.performClick(nil)
                            return
                        }
                        if cutAt>0,let percent,attempts>0 {
                            if percent<cutAt{log("FAIL partial file lost")}
                            else if percent>cutAt {log("PASS partial download continued");cutAt = -1}
                        }
                    }
                    if label("Соединение проверено"),let b=button("Отключить"),video(){
                        guard preview, !room.displayForTest.readOnlyBoot,button("Экран Debian")==nil else {
                            log("FAIL preview survived desktop");room.leave();timer.invalidate();return
                        }
                        guard progressSeen,signedReport,let openLog=button("Журнал") else{log("FAIL missing progress or report");room.leave();timer.invalidate();return}
                        openLog.performClick(nil)
                        guard let sheet=window.childWindows?.first(where:{$0.title=="Журнал Shell Gate VM"}),
                              let content=sheet.contentView,sheet.isVisible,
                              flatten(content).compactMap({$0 as? NSButton}).contains(where:{$0.title=="Скопировать отчёт"}) else{
                            log("FAIL missing report panel");room.leave();timer.invalidate();return
                        }
                        sheet.close()
                        log("PASS journal opens without closing guest")
                        log("PASS desktop inside Mac window")
                        step=2
                        b.performClick(nil)
                    }
                case 2:
                    if label("Сеть закрыта"),let b=button("Подключиться"),video(){
                        log("PASS window persists with network closed")
                        step=3
                        b.performClick(nil)
                    }
                case 3:
                    if label("Соединение проверено"),button("Отключить") != nil,video(){
                        log("PASS restored same virtual screen")
                        timer.invalidate()
                        room.leave()
                    }
                default:exit(31)
                }
            }
        }
    }
}
