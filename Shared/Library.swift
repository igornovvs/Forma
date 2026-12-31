import Foundation

enum LibraryIssue: LocalizedError {
    case group, invalid, missing, image, duplicate, noTitle
    var errorDescription: String? {
        switch self {
        case .group: return "Не удалось открыть «Изображения/Forma». Проверьте доступ к папке «Изображения»."
        case .invalid: return "Каталог не удалось прочитать. Сохранение отключено для защиты ваших проектов."
        case .missing: return "Не удалось прочитать одну из фотографий. Замените её или удалите слой."
        case .image: return "Не удалось открыть изображение. Попробуйте фотографию в формате JPEG, HEIC или PNG."
        case .duplicate: return "Такое имя уже есть. Выберите другое, чтобы различать виджеты."
        case .noTitle: return "Введите название виджета."
        }
    }
}

struct PublishedCard: Codable {
    let design: Design
    let frames: [String: UUID]
}

// A compact view over the same atomic JSON file. WidgetKit never needs to decode the layer stack.
struct WidgetRecord: Decodable {
    struct Info: Decodable {
        let id: UUID
        let title: String
    }
    let design: Info
    let frames: [String: UUID]
}

struct WidgetIndex {
    let ordered: [WidgetRecord]
    private let byID: [UUID: WidgetRecord]

    init(records: [WidgetRecord]) throws {
        var mapped: [UUID: WidgetRecord] = [:]
        for record in records {
            guard mapped.updateValue(record, forKey: record.design.id) == nil else { throw LibraryIssue.invalid }
        }
        self.ordered = records
        self.byID = mapped
    }

    // An empty, deleted or invalid selection must never follow the first entry in the catalog.
    func selected(_ identifier: String?) -> WidgetRecord? {
        guard let identifier, let uuid = UUID(uuidString: identifier) else { return nil }
        return byID[uuid]
    }
}

// Keep both original identifiers stable across the upgrade from 2.0.
enum QuickSlot: String, CaseIterable, Identifiable {
    case first = "FormaPhotoOneV2"
    case second = "FormaPhotoTwoV2"
    case third = "FormaPhotoThreeV2"

    var id: String { rawValue }
    var fileName: String { rawValue + ".json" }
    var title: String {
        switch self {
        case .first: return "Виджет 1"
        case .second: return "Виджет 2"
        case .third: return "Виджет 3"
        }
    }
}

// One small atomic file per placement. No names, layers, original URLs or EXIF.
private struct PublishedFrames: Codable, Equatable {
    let owner: UUID
    let small: UUID
    let medium: UUID
    let large: UUID
    init(_ row: WidgetRecord) throws {
        guard let s = row.frames["small"], let m = row.frames["medium"], let l = row.frames["large"]
        else { throw LibraryIssue.invalid }
        owner = row.design.id
        small = s
        medium = m
        large = l
    }
    subscript(_ size: CardSize) -> UUID {
        switch size { case .small: return small; case .medium: return medium; case .large: return large }
    }
}

struct QuickLinks: Codable, Equatable {
    private var first: UUID?
    private var second: UUID?
    // Synthesized Codable treats a missing key in a 2.0 file as nil.
    private var third: UUID?

    init() {}
    subscript(_ slot: QuickSlot) -> UUID? {
        switch slot {
        case .first: return first
        case .second: return second
        case .third: return third
        }
    }

    func slot(for projectID: UUID) -> QuickSlot? {
        QuickSlot.allCases.first { self[$0] == projectID }
    }

    // A deleted target leaves its UUID in place. A later save must not refill it.
    var unused: QuickSlot? { QuickSlot.allCases.first { self[$0] == nil } }

    mutating func set(_ id: UUID, on slot: QuickSlot) throws {
        if let prior = self.slot(for: id), prior != slot { throw LibraryIssue.duplicate }
        switch slot {
        case .first: first = id
        case .second: second = id
        case .third: third = id
        }
    }
}

struct Library {
    let directory: URL
    private var catalog: URL { directory.appendingPathComponent("Catalog-v1.json") }
    private var assets: URL { directory.appendingPathComponent("Photos", isDirectory: true) }
    private let fm = FileManager.default

