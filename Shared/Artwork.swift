import SwiftUI
import AppKit
import ImageIO
import WidgetKit

extension RGB {
    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: 1) }
    init(_ color: Color) {
        let v = NSColor(color).usingColorSpace(.sRGB) ?? .white
        self.init(r: v.redComponent, g: v.greenComponent, b: v.blueComponent)
    }
}

enum Pictures {
    // Normalize orientation, cap resolution and strip the original EXIF/GPS metadata.
    static func bitmap(_ url: URL, limit: Int) -> CGImage? {
        let settings: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: limit
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, settings as CFDictionary)
    }
    static func decode(_ source: CGImageSource?, limit: Int) -> NSImage? {
        let settings: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: limit
        ]
        guard let source, let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, settings as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: CGFloat(cg.width), height: CGFloat(cg.height)))
    }
    static func read(_ url: URL, limit: Int) -> NSImage? {
        decode(CGImageSourceCreateWithURL(url as CFURL, nil), limit: limit)
    }
    static func png(_ image: NSImage) throws -> Data {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { throw LibraryIssue.image }
        return data
    }
    static func images(for project: Design, in library: Library?) -> [UUID: NSImage] {
        let ids = project.assets
        let limit = 2048
        var result: [UUID: NSImage] = [:]
        for id in ids {
            let url = id == Design.examplePhoto ? Bundle.main.url(forResource: "Amalfi", withExtension: "png") : library?.photo(id)
            if let url { result[id] = read(url, limit: limit) }
        }
        return result
    }
}

#if FORMA_EDITOR || FORMA_RENDER_TESTS
struct PieceView: View {
    let item: Piece
    let size: CardSize
    let area: CGSize
    let picture: NSImage?
    var selected = false

    private var style: Font.Design {
        switch item.font { case 1: return .serif; case 2: return .rounded; case 3: return .monospaced; default: return .default }
    }
    var body: some View {
        let p = item[size]
        let unit = min(area.width, area.height)
        let bounds = p.imageRect(in: area, image: picture?.size ?? .zero)
        let photo = item.type == .photo
        let dx = photo ? bounds.minX : area.width * p.x
        let dy = photo ? bounds.minY : area.height * p.y
        Group {
            if photo {
                if let picture {
                    Image(nsImage: picture).resizable()
                        .interpolation(.high)
                        .frame(width: bounds.width, height: bounds.height)
                        .saturation(item.saturation).contrast(item.contrast).brightness(item.brightness)
                }
            } else {
                Text(verbatim: item.caption)
                    .font(.system(size: max(1, unit * item.letterSize * p.zoom),
                                  weight: item.bold ? .bold : .regular, design: style))
                    .foregroundStyle(item.ink.color)
                    .fixedSize()
                    .shadow(color: .black.opacity(item.shadow ? 0.4 : 0), radius: unit * 0.007, y: unit * 0.002)
            }
        }
        .opacity(item.opacity)
        .overlay {
            if selected && !photo {
                RoundedRectangle(cornerRadius: 3).stroke(.white, lineWidth: 3).padding(-3)
                RoundedRectangle(cornerRadius: 3).stroke(.blue, lineWidth: 1.5).padding(-3)
            }
        }
        .contentShape(Rectangle())
        .offset(x: dx, y: dy)
    }
}

struct Artwork: View {
    let project: Design
    let size: CardSize
    let photos: [UUID: NSImage]
    #if FORMA_EDITOR
    var editor: Editor? = nil
    var selection: UUID? = nil
    #endif

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                project.background.color.frame(width: geo.size.width, height: geo.size.height)
                ForEach(project.layers.reversed()) { item in
                    if item.visible {
                        let image = item.asset.flatMap { photos[$0] }
                        #if FORMA_EDITOR
                        if let editor {
                            let active = selection == item.id
                            PieceView(item: item, size: size, area: geo.size, picture: image, selected: active)
                                .onTapGesture { editor.select(item.id) }
                                .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("artwork"))
                                    .onChanged { editor.drag(item.id, by: $0.translation, in: geo.size) }
                                    .onEnded { _ in editor.endDrag() })
                                .allowsHitTesting(!item.locked)
                        } else {
                            PieceView(item: item, size: size, area: geo.size, picture: image)
                        }
                        #else
                        PieceView(item: item, size: size, area: geo.size, picture: image)
                        #endif
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .clipped()
        }
    }
}

