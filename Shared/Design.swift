import Foundation

enum CardSize: String, Codable, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var title: String {
        switch self { case .small: return "Малый"; case .medium: return "Средний"; case .large: return "Большой" }
    }
    var aspect: Double { self == .medium ? 2.12 : 1 }
}

enum ItemType: String, Codable, CaseIterable, Identifiable {
    case photo, text, date, time
    var id: String { rawValue }
    var title: String {
        switch self { case .photo: return "Фото"; case .text: return "Текст"; case .date: return "Дата"; case .time: return "Время" }
    }
    var symbol: String {
        switch self { case .photo: return "photo"; case .text: return "textformat"; case .date: return "calendar"; case .time: return "clock" }
    }
}

struct RGB: Codable, Equatable {
    var r, g, b: Double
    static let white = RGB(r: 1, g: 1, b: 1)
    static let ocean = RGB(r: 0.05, g: 0.24, b: 0.34)
}

struct Placement: Codable, Equatable {
    // Photo coordinates describe its centre. Typeset layers use the upper left corner.
    var x: Double
    var y: Double
    var zoom: Double = 1
    var fill = true

    mutating func move(from start: Placement, dx: Double, dy: Double, photo: Bool) {
        let limits: ClosedRange<Double> = photo ? (-0.5...1.5) : (-0.25...0.98)
        x = min(limits.upperBound, max(limits.lowerBound, start.x + dx))
        y = min(limits.upperBound, max(limits.lowerBound, start.y + dy))
    }

    func imageRect(in area: CGSize, image: CGSize) -> CGRect {
        guard image.width > 0, image.height > 0 else { return .zero }
        let sx = area.width / image.width, sy = area.height / image.height
        let ratio = (fill ? max(sx, sy) : min(sx, sy)) * zoom
        let w = image.width * ratio, h = image.height * ratio
        return CGRect(x: area.width * x - w / 2, y: area.height * y - h / 2, width: w, height: h)
    }
}

struct Piece: Codable, Identifiable, Equatable {
    var id = UUID()
    var type: ItemType
    var name: String
    var visible = true
    var locked = false
    var opacity = 1.0
    var asset: UUID?
    var brightness = 0.0
    var contrast = 1.0
    var saturation = 1.0
    var text = ""
    var ink = RGB.white
    var font = 0
    var bold = false
    var shadow = true
    var letterSize: Double = 0.12
    var dateStyle = 0
    var fixedDate = Date()
    var zoneID = TimeZone.current.identifier
    var places: [String: Placement] = [:]

    init(_ type: ItemType, asset: UUID? = nil) {
        self.type = type
        name = type.title
        self.asset = asset
        if type == .text { text = "Текст" }
        if type == .date { letterSize = 0.058 }
        if type == .time { letterSize = 0.18 }
    }

    subscript(_ size: CardSize) -> Placement {
        get {
            if let stored = places[size.rawValue] { return stored }
            switch type {
            case .photo: return Placement(x: 0.5, y: 0.5)
            case .text: return Placement(x: 0.075, y: 0.64)
            case .date: return Placement(x: 0.075, y: 0.82)
            case .time: return Placement(x: 0.075, y: 0.10)
            }
        }
        set { places[size.rawValue] = newValue }
    }

    var caption: String {
        switch type {
        case .photo, .text: return text
        case .date, .time:
            let f = DateFormatter()
            f.locale = Locale(identifier: "ru_RU")
            f.timeZone = TimeZone(identifier: zoneID) ?? .current
            if type == .time { f.dateFormat = dateStyle == 1 ? "h:mm a" : "HH:mm" }
            else {
                switch dateStyle {
                case 1: f.dateFormat = "EEEE, d MMMM"
                case 2: f.dateFormat = "dd.MM.yyyy"
                case 3: f.dateFormat = "d MMMM yyyy"
                default: f.dateFormat = "d MMMM"
                }
            }
            return f.string(from: fixedDate)
        }
    }
}

