#if DEBUG
import AppKit
import SwiftUI

/// Debug builds only: `STANDBAR_SNAPSHOT=<folder> .build/debug/Standbar` draws the menu in a few
/// states, light and dark, to PNG files in that folder, then quits. Its data goes to the debug binary's own defaults, not the installed app's.
enum DebugSnapshot {
    @MainActor static func runIfRequested() {
        guard let dir = ProcessInfo.processInfo.environment["STANDBAR_SNAPSHOT"] else { return }
        _ = NSApplication.shared

        let desk = DeskController()
        let tracker = ActivityTracker(desk: desk)
        desk.sit = 72; desk.stand = 110

        func shoot(_ name: String) {
            for (mode, appearance) in [("light", NSAppearance(named: .aqua)!), ("dark", NSAppearance(named: .darkAqua)!)] {
                NSApp.appearance = appearance
                let renderer = ImageRenderer(content: DeskView(desk: desk, tracker: tracker)
                    .environment(\.colorScheme, mode == "dark" ? .dark : .light))
                renderer.scale = 2
                appearance.performAsCurrentDrawingAppearance {
                    if let img = renderer.nsImage, let tiff = img.tiffRepresentation,
                       let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                        try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name)-\(mode).png"))
                    }
                }
            }
        }
        shoot("nodesk")
        desk.debugFakeSearching()
        shoot("searching")
        desk.debugFakeConnected(heightCm: 112.4)
        shoot("connected")
        exit(0)
    }
}
#endif
