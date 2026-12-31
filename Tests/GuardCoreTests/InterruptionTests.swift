import Foundation
import Darwin
import Testing
@testable import GuardCore

@Suite("Обрыв во время ответа")
struct InterruptionTests {
    private enum TestError: Error { case timedOut, ended }

    // The child has a separate address space. FD 2 is its private duplex
    // socket. stdin/stdout coordinate the test independently of that socket.
    @Test("O · Отдельный процесс получает данные, замечает разрыв и переживает его")
    func independentClient() throws {
        final class PairFactory: @unchecked Sendable {
            private let lock = NSLock()
            private var first: LocalPair?
            init(_ first: LocalPair) { self.first = first }
            func take() throws -> LocalPair {
                try lock.withLock {
                    defer { first = nil }
                    return try first ?? LocalPair()
                }
            }
        }
        let pipe = try LocalPair()
        let pairs = PairFactory(pipe)
        let gate = AccessGate(makeChannel: { try pairs.take() })
        let ticket = try #require(gate.begin())
        #expect(gate.finish(ticket, reports: .all))
        let stream = try #require(gate.currentStream)
        let socket = FileHandle(fileDescriptor: try #require(pipe.duplicateReceiver()), closeOnDealloc: true)
        let child = Process(), replies = Pipe(), commands = Pipe()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        child.arguments = ["-I", "-B", "-S", "-c", #"""
import os, socket, signal
signal.alarm(9)
s = socket.socket(fileno=2)
s.settimeout(4)
def reply(text):
    print(str(os.getpid()) + "|" + text, flush=True)
def attempt():
    try:
        s.sendall(b"x")
        return "wrote"
    except OSError:
        return "denied"
draft = "local note"
reply("ready")
part = s.recv(256)
reply(part.decode())
reply(("eof" if s.recv(256) == b"" else "unexpected data") + "|" + attempt())
if os.read(0,1) == b"?":
    reply(attempt() + "|" + attempt() + "|" + draft + "|" + part.decode())
"""#]
        child.standardInput = commands
        child.standardOutput = replies
        child.standardError = socket
        try child.run()
        defer { if child.isRunning { child.terminate() } }
        try socket.close()
        let pid = String(child.processIdentifier)
        let fd = replies.fileHandleForReading.fileDescriptor
        func nextLine() throws -> String {
            var data: [UInt8] = []
            while data.count < 2048 {
                var waiter = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
                guard poll(&waiter, 1, 4500) > 0 else { throw TestError.timedOut }
                var byte: UInt8 = 0
                guard Darwin.read(fd, &byte, 1) == 1 else { throw TestError.ended }
                if byte == 10 { return String(decoding: data, as: UTF8.self) }
                data.append(byte)
            }
            throw TestError.ended
        }
        #expect(try nextLine() == pid + "|ready")
        try #require(gate.deliver("first part", on: stream, reader: .peer))
        #expect(try nextLine() == pid + "|first part")
        gate.interrupt(.offline)
        #expect(try nextLine() == pid + "|eof|denied")
        #expect(child.isRunning)
        #expect(!gate.deliver("lost", on: stream, reader: .peer))
        let token = try #require(gate.begin())
        #expect(gate.finish(token, reports: .all))
        #expect(gate.exchange())
        #expect(!gate.deliver("late", on: stream))
        try commands.fileHandleForWriting.write(contentsOf: Data([63]))
        #expect(try nextLine() == pid + "|denied|denied|local note|first part")
        child.waitUntilExit()
        #expect(child.terminationStatus == 0)
        #expect(gate.exchange())
        gate.stop()
    }

    @Test("P · Только свежий канал принимает части сообщения")
    func sessionBoundStream() throws {
        let gate = AccessGate()
        #expect(gate.currentStream == nil)
        #expect(!gate.deliver("no", on: UUID()))
        let token = try #require(gate.begin())
        #expect(gate.currentStream == nil)
        try #require(gate.finish(token, reports: .all))
        let stream = try #require(gate.currentStream)
        for part in ["Один", "Два", "Три"] {
            #expect(gate.deliver(part, on: stream))
        }
        let renewal = try #require(gate.renew())
        #expect(gate.finish(renewal, reports: .all))
        #expect(gate.currentStream == stream)
        gate.stop()
        #expect(gate.currentStream == nil)
        #expect(!gate.deliver("stop", on: stream))
        let restart = try #require(gate.begin())
        #expect(gate.finish(restart, reports: .all))
        let fresh = try #require(gate.currentStream)
        #expect(fresh != stream)
        #expect(!gate.deliver("late", on: stream))
        #expect(gate.deliver("новый ответ", on: fresh))
        #expect(gate.exchange())
    }

    @MainActor private func waitFor(_ ready: () -> Bool) async throws {
        let until = ContinuousClock.now + .seconds(3)
        while !ready() && ContinuousClock.now < until { try await Task.sleep(for: .milliseconds(3)) }
        try #require(ready())
    }

    @MainActor private func open(_ controller: DemoController) async throws {
        controller.start()
        try await waitFor { controller.phase == .online }
    }

    @Test("Q · Обрыв оставляет часть ответа и черновик в том же окне")
    @MainActor func keepDraft() async throws {
        let c = DemoController(step: .milliseconds(2), fragmentDelay: .milliseconds(12))
        c.beginExample()
        #expect(c.example == nil)
        try await open(c)
        c.beginExample()
        let id = try #require(c.example?.id)
        c.editDraft("неотправленный текст")
        c.beginExample()
        #expect(c.example?.id == id)
        try await waitFor { c.phase == .blocked(.offline) }
        let sample = try #require(c.example)
        #expect(sample.stage == .interrupted)
        #expect(sample.id == id)
        #expect(sample.draft == "неотправленный текст")
        #expect(sample.parts == Array(ReplyExample.first.prefix(2)))
        #expect(sample.requests == 1)
        #expect(sample.newParts.isEmpty)
        c.requestExample()
        try await Task.sleep(for: .milliseconds(65))
        #expect(c.example == sample)
        #expect(!c.monitorActive)
    }

    @Test("R · После повторной проверки нужен отдельный новый запрос")
    @MainActor func confirmNewRequest() async throws {
        let c = DemoController(step: .milliseconds(2), interval: .milliseconds(12), fragmentDelay: .milliseconds(12))
        try await open(c)
        c.beginExample()
        try await waitFor { c.phase == .blocked(.offline) }
        let before = try #require(c.example)
        c.start(reports: [.tunnel])
        try await waitFor { c.phase == .blocked(.barrier) }
        #expect(c.example == before)
        c.start()
        c.requestExample()
        try await waitFor { c.phase == .online && c.roundTrips >= 3 }
        #expect(c.example == before)
        c.requestExample()
        c.requestExample()
        try await waitFor { c.example?.stage == .completed }
        let result = try #require(c.example)
        #expect(result.id == before.id)
        #expect(result.requests == 2)
        #expect(result.parts == before.parts)
        #expect(result.newParts == ReplyExample.second)
        #expect(result.draft == before.draft)
        c.requestExample()
        #expect(c.example == result)
        c.stop()
    }

    @Test("T · Истечение срока внутри ответа сохраняет черновик без потери окна")
    @MainActor func silentFailure() async throws {
        let gate = AccessGate(validFor: .milliseconds(140))
        let c = DemoController(gate: gate, step: .milliseconds(2), interval: .milliseconds(12),
                               fragmentDelay: .milliseconds(240))
        try await open(c)
        c.beginExample()
        c.editDraft("ещё не отправлен")
        c.suspendReports()
        #expect(c.phase == .online)
        try await waitFor { c.phase == .blocked(.expired) }
        let snapshot = try #require(c.example)
        #expect(snapshot.stage == .interrupted)
        #expect(snapshot.parts.isEmpty)
        #expect(snapshot.draft == "ещё не отправлен")
        #expect(!gate.exchange())
        try await open(c)
        try await Task.sleep(for: .milliseconds(275))
        #expect(c.example == snapshot)
        #expect(c.roundTrips > 1)
        c.stop()
    }

    @Test("U · Повторная проверка и отправка имеют разные кнопки")
    @MainActor func visibleAction() async throws {
        let c = DemoController(step: .milliseconds(3), fragmentDelay: .milliseconds(22))
        try await open(c)
        c.beginExample()
        let active = try #require(c.example)
        #expect(active.action(for: c.phase) == .wait)
        try await waitFor { c.phase == .blocked(.offline) }
        let stopped = try #require(c.example)
        #expect(stopped.action(for: c.phase) == .check)
        c.start()
        #expect(stopped.action(for: c.phase) == .wait)
        try await waitFor { c.phase == .online }
        #expect(stopped.action(for: c.phase) == .newRequest)
        c.requestExample()
        #expect(c.example?.action(for: c.phase) == .wait)
        c.interrupt(.manual)
        #expect(c.example?.stage == .interrupted)
        #expect(c.example?.action(for: c.phase) == .check)
        try await open(c)
        #expect(c.example?.action(for: c.phase) == .done)
        #expect(c.example?.stage != .completed)
        c.dismissExample()
        c.beginExample()
        try await waitFor { c.phase == .blocked(.offline) }
        try await open(c)
        c.requestExample()
        try await waitFor { c.example?.stage == .completed }
        #expect(c.example?.action(for: c.phase) == .done)
        c.stop()
    }

    @Test("S · Закрытие примера, сон и новый запуск не оставляют старых задач")
    @MainActor func cancelExample() async throws {
        let c = DemoController(step: .milliseconds(2), interval: .milliseconds(15), fragmentDelay: .milliseconds(12))
        try await open(c)
        c.beginExample()
        let firstID = try #require(c.example?.id)
        c.editDraft("только первый пример")
        c.dismissExample()
        try await Task.sleep(for: .milliseconds(80))
        #expect(c.example == nil)
        #expect(c.phase == .online)
        #expect(c.roundTrips >= 2)
        c.beginExample()
        let second = try #require(c.example)
        #expect(second.id != firstID)
        #expect(second.draft != "только первый пример")
        c.interrupt(.sleep)
        #expect(c.example?.stage == .interrupted)
        try await open(c)
        try await Task.sleep(for: .milliseconds(75))
        #expect(c.phase == .online)
        #expect(c.example?.parts == second.parts)
        #expect(c.example?.requests == 1)
        c.dismissExample()
        c.stop()
    }
}