// Render one immutable composition per size. There are no timers in the extension.
@MainActor
enum CardPublisher {
    // A standalone photo uses a Core Graphics crop and an 8-bit, opaque sRGB
    // surface. Only text, stacked layers or colour effects require SwiftUI.
    private static func plainPhoto(_ project: Design, _ photos: [UUID: NSImage],
                                   _ size: CardSize, _ height: CGFloat) -> CGImage? {
        let visible = project.layers.filter { $0.visible }
        guard visible.count == 1, let layer = visible.first, layer.type == .photo,
              layer.brightness == 0, layer.contrast == 1, layer.saturation == 1,
              let id = layer.asset, let photo = photos[id],
              let original = photo.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let width = Int((height * size.aspect * 2).rounded(.up))
        let rows = Int(height * 2)
        guard let surface = CGContext(data: nil, width: width, height: rows, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        let paper = CGRect(x: 0, y: 0, width: width, height: rows)
        let bg = project.background
        surface.setFillColor(red: bg.r, green: bg.g, blue: bg.b, alpha: 1)
        surface.fill(paper)
        let rect = layer[size].imageRect(in: paper.size, image: photo.size)
        let crop = CGRect(x: rect.minX, y: paper.height - rect.maxY, width: rect.width, height: rect.height)
        surface.interpolationQuality = .high
        surface.setAlpha(layer.opacity)
        surface.draw(original, in: crop)
        return surface.makeImage()
    }

    private static func composed(_ project: Design, _ photos: [UUID: NSImage],
                                 _ size: CardSize, _ height: CGFloat) -> CGImage? {
        let view = Artwork(project: project, size: size, photos: photos)
            .frame(width: height * size.aspect, height: height)
            .environment(\.displayScale, 2.0)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        renderer.isOpaque = true
        return renderer.cgImage
    }

    static func render(_ project: Design, photos: [UUID: NSImage], sizes: [CardSize] = CardSize.allCases) throws -> [CardSize: Data] {
        guard project.assets.allSatisfy({ photos[$0] != nil }) else { throw LibraryIssue.missing }
        var snapshots: [CardSize: Data] = [:]
        for face in sizes {
            let height: CGFloat = face == .large ? 360 : 170
            guard let cg = plainPhoto(project, photos, face, height) ?? composed(project, photos, face, height),
                  let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
            else { throw LibraryIssue.image }
            snapshots[face] = png
        }
        return snapshots
    }
}
#endif

// Decode before calling WidgetKit. The result owns its pixel data and doesn't
// depend on the editor, file handles, an AppKit drawing context, or layout.
enum DesktopBitmap {
    static func decode(_ data: Data, family: WidgetFamily, display: CGSize?) throws -> CGImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw LibraryIssue.image }
        let maxEdge = family == .systemSmall ? 340 : 720
        let config: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxEdge
        ]
        guard let raw = CGImageSourceCreateThumbnailAtIndex(source, 0, config as CFDictionary),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { throw LibraryIssue.image }
        var w = raw.width
        var h = raw.height
        if let display, display.width.isFinite, display.height.isFinite, display.width > 0, display.height > 0 {
            w = max(1, Int(min(CGFloat(w), (display.width * 2).rounded(.up))))
            h = max(1, Int(min(CGFloat(h), (display.height * 2).rounded(.up))))
        }
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw LibraryIssue.image }
        let area = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.setFillColor(red: 0.12, green: 0.47, blue: 0.64, alpha: 1)
        ctx.fill(area)
        let ratio = max(CGFloat(w) / CGFloat(raw.width), CGFloat(h) / CGFloat(raw.height))
        let rw = CGFloat(raw.width) * ratio, rh = CGFloat(raw.height) * ratio
        ctx.interpolationQuality = .high
        ctx.draw(raw, in: CGRect(x: area.midX - rw / 2, y: area.midY - rh / 2, width: rw, height: rh))
        guard let result = ctx.makeImage() else { throw LibraryIssue.image }
        return result
    }
}