struct Design: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = "Новый виджет"
    var background = RGB.ocean
    // First layer is closest to the viewer.
    var layers: [Piece] = []
    var assets: Set<UUID> { Set(layers.compactMap(\.asset)) }

    // The title lives in the project picker only. It never becomes a photo overlay.
    static func pickerTitle(_ candidate: String, among others: [Design]) -> String {
        let cleaned = candidate.components(separatedBy: .controlCharacters)
            .joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        let base = String((cleaned.isEmpty ? "Фото" : cleaned).prefix(70))
        var name = base
        var n = 2
        while others.contains(where: { $0.title.caseInsensitiveCompare(name) == .orderedSame }) {
            name = "\(base) \(n)"
            n += 1
        }
        return name
    }

    static func nextName(among others: [Design]) -> String {
        let taken = Set(others.map { $0.title.lowercased() })
        var n = 1
        while taken.contains("фото \(n)") { n += 1 }
        return "Фото \(n)"
    }

    static func blank(among others: [Design]) -> Design {
        Design(title: nextName(among: others))
    }

    // A project that is saved separately never shares the previous project's binding.
    func independentCopy(named suggested: String, among others: [Design]) -> Design {
        var copy = self
        copy.id = UUID()
        copy.title = Self.pickerTitle(suggested, among: others)
        return copy
    }

    // Only the layout for the requested family affects its published image.
    func matchesFrame(of other: Design, at size: CardSize) -> Bool {
        guard id == other.id, background == other.background, layers.count == other.layers.count else { return false }
        return zip(layers, other.layers).allSatisfy { a, b in
            guard a[size] == b[size] else { return false }
            var x = a, y = b
            x.places = [:]
            y.places = [:]
            x.name = ""; y.name = ""
            x.locked = false; y.locked = false
            return x == y
        }
    }

    static let examplePhoto = UUID(uuidString: "A5B5B7A7-B1DD-47B9-89AE-88EB5C5EE4DB")!
    static var example: Design {
        var label = Piece(.text)
        label.text = "Амальфи"
        label.font = 1
        label.letterSize = 0.145
        var date = Piece(.date)
        date.letterSize = 0.051
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        if let day = calendar.date(from: DateComponents(year: 2026, month: 8, day: 12, hour: 12)) {
            date.fixedDate = day
        }
        for size in CardSize.allCases {
            let left = size == .medium ? 0.05 : 0.07
            label[size] = Placement(x: left, y: 0.68)
            date[size] = Placement(x: left, y: 0.855, zoom: size == .large ? 1 : 1.22)
        }
        var photo = Piece(.photo, asset: examplePhoto)
        photo.contrast = 1.12
        photo.saturation = 1.08
        photo[.large] = Placement(x: 0.46, y: 0.5)
        return Design(title: "Амальфи", layers: [label, date, photo])
    }

    mutating func move(_ id: UUID, to destination: Int) {
        guard let source = layers.firstIndex(where: { $0.id == id }), !layers[source].locked,
              layers.indices.contains(destination), source != destination else { return }
        let piece = layers.remove(at: source)
        layers.insert(piece, at: destination)
    }

    @discardableResult
    mutating func duplicate(_ id: UUID) -> UUID? {
        guard let i = layers.firstIndex(where: { $0.id == id }) else { return nil }
        var copy = layers[i]
        copy.id = UUID()
        copy.locked = false
        copy.name += " · копия"
        if copy.type != .photo {
            for size in CardSize.allCases {
                let origin = copy[size]
                copy[size].move(from: origin, dx: 0.03, dy: -0.07, photo: false)
            }
        }
        layers.insert(copy, at: i)
        return copy.id
    }

}

struct History {
    private var past: [Design] = []
    private(set) var current: Design
    private var future: [Design] = []
    private var lastKey = ""
    private var lastTime: TimeInterval = 0
    var undoAssets: Set<UUID> {
        var ids = current.assets
        for state in past { ids.formUnion(state.assets) }
        for state in future { ids.formUnion(state.assets) }
        return ids
    }
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }
    init(_ initial: Design) { current = initial }
    mutating func change(to design: Design, key: String = "", now: TimeInterval = Date.timeIntervalSinceReferenceDate) {
        guard current != design else { return }
        if key.isEmpty || lastKey != key || now - lastTime > 0.55 || now < lastTime {
            past.append(current)
            if past.count > 90 { past.removeFirst() }
        }
        current = design
        lastKey = key
        lastTime = now
        future.removeAll()
    }
    mutating func finish() { lastKey = "" }
    mutating func undo() {
        guard let previous = past.popLast() else { return }
        future.append(current); current = previous; finish()
    }
    mutating func redo() {
        guard let next = future.popLast() else { return }
        past.append(current); current = next; finish()
    }
}