    #if os(macOS)
    static func shared() throws -> Library {
        guard let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
        else { throw LibraryIssue.group }
        let root = pictures.resolvingSymlinksInPath().appendingPathComponent("Forma", isDirectory: true)
        return Library(directory: root.appendingPathComponent("Library-v2", isDirectory: true))
    }
    #endif

    func photo(_ id: UUID) -> URL {
        if id == Design.examplePhoto, let url = Bundle.main.url(forResource: "Amalfi", withExtension: "png") { return url }
        return assets.appendingPathComponent(id.uuidString + ".png")
    }

    var initialized: Bool { fm.fileExists(atPath: catalog.path) }

    private var linksFile: URL { directory.appendingPathComponent("QuickLinks-v1.json") }
    func links() throws -> QuickLinks {
        guard fm.fileExists(atPath: linksFile.path) else { return QuickLinks() }
        return try JSONDecoder().decode(QuickLinks.self, from: Data(contentsOf: linksFile))
    }

    func connectNew(_ id: UUID) throws -> QuickLinks {
        let saved = try links()
        guard saved.slot(for: id) == nil, let unused = saved.unused else { return saved }
        return try connect(id, to: unused)
    }

    @discardableResult
    func connect(_ id: UUID, to slot: QuickSlot) throws -> QuickLinks {
        guard try widgetIndex().selected(id.uuidString) != nil else { throw LibraryIssue.missing }
        var values = try links()
        try values.set(id, on: slot)
        try JSONEncoder().encode(values).write(to: linksFile, options: .atomic)
        return values
    }

    private var desktop: URL { directory.appendingPathComponent("Desktop-v2", isDirectory: true) }