struct FrameEntry: TimelineEntry {
    let date = Date()
    let image: CGImage?
    let title: String
    var slot: QuickSlot? = nil

    static func guide(_ slot: QuickSlot) -> Self {
        Self(image: nil, title: slot.title, slot: slot)
    }
    static func read(_ db: Library, key: QuickSlot, family: WidgetFamily, display: CGSize? = nil) throws -> Self {
        let size: CardSize
        switch family { case .systemMedium: size = .medium; case .systemLarge: size = .large; default: size = .small }
        guard let data = try db.desktopData(key, size: size) else {
            return Self(image: nil, title: key.title + "\nВыберите фото в Forma", slot: key)
        }
        let image = try DesktopBitmap.decode(data, family: family, display: display)
        return Self(image: image, title: "Фото из Forma")
    }
}

// One view for gallery snapshots and the desktop. No file reads in 'body'.
struct FrameView: View {
    let entry: FrameEntry

    private var colors: [Color] {
        switch entry.slot {
        case .first: return [Color(red: 0.22, green: 0.56, blue: 0.97), Color(red: 0.12, green: 0.25, blue: 0.66)]
        case .second: return [Color(red: 0.12, green: 0.68, blue: 0.65), Color(red: 0.07, green: 0.34, blue: 0.43)]
        case .third, nil: return [Color(red: 0.64, green: 0.48, blue: 0.92), Color(red: 0.33, green: 0.23, blue: 0.63)]
        }
    }

    var body: some View {
        Group {
            if let cg = entry.image {
                let photo = Image(decorative: cg, scale: 2, orientation: .up)
                    .renderingMode(.original).resizable().interpolation(.high)
                if #available(macOS 15, *) {
                    photo.widgetAccentedRenderingMode(.fullColor)
                } else {
                    photo
                }
            } else {
                VStack(spacing: 9) {
                    Image(systemName: "photo.on.rectangle.angled").font(.system(size: 30, weight: .medium))
                    Text(verbatim: entry.title).font(.headline).multilineTextAlignment(.center)
                        .lineLimit(4).minimumScaleFactor(0.75)
                }
                .foregroundStyle(.white).padding(10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: entry.title))
        .containerBackground(for: .widget) {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

#if FORMA_EDITOR || FORMA_RENDER_TESTS
// This is an in-process check only. It cannot verify the host's archived widget.
@MainActor
enum DisplayInspection {
    static func sample(_ bitmap: CGImage) -> Bool? {
        let n = 24
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8,
                                  bytesPerRow: n * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { return nil }
        ctx.setBlendMode(.copy)
        ctx.interpolationQuality = .high
        ctx.draw(bitmap, in: CGRect(x: 0, y: 0, width: n, height: n))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        return stride(from: 0, to: n * n * 4, by: 4).contains { offset in
            max(bytes[offset], bytes[offset + 1], bytes[offset + 2]) > 2
        }
    }

    static func check(_ entry: FrameEntry, family: WidgetFamily) -> String {
        guard let image = entry.image else { return "нет файла" }
        guard let inputHasColor = sample(image) else { return "ошибка чтения" }
        if !inputHasColor { return "тёмный файл" }
        let h: CGFloat = family == .systemLarge ? 360 : 170
        let w = family == .systemMedium ? 360 : h
        let test = FrameView(entry: entry).frame(width: w, height: h)
            .environment(\.displayScale, 2)
        let renderer = ImageRenderer(content: test)
        renderer.scale = 2
        guard let output = renderer.cgImage, let hasColor = sample(output) else { return "нет вывода" }
        return hasColor ? "OK" : "тёмный вывод"
    }
}
#endif
