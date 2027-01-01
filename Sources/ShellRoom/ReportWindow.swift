import AppKit

/// A view of the same sanitised snapshot the local agent receives.
@MainActor final class ReportWindow:NSObject {
    let panel=NSPanel(contentRect:NSRect(x:0,y:0,width:620,height:485),
                      styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
    private let textView=NSTextView()
    private let copy=NSButton()
    private let folder=NSButton()
    private let state=NSTextField(labelWithString:"")
    private let log:StartupLog
    init(log:StartupLog) {
        self.log=log
        super.init()
        panel.title="Журнал Shell Gate VM"
        panel.isReleasedWhenClosed=false
        panel.minSize=NSSize(width:530,height:360)
        panel.contentView=SetupBackground(frame:panel.contentView!.bounds)
        let root=panel.contentView!
        let stack=NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing=12
        stack.translatesAutoresizingMaskIntoConstraints=false
        root.addSubview(stack)
        let label=NSTextField(labelWithString:"Отчёт для агента")
        label.font = .systemFont(ofSize:21,weight:.semibold)
        state.font = .systemFont(ofSize:13)
        state.textColor = .secondaryLabelColor
        let scroll=NSScrollView()
        scroll.borderType = .bezelBorder
        scroll.hasVerticalScroller=true
        scroll.autohidesScrollers=true
        textView.isEditable=false
        textView.isSelectable=true
        textView.isRichText=false
        textView.isVerticallyResizable=true
        textView.isHorizontallyResizable=false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView=true
        textView.textContainerInset=NSSize(width:12,height:12)
        textView.font = .monospacedSystemFont(ofSize:12,weight:.regular)
        scroll.documentView=textView
        scroll.setContentHuggingPriority(.defaultLow,for:.vertical)
        copy.title="Скопировать отчёт"
        copy.target=self
        copy.action=#selector(copyReport)
        copy.bezelStyle = .rounded
        copy.bezelColor = .controlAccentColor
        folder.title="Показать в Finder"
        folder.target=self
        folder.action=#selector(reveal)
        folder.bezelStyle = .rounded
        let row=NSStackView(views:[copy,folder])
        row.spacing=12
        for v:NSView in [label,state,scroll,row] {stack.addArrangedSubview(v)}
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo:root.topAnchor,constant:18),
            stack.bottomAnchor.constraint(equalTo:root.bottomAnchor,constant:-18),
            stack.leadingAnchor.constraint(equalTo:root.leadingAnchor,constant:20),
            stack.trailingAnchor.constraint(equalTo:root.trailingAnchor,constant:-20),
            scroll.widthAnchor.constraint(equalTo:stack.widthAnchor),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant:180)])
    }
    func show(_ parent:NSWindow) {
        log.persist()
        refresh()
        textView.scrollRangeToVisible(NSRange(location:0,length:0))
        if !panel.isVisible {
            panel.center()
            parent.addChildWindow(panel,ordered:.above)
        }
        panel.makeKeyAndOrderFront(nil)
    }
    func refresh() {
        if textView.selectedRange().length==0 {
            let visible=textView.enclosingScrollView?.contentView.bounds.origin
            textView.string=log.text()
            if let visible {textView.scroll(visible)}
        }
        folder.isEnabled=log.saved
        state.stringValue=log.saved ? "Хранится на этом Mac. Отправка только вручную." : "Не удалось записать файл. Скопируйте отчёт прямо из окна."
    }
    @objc private func copyReport() {
        NSPasteboard.general.clearContents()
        let ok=NSPasteboard.general.setString(log.text(),forType:.string)
        copy.title=ok ? "Скопировано" : "Повторить копирование"
        DispatchQueue.main.asyncAfter(deadline:.now()+2) { [weak self] in self?.copy.title="Скопировать отчёт" }
    }
    @objc private func reveal() {
        NSWorkspace.shared.activateFileViewerSelecting([log.store.directory.appendingPathComponent("Latest.txt")])
    }
}

/// The installer and the log share an opaque canvas, including when vibrancy is off.
@MainActor final class SetupBackground:NSView {
    override var isOpaque:Bool {true}
    override func draw(_ dirtyRect:NSRect) {
        let dark=effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        (dark ? NSColor(calibratedWhite:0.126,alpha:1):NSColor(calibratedWhite:0.977,alpha:1)).setFill()
        dirtyRect.fill()
    }
}
