import AppKit
import SwiftUI
import Foundation
import WidgetKit

// Run on macOS, using the same view and renderer as the actual editor.
@main
struct RenderTests {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let imageURL = URL(fileURLWithPath: CommandLine.arguments[1])
        let target = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        guard let photo = Pictures.read(imageURL, limit: 2048) else { throw LibraryIssue.image }
        let demo = Design.example
        let frames = try CardPublisher.render(demo, photos: [Design.examplePhoto: photo])
        for kind in CardSize.allCases {
            guard let png = frames[kind], let image = NSBitmapImageRep(data: png),
                  image.pixelsHigh == (kind == .large ? 720 : 340),
                  abs(Double(image.pixelsWide) / Double(image.pixelsHigh) - kind.aspect) < 0.01
            else { throw LibraryIssue.image }
            // Detect a blank result even when a valid PNG was produced.
            var colors = Set<Int>()
            for y in stride(from: 10, to: image.pixelsHigh, by: 25) {
                for x in stride(from: 10, to: image.pixelsWide, by: 25) {
                    if let c = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) {
                        colors.insert(Int(255 * c.redComponent))
                    }
                }
            }
            guard colors.count > 16 else { throw LibraryIssue.image }
            try png.write(to: target.appendingPathComponent(kind.rawValue + ".png"), options: .atomic)
            let temp = target.appendingPathComponent(UUID().uuidString + ".png")
            try png.write(to: temp, options: .atomic)
            let family: WidgetFamily = kind == .large ? .systemLarge : (kind == .medium ? .systemMedium : .systemSmall)
            let bitmap = try DesktopBitmap.decode(Data(contentsOf: temp), family: family, display: nil)
            let entry = FrameEntry(image: bitmap, title: "Тест")
            try FileManager.default.removeItem(at: temp)
            guard DisplayInspection.check(entry, family: family) == "OK" else { throw LibraryIssue.image }
            guard
                  bitmap.width == image.pixelsWide, bitmap.height == image.pixelsHigh,
                  bitmap.bitsPerComponent == 8,
                  bitmap.colorSpace?.model == .rgb else { throw LibraryIssue.image }
            let detached = NSBitmapImageRep(cgImage: bitmap)
            var visible = 0, samples = 0
            for y in stride(from: 10, to: bitmap.height, by: 25) {
                for x in stride(from: 10, to: bitmap.width, by: 25) {
                    if let c = detached.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                       let original = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) {
                        guard c.alphaComponent > 0.99, abs(c.redComponent - original.redComponent) < 0.08,
                              abs(c.greenComponent - original.greenComponent) < 0.08,
                              abs(c.blueComponent - original.blueComponent) < 0.08 else { throw LibraryIssue.image }
                        samples += 1
                        if c.redComponent + c.greenComponent + c.blueComponent > 0.15 { visible += 1 }
                    }
                }
            }
            guard samples > 20, visible > samples / 2 else { throw LibraryIssue.image }
        }
        // A new one-layer photo, real file publication and an unassigned second slot.
        let db = Library(directory: target.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: db.directory) }
        let one = Design(title: "Лето", layers: [Piece(.photo, asset: Design.examplePhoto)])
        let flat = try CardPublisher.render(one, photos: [Design.examplePhoto: photo])
        try db.save(one, photos: [:], frames: flat)
        try db.connect(one.id, to: .first)
        let three = Design(title: "Осень", layers: [Piece(.photo, asset: Design.examplePhoto)])
        try db.save(three, photos: [:], frames: flat)
        try db.connect(three.id, to: .third)
        try db.syncDisplay()
        for family: WidgetFamily in [.systemSmall, .systemMedium, .systemLarge] {
            let frame = try FrameEntry.read(db, key: .first, family: family)
            guard DisplayInspection.check(frame, family: family) == "OK" else { throw LibraryIssue.image }
            let missing = try FrameEntry.read(db, key: .second, family: family)
            guard missing.image == nil, !missing.title.isEmpty else { throw LibraryIssue.image }
            let third = try FrameEntry.read(db, key: .third, family: family)
            guard DisplayInspection.check(third, family: family) == "OK" else { throw LibraryIssue.image }
            let half = try FrameEntry.read(db, key: .third, family: family,
                                           display: CGSize(width: 140, height: 140))
            guard half.image?.width == 280, half.image?.height == 280 else { throw LibraryIssue.image }
        }
        do {
            _ = try DesktopBitmap.decode(Data([0,1,2]), family: .systemMedium, display: nil)
            fatalError("invalid input accepted")
        } catch LibraryIssue.image {}
        print("Forma: подготовлены и проверены три изображения.")
    }
}
