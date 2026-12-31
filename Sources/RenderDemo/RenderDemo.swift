import AppKit
import SwiftUI
import ShellUI
import GuardCore

/// Build-time rendering only. Not part of the application bundle.
@main struct RenderDemo {
    enum RenderProblem: Error { case noDestination, failed, missingSymbol(String) }

    @MainActor static func main() async throws {
        guard CommandLine.arguments.count == 2 else { throw RenderProblem.noDestination }
        _ = NSApplication.shared.setActivationPolicy(.prohibited)
        let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        try render(ShellIcon(), to: destination.appendingPathComponent("Icon.png"), scale: 1)
        let states: [(String, ScreenState)] = [
            ("ready", ScreenState(phase: .ready, completed: [], roundTrips: 0)),
            ("checking", ScreenState(phase: .checking, completed: [.barrier, .tunnel], roundTrips: 0)),
            ("online", ScreenState(phase: .online, completed: .all, roundTrips: 4)),
            ("waiting", ScreenState(phase: .online, completed: .all, roundTrips: 4, reportsPaused: true)),
            ("blocked", ScreenState(phase: .blocked(.offline), completed: [], roundTrips: 4))
        ]
        for (name, state) in states {
            for row in state.rows where NSImage(systemSymbolName: row.symbol, accessibilityDescription: nil) == nil {
                throw RenderProblem.missingSymbol(row.symbol)
            }
            for mode: ColorScheme in [.light, .dark] {
                let view = Panel(state: state, testingMenu: false).environment(\.colorScheme, mode)
                let title = name + (mode == .dark ? "-dark" : "") + ".png"
                try render(view, to: destination.appendingPathComponent(title), scale: 2)
            }
        }
        try await renderInterruption(to: destination)
    }

    @MainActor static func renderInterruption(to destination: URL) async throws {
        let demo = DemoController(step: .milliseconds(4), fragmentDelay: .milliseconds(12))
        defer { demo.stop() }
        func waitFor(_ condition: () -> Bool) async throws {
            let end = ContinuousClock.now + .seconds(4)
            while !condition() && ContinuousClock.now < end {
                try await Task.sleep(for: .milliseconds(2))
            }
            guard condition() else { throw RenderProblem.failed }
        }
        func record(_ name: String) throws {
            guard let example = demo.example else { throw RenderProblem.failed }
            for mode: ColorScheme in [.light, .dark] {
                let view = ReplyPanel(example: example, phase: demo.phase).environment(\.colorScheme, mode)
                let title = name + (mode == .dark ? "-dark" : "") + ".png"
                try render(view, to: destination.appendingPathComponent(title), scale: 2)
            }
        }
        demo.start()
        try await waitFor { demo.phase == .online }
        demo.beginExample()
        try await waitFor { demo.phase == .blocked(.offline) }
        try record("interrupted")
        demo.start()
        try await waitFor { demo.phase == .online }
        try record("restored")
        demo.requestExample()
        try await waitFor { demo.example?.stage == .completed }
        try record("completed")
    }

    @MainActor static func render<V: View>(_ view: V, to url: URL, scale: CGFloat) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        guard let cg = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
        else { throw RenderProblem.failed }
        try png.write(to: url, options: .atomic)
        print("\(url.lastPathComponent)  \(cg.width) × \(cg.height)")
    }
}
