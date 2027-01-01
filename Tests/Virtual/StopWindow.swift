
// Test only. Appended to a temporary copy of RoomApp.swift by room-stop-test.sh.
// Shares the private AppKit state, does not change any production code.
@MainActor enum WindowProbe {
    nonisolated static func log(_ s:String){print(s);fflush(stdout)}
    static func check(_ w:NSWindow,_ owner:RoomWindow) {owner.exerciseStop()}
}
extension RoomWindow {
    func exerciseStop() {
        precondition(dir.lastPathComponent.hasPrefix("stop-lab-"))
        let disk=CommandLine.arguments.contains("--disk-test")
        let delayed=disk || CommandLine.arguments.contains("--late")
        let exitDuringStop=CommandLine.arguments.contains("--quit-test")
        var ticks=0
        var injected=false
        prepare()
        _=Timer.scheduledTimer(withTimeInterval:0.05,repeats:true){ [self] timer in
            MainActor.assumeIsolated {
                ticks+=1
                if ticks>1300 {WindowProbe.log("FAIL deadline");exit(62)}
                if let r=room {
                    r.wants=false
                    precondition(!r.channel.available && r.pending == nil)
                    if !injected && r.machine?.state == .running && log.step == .boot {
                        injected=true
                        if disk {r.receive(.diskError)} else {r.halt(.noGuest)}
                        precondition(waitingForStop && log.problem == (disk ? .filesystem:.noGuest))
                        var busy=false
                        do {let fd=try Workspace.lock(dir);close(fd)}
                        catch RoomError.busy {busy=true} catch {}
                        precondition(busy)
                        WindowProbe.log(disk ? "PASS D06 no second writer":"PASS V02 no second writer")
                        if exitDuringStop {
                            leave()
                            precondition(quitting && !permitExit)
                            WindowProbe.log("PASS quit cancels retry")
                            return
                        }
                        if delayed {
                            // Model an unanswered request with real VZ state and a shifted clock.
                            stopPlan.start(at:ProcessInfo.processInfo.systemUptime-31,retry:true)
                            pollStop()
                            precondition(stopPlan.delayed && log.problem == .shutdown && log.attempt == 1)
                            precondition(mainButton.title=="Запросить остановку" && !mainButton.isHidden)
                            precondition(!forcePending && !r.channel.available)
                            let original=disk ? "D06":"V02"
                            precondition(!hint.isHidden && hint.stringValue.contains(original))
                            precondition(log.text().contains("До V05   "+original))
                            precondition(stageLabel.stringValue.contains("V05"))
                            WindowProbe.log("PASS visible "+original+" with V05 in window and journal")
                            WindowProbe.log("PASS V05 recovery controls, no force or restart")
                            mainButton.performClick(nil)
                            precondition(stopPlan.active && !stopPlan.delayed)
                        }
                    }
                    if !delayed && !exitDuringStop && log.attempt==2 && r.ready && !r.quit {
                        precondition(fallback && !r.channel.available)
                        WindowProbe.log("PASS confirmed stop, exactly one EFI restart to READY")
                        timer.invalidate()
                        leave()
                    }
                } else if injected && delayed && !quitting && !stopPlan.active {
                    if disk {
                        precondition(log.attempt==1 && lockFD<0 && !canRetryBoot && log.problem == .filesystem)
                        precondition(mainButton.title=="Закрыть" && log.text().contains("V05"))
                        precondition(title.stringValue==Problem.filesystem.info.0 && stageLabel.stringValue.contains("D06"))
                        restart()
                        precondition(room==nil && log.attempt==1 && !waitingForStop)
                        do {_ = try Workspace.existing(dir);fatalError("disk reused")} catch RoomError.filesystem {} catch {fatalError("missing hold")}
                        WindowProbe.log("PASS D06 survived V05, no boot or retry")
                    } else {
                        precondition(log.attempt==1 && lockFD<0 && title.stringValue=="Машина выключена")
                    }
                    WindowProbe.log("PASS confirmed delayed shutdown without restart")
                    timer.invalidate()
                    leave()
                }
            }
        }
    }
}
