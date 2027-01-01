import AppKit
import Foundation

// Draw only the QA window's own synthetic content, never another Mac window.
@MainActor enum ScreenProbe {
    static func run(_ room:RoomWindow, _ win:NSWindow) {
        let dir=URL(fileURLWithPath:CommandLine.arguments[1])
        func capture(_ name:String,_ window:NSWindow) {
            guard let view=window.contentView else{exit(31)}
            view.layoutSubtreeIfNeeded()
            let bounds=view.bounds
            guard let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(bounds.width),pixelsHigh:Int(bounds.height),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0) else{exit(32)}
            bitmap.size=bounds.size
            view.cacheDisplay(in:bounds,to:bitmap)
            try! bitmap.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(name+".png"))
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.25) {
            room.testStage(.boot)
            capture("startup",win)
            room.testStage(.download)
            capture("progress",win)
            room.testStage(.offline)
            capture("failure",win)
            room.testStage(.stopped)
            guard let sheet=win.childWindows?.first(where:{$0.title=="Журнал Shell Gate VM"}),sheet.isVisible else{exit(12)}
            capture("journal",sheet)
            let text=try! String(contentsOf:dir.appendingPathComponent("Diagnostics/LastFailure.txt"),encoding:.utf8)
            guard text.contains("V02") && text.contains("Диск") && !text.contains("/Users/") else{exit(13)}
            print("PASS setup, download, V02, local report window")
            fflush(stdout)
            sheet.close()
            room.leave()
        }
    }
}