    // Only the editor calls this. Rebuild all pointers on launch or refresh. On a
    // normal save touch only the slot displaying the changed project, if any.
    func syncDisplay(changes: Set<UUID>? = nil) throws {
        let index = try widgetIndex()
        let assignments = try links()
        try fm.createDirectory(at: desktop, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        func put(_ row: WidgetRecord?, _ key: QuickSlot) throws {
            let path = desktop.appendingPathComponent(key.fileName)
            guard let row else {
                if fm.fileExists(atPath: path.path) { try fm.removeItem(at: path) }
                return
            }
            let bytes = try encoder.encode(PublishedFrames(row))
            if (try? Data(contentsOf: path)) != bytes {
                try bytes.write(to: path, options: .atomic)
            }
        }
        for slot in QuickSlot.allCases {
            let id = assignments[slot]
            if let changes, id.map({ changes.contains($0) }) != true { continue }
            try put(index.selected(id?.uuidString), slot)
        }

    }

    // The extension only opens one pointer and one standalone, already cropped frame.
    func desktopData(_ key: QuickSlot, size: CardSize) throws -> Data? {
        let path = desktop.appendingPathComponent(key.fileName)
        let bytes: Data
        do { bytes = try Data(contentsOf: path) }
        catch CocoaError.fileReadNoSuchFile { return nil }
        guard bytes.count <= 1024 else { throw LibraryIssue.invalid }
        let frames = try JSONDecoder().decode(PublishedFrames.self, from: bytes)
        let pathToFrame = assets.appendingPathComponent(frames[size].uuidString + ".png")
        let data = try Data(contentsOf: pathToFrame)
        guard !data.isEmpty, data.count <= 8 * 1024 * 1024 else { throw LibraryIssue.image }
        return data
    }

    func widgetIndex() throws -> WidgetIndex {
        guard initialized else { return try WidgetIndex(records: []) }
        let data = try Data(contentsOf: catalog)
        let items = try JSONDecoder().decode([WidgetRecord].self, from: data)
        return try WidgetIndex(records: items)
    }

    func unchangedFrames(for entry: Design) throws -> [CardSize: UUID] {
        guard let before = try records().first(where: { $0.design.id == entry.id }) else { return [:] }
        var keep: [CardSize: UUID] = [:]
        for size in CardSize.allCases where entry.matchesFrame(of: before.design, at: size) {
            if let key = before.frames[size.rawValue], fm.fileExists(atPath: photo(key).path) { keep[size] = key }
        }
        return keep
    }

    func load() throws -> [Design] { try records().map(\.design) }

    func records() throws -> [PublishedCard] {
        guard initialized else { return [] }
        let data = try Data(contentsOf: catalog)
        guard let result = try? JSONDecoder().decode([PublishedCard].self, from: data),
              Set(result.map(\.design.id)).count == result.count,
              result.allSatisfy({ record in
                  Set(record.design.layers.map(\.id)).count == record.design.layers.count &&
                  CardSize.allCases.allSatisfy { record.frames[$0.rawValue] != nil }
              }) else { throw LibraryIssue.invalid }
        return result
    }

    private func publish(_ entries: [PublishedCard]) throws {
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(entries)
        try data.write(to: catalog, options: .atomic)
    }

    // Only the editor writes. The extension sees either the whole previous catalog or the whole new one.
    @discardableResult
    func save(_ entry: Design, photos: [UUID: Data], frames: [CardSize: Data], reusing: [CardSize: UUID] = [:]) throws -> [Design] {
        var list = try records()
        let title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw LibraryIssue.noTitle }
        let position = list.firstIndex(where: { $0.design.id == entry.id })
        let prior = position.map { list.remove(at: $0) }
        guard !list.contains(where: { $0.design.title.caseInsensitiveCompare(title) == .orderedSame }) else { throw LibraryIssue.duplicate }
        var copy = entry
        copy.title = title
        try fm.createDirectory(at: assets, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for id in copy.assets where id != Design.examplePhoto {
            let url = photo(id)
            if fm.fileExists(atPath: url.path) { continue }
            guard let data = photos[id], !data.isEmpty else { throw LibraryIssue.missing }
            try data.write(to: url, options: .atomic)
        }
        var ids: [String: UUID] = [:]
        for size in CardSize.allCases {
            if let old = reusing[size] {
                guard let prior, prior.frames[size.rawValue] == old,
                      copy.matchesFrame(of: prior.design, at: size),
                      fm.fileExists(atPath: photo(old).path) else { throw LibraryIssue.image }
                ids[size.rawValue] = old
                continue
            }
            guard let data = frames[size], !data.isEmpty else { throw LibraryIssue.image }
            let key = UUID()
            try data.write(to: photo(key), options: .atomic)
            ids[size.rawValue] = key
        }
        let published = PublishedCard(design: copy, frames: ids)
        if let position {
            list.insert(published, at: min(position, list.count))
        } else { list.insert(published, at: 0) }
        try publish(list)
        return list.map(\.design)
    }

    @discardableResult
    func delete(_ id: UUID) throws -> [Design] {
        try deleteMany([id])
    }

    @discardableResult
    func deleteMany(_ identifiers: Set<UUID>) throws -> [Design] {
        let old = try records()
        let updated = old.filter { !identifiers.contains($0.design.id) }
        if updated.count != old.count { try publish(updated) }
        return updated.map(\.design)
    }

    func diskUsage() throws -> [UUID: Int64] {
        var sizes: [UUID: Int64] = [:]
        for record in try records() {
            let ids = Set(record.frames.values).union(record.design.assets)
            let bytes = ids.filter { $0 != Design.examplePhoto }.map { key -> Int64 in
                let properties = try? photo(key).resourceValues(forKeys: [.fileSizeKey])
                return Int64(properties?.fileSize ?? 0)
            }
            sizes[record.design.id] = bytes.reduce(0, +)
        }
        return sizes
    }

    // Keep on-disk undo targets alive until the open project has closed.
    func removeUnusedPhotos(keeping extra: Set<UUID> = []) throws {
        let live = try records().reduce(into: extra) { ids, record in
            ids.formUnion(record.design.assets)
            ids.formUnion(record.frames.values)
        }
        guard fm.fileExists(atPath: assets.path) else { return }
        for file in try fm.contentsOfDirectory(at: assets, includingPropertiesForKeys: nil) {
            guard file.pathExtension == "png",
                  let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent), !live.contains(id)
            else { continue }
            try fm.removeItem(at: file)
        }
    }
}
