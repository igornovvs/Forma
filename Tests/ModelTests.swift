import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

@main
struct ModelTests {
    static func main() throws {
        var count = 0
        func check(_ actual: Bool, _ message: String) {
            precondition(actual, message)
            count += 1
        }
        let simple = Design.blank(among: [])
        check(simple.layers.isEmpty && simple.title == "Фото 1", "no text or date on start")
        check(Design.blank(among: [simple]).title == "Фото 2", "unique blank title")
        check(Design.pickerTitle("  фото 1  ", among: [simple]) == "фото 1 2", "case insensitive")
        check(Design.pickerTitle("Снег", among: [simple]) == "Снег", "filename")
        check(Design.pickerTitle("    ", among: []) == "Фото", "no manual name")
        check(Design.pickerTitle("День", among: [Design(title: "День"),Design(title: "День 2")]) == "День 3", "no overwrite")
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let db = Library(directory: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let blank = try db.load()
        check(blank.isEmpty && !db.initialized, "new catalog")
        var example = Design.example
        check(example.layers.count == 3 && example.assets.count == 1, "demo has three independent layers")
        check(example.layers.first?.type == .text && example.layers.last?.type == .photo, "front to back")
        let original = example
        let photoKey = example.layers[2].id
        example.layers[2][.medium].zoom = 1.8
        check(example.layers[2][.large].zoom == 1, "one crop per size")
        let wide = example.layers[2][.medium]
        check(wide.zoom == 1.8, "edited crop")
        var place = Placement(x: 0.5, y: 0.5)
        let frame = CGSize(width: 200, height: 200)
        let input = CGSize(width: 400, height: 200)
        check(place.imageRect(in: frame, image: input) == CGRect(x: -100, y: 0, width: 400, height: 200), "fill")
        place.fill = false
        check(place.imageRect(in: frame, image: input) == CGRect(x: 0, y: 50, width: 200, height: 100), "fit")
        place.move(from: place, dx: 0.1, dy: -0.02, photo: true)
        check(place.x == 0.6 && place.y == 0.48, "drag")
        example.layers[2].locked = true
        example.move(photoKey, to: 0)
        check(example.layers.last?.id == photoKey, "locked")
        example.layers[2].locked = false
        example.move(photoKey, to: 0)
        check(example.layers.first?.id == photoKey, "move")
        let newPhoto = example.duplicate(photoKey)
        check(newPhoto != nil && newPhoto != photoKey && example.assets.count == 1, "share asset")
        var history = History(original)
        history.change(to: example, key: "drag", now: 1)
        var newer = example
        newer.layers[1].visible = false
        history.change(to: newer, key: "drag", now: 1.2)
        history.undo()
        check(history.current == original && !history.canUndo && history.canRedo, "undo gesture")
        history.redo()
        check(history.current == newer, "redo")
        history.undo()
        history.change(to: example)
        check(!history.canRedo, "branch")
        check(original.layers[1].caption == "12 августа", "static demo date")
        var pinned = Piece(.time)
        pinned.zoneID = "UTC"
        pinned.fixedDate = Date(timeIntervalSince1970: 3600)
        check(pinned.caption == "01:00", "fixed time")
        pinned.type = .date
        pinned.dateStyle = 2
        check(pinned.caption == "01.01.1970", "fixed date")
        let bytes = try JSONEncoder().encode(pinned)
        let decoded = try JSONDecoder().decode(Piece.self, from: bytes)
        check(decoded.caption == pinned.caption, "date survives reload")
        let frames: [CardSize: Data] = [.small: Data([1]), .medium: Data([2]), .large: Data([3])]
        let key = UUID()
        let data = Data("stand-in binary asset".utf8)
        let stored = Design(title: "Личный", layers: [Piece(.photo, asset: key)])
        do { try db.save(stored, photos: [:], frames: frames); fatalError("missing photo accepted") }
        catch LibraryIssue.missing { check(!db.initialized, "no incomplete publication") }
        try db.save(stored, photos: [key: data], frames: frames)
        let persisted = try Library(directory: tmp).load()
        let retrieved = try Data(contentsOf: db.photo(key))
        check(persisted == [stored] && data == retrieved, "reopen after exit")
        let record = try db.records()[0]
        check(record.frames.count == 3, "three published sizes")
        for size in CardSize.allCases {
            let frame = try Data(contentsOf: db.photo(record.frames[size.rawValue]!))
            check(frame == frames[size], "correct size in gallery")
        }
        do { try db.save(stored, photos: [:], frames: [.small: Data([7])]); fatalError("incomplete set accepted") }
        catch LibraryIssue.image {
            let retained = try db.records()[0]
            check(record.frames == retained.frames, "failed export leaves previous revision intact")
        }
        try db.save(example, photos: [:], frames: frames)
        let list = try db.load()
        check(list.first == example && list.last == stored, "two independent widgets")
        let same = Design(title: "  Личный  ")
        do { try db.save(same, photos: [:], frames: frames); fatalError("duplicate saved") }
        catch LibraryIssue.duplicate { check(true, "duplicate rejected") }
        try db.save(newer, photos: [:], frames: frames)
        let updated = try db.load()
        check(updated.first == newer && updated.count == 2, "save over existing")
        let framesBefore = try db.records()[0].frames
        try db.save(newer, photos: [:], frames: frames)
        let framesAfter = try db.records()[0].frames
        check(Set(framesBefore.values).isDisjoint(with: Set(framesAfter.values)), "published revision uses unique image names")
        try db.removeUnusedPhotos()
        check(framesAfter.values.allSatisfy { FileManager.default.fileExists(atPath: db.photo($0).path) }, "preserve recent frames")
        check(framesBefore.values.allSatisfy { !FileManager.default.fileExists(atPath: db.photo($0).path) }, "discard superseded frames")
        var copy = stored
        copy.id = UUID()
        copy.title = "Копия"
        try db.save(copy, photos: [:], frames: frames)
        try db.delete(stored.id)
        try db.removeUnusedPhotos()
        check(FileManager.default.fileExists(atPath: db.photo(key).path), "retained shared photograph")
        try db.delete(copy.id)
        try db.removeUnusedPhotos()
        check(!FileManager.default.fileExists(atPath: db.photo(key).path), "unused file removed")
        try db.delete(example.id)
        let empty = try db.load()
        check(db.initialized && empty.isEmpty, "no demo recreated after deleting last widget")
        try db.save(stored, photos: [key: data], frames: frames)
        let rawCatalog = tmp.appendingPathComponent("Catalog-v1.json")
        try Data([0,1,2]).write(to: rawCatalog)
        do { try db.removeUnusedPhotos(); fatalError("damaged catalog accepted") }
        catch LibraryIssue.invalid { check(FileManager.default.fileExists(atPath: db.photo(key).path), "prevent data loss") }
        do { try db.save(original, photos: [:], frames: frames); fatalError("damaged catalog overwritten") }
        catch LibraryIssue.invalid { check(true, "refuse overwrite") }
        let multi = Library(directory: tmp.appendingPathComponent("Multi"))
        var cards: [Design] = []
        for n in 1...10 {
            let item = Design(title: "Фото \(n)", layers: [Piece(.photo, asset: UUID())])
            let media = item.layers[0].asset!
            try multi.save(item, photos: [media: Data([UInt8(n)])], frames: frames)
            cards.append(item)
        }
        let ten = try multi.records()
        check(ten.count == 10 && ten.allSatisfy { $0.frames.count == 3 }, "independent designs, 3 sizes per project")
        let updatedFour = try multi.deleteMany(Set(cards.prefix(6).map(\.id)))
        check(Set(updatedFour.map(\.id)) == Set(cards.suffix(4).map(\.id)), "remove six without replacing other four")
        try multi.removeUnusedPhotos()
        let byteCount = try multi.diskUsage()
        check(byteCount.count == 4 && byteCount.values.allSatisfy { $0 == 4 }, "space saved")
        check(cards.prefix(6).allSatisfy { !FileManager.default.fileExists(atPath: multi.photo($0.layers[0].asset!).path) }, "no leftover images")
        let left = try multi.records()
        for row in left {
            let previous = ten.first { $0.design.id == row.design.id }!
            check(row.frames == previous.frames, "survivor has same frame IDs")
        }
        var modified = updatedFour[2]
        modified.title = "Изменённый"
        let afterEdit = try multi.save(modified, photos: [:], frames: frames)
        check(afterEdit.map(\.id) == updatedFour.map(\.id), "renaming keeps project IDs and order")
        let pinnedDB = Library(directory: tmp.appendingPathComponent("Pinned"))
        let families: [CardSize] = [.large, .medium, .small, .small]
        var pins: [(id: String, size: CardSize, frame: UUID, payload: Data)] = []
        var previous: Design?
        for (i, face) in families.enumerated() {
            let key = UUID()
            let priorDesigns = try pinnedDB.load()
            var d = previous?.independentCopy(named: "Кадр", among: priorDesigns) ?? Design(title: "Кадр")
            d.layers = [Piece(.photo, asset: key)]
            let payloads = Dictionary(uniqueKeysWithValues: CardSize.allCases.map { ($0, Data("file-\(i)/\($0.rawValue)".utf8)) })
            try pinnedDB.save(d, photos: [key: Data([UInt8(i)])], frames: payloads)
            let index = try Library(directory: pinnedDB.directory).widgetIndex()
            check(index.selected(nil) == nil, "unconfigured must never show newest image, even for one project")
            check(index.selected("bad-id") == nil, "invalid config cannot show another project")
            check(index.ordered.count == i + 1, "new project must not replace any prior design")
            let row = index.selected(d.id.uuidString.lowercased())!
            check(row.design.id == d.id, "stable IDs independent of case")
            pins.append((d.id.uuidString, face, row.frames[face.rawValue]!, payloads[face]!))
            previous = d
            for pin in pins {
                let frameID = index.selected(pin.id)?.frames[pin.size.rawValue]
                check(frameID == pin.frame, "each earlier placement keeps its frame after adding new photo")
                let contents = try Data(contentsOf: pinnedDB.photo(frameID!))
                check(contents == pin.payload, "each placement still has its original pixels")
            }
        }
        check(pins[2].size == pins[3].size && pins[2].frame != pins[3].frame, "two different small widgets")
        let fourth = previous!
        var edit = fourth
        edit.layers[0][.medium].zoom = 1.25
        let retain = try pinnedDB.unchangedFrames(for: edit)
        check(Set(retain.keys) == Set([.small,.large]), "only edited family needs rendering")
        try pinnedDB.save(edit, photos: [:], frames: [.medium: Data("new crop".utf8)], reusing: retain)
        let updatedPins = try pinnedDB.widgetIndex()
        for pin in pins {
            check(updatedPins.selected(pin.id)?.frames[pin.size.rawValue] == pin.frame, "size-specific edit changes no unrelated frames")
        }
        var maliciousReuse = retain
        maliciousReuse[.small] = pins[2].frame
        do {
            try pinnedDB.save(edit, photos: [:], frames: [.medium: Data([8])], reusing: maliciousReuse)
            fatalError("accepted stale or wrong frame")
        } catch LibraryIssue.image { check(true, "no cross-project reuse") }
        try pinnedDB.delete(UUID(uuidString: pins[2].id)!)
        try pinnedDB.removeUnusedPhotos()
        let afterDeletion = try pinnedDB.widgetIndex()
        check(afterDeletion.selected(pins[2].id) == nil, "a deleted widget must never silently select another photo")
        check(afterDeletion.selected(pins[3].id)?.frames["small"] == pins[3].frame, "surviving widget keeps its photo")
        try pinnedDB.deleteMany([UUID(uuidString: pins[0].id)!, UUID(uuidString: pins[1].id)!])
        let onlyOne = try pinnedDB.widgetIndex()
        check(onlyOne.selected(pins[2].id) == nil && onlyOne.selected(nil) == nil, "no fallback after deleting all but one")
        check(onlyOne.selected(pins[3].id)?.design.id == fourth.id, "last selection still resolves")
        // A user adds photo A, then adds B and later replaces only A.
        let direct = Library(directory: tmp.appendingPathComponent("Direct"))
        func payload(_ text: String) -> [CardSize: Data] {
            Dictionary(uniqueKeysWithValues: CardSize.allCases.map { ($0, Data((text + $0.rawValue).utf8)) })
        }
        func addPhoto(_ text: String) throws -> Design {
            var photo = Design.blank(among: try direct.load())
            let asset = UUID()
            photo.layers = [Piece(.photo, asset: asset)]
            try direct.save(photo, photos: [asset: Data(text.utf8)], frames: payload(text))
            _ = try direct.connectNew(photo.id)
            return photo
        }
        func verify(_ slot: QuickSlot, _ expected: Design, _ label: String) throws {
            let reopened = Library(directory: direct.directory)
            let current = try reopened.links()
            check(current[slot] == expected.id, "stable link after restart")
            let row = try reopened.widgetIndex().selected(current[slot]?.uuidString)!
            for size in CardSize.allCases {
                let output = try Data(contentsOf: reopened.photo(row.frames[size.rawValue]!))
                check(output == payload(label)[size], "expected image data in each direct placement")
            }
        }
        let legacy = Design(title: "Старая фотография", layers: [Piece(.photo, asset: key)])
        try direct.save(legacy, photos: [key: data], frames: payload("legacy"))
        let oldLinks = try direct.links()
        check(oldLinks.unused == .first, "older projects remain intact without automatic assignment")
        let one = try addPhoto("gold")
        try verify(.first, one, "gold")
        let two = try addPhoto("wings")
        let originalLinks = try direct.links()
        check(one.title == "Фото 1" && two.title == "Фото 2" && one.id != two.id, "numbered independent creations")
        check(originalLinks.unused == .third, "third slot is next")
        let oldFormat = try JSONEncoder().encode(["first": one.id, "second": two.id])
        let oldFile = direct.directory.appendingPathComponent("QuickLinks-v1.json")
        try oldFormat.write(to: oldFile, options: .atomic)
        try direct.syncDisplay()
        check(try direct.links() == originalLinks, "two-slot data decodes with slot three empty")
        check(try Data(contentsOf: oldFile) == oldFormat, "2.0 links are read without rewriting")
        check(try direct.desktopData(.third, size: .medium) == nil, "no implicit migration of an arbitrary photo")
        try verify(.first, one, "gold")
        try verify(.second, two, "wings")
        let beforeTwo = try direct.widgetIndex().selected(two.id.uuidString)!.frames
        var replacement = one
        let now = UUID()
        replacement.layers[0].asset = now
        let reusable = try direct.unchangedFrames(for: replacement)
        check(reusable.isEmpty, "photo replacement invalidates every size of that photo only")
        try direct.save(replacement, photos: [now: data], frames: payload("purple"))
        try direct.removeUnusedPhotos()
        try verify(.first, one, "purple")
        try verify(.second, two, "wings")
        let afterTwo = try direct.widgetIndex().selected(two.id.uuidString)!.frames
        check(beforeTwo == afterTwo, "no file of second widget has been replaced")
        let extra = try addPhoto("extra")
        let linksAfterThree = try direct.links()
        check(linksAfterThree[.first] == one.id && linksAfterThree[.second] == two.id, "keep existing choices")
        check(linksAfterThree.slot(for: extra.id) == .third && linksAfterThree.unused == nil, "automatically assign third picture")
        try verify(.third, extra, "extra")
        do { try direct.connect(two.id, to: .third); fatalError("duplicate in slot 3") }
        catch LibraryIssue.duplicate { check(try direct.links() == linksAfterThree, "reject duplicate without touching slot 3") }
        let spare = try addPhoto("spare")
        check(try direct.links() == linksAfterThree, "fourth picture stays in the library")
        do { try direct.connect(two.id, to: .first); fatalError("duplicate quick slot accepted") }
        catch LibraryIssue.duplicate { check(true, "no sharing between numbered widgets") }
        try direct.delete(one.id)
        try direct.removeUnusedPhotos()
        _ = try addPhoto("after deletion")
        let linksLater = try direct.links()
        let recordLater = try direct.widgetIndex().selected(linksLater[.first]?.uuidString)
        check(linksLater == linksAfterThree && recordLater == nil, "deleted placement must stay empty across new saves")
        try verify(.second, two, "wings")
        try direct.connect(legacy.id, to: .first)
        try verify(.first, legacy, "legacy")
        try verify(.second, two, "wings")
        do { try direct.connect(one.id, to: .second); fatalError("missing target accepted") }
        catch LibraryIssue.missing { check(true, "deleted ID cannot be assigned") }
        let finalLinks = try direct.links()
        check(finalLinks[.first] == legacy.id && finalLinks[.second] == two.id, "invalid changes preserve both links")
        let beforeRefresh = try direct.records()
        let settingsFile = direct.directory.appendingPathComponent("QuickLinks-v1.json")
        let settings = try Data(contentsOf: settingsFile)
        for record in beforeRefresh where finalLinks.slot(for: record.design.id) != nil {
            let frameLabel = record.design.id == legacy.id ? "legacy" : (record.design.id == extra.id ? "extra" : "wings")
            try direct.save(record.design, photos: [:], frames: payload(frameLabel))
        }
        let afterRefresh = try direct.records()
        let settingsAfter = try Data(contentsOf: settingsFile)
        check(settingsAfter == settings, "refresh keeps byte-for-byte identical slot assignments")
        check(beforeRefresh.map(\.design) == afterRefresh.map(\.design), "refresh preserves design, order and original file IDs")
        for (old, saved) in zip(beforeRefresh, afterRefresh) {
            if finalLinks.slot(for: saved.design.id) == nil {
                check(old.frames == saved.frames, "untargeted project stays intact")
            } else {
                check(Set(old.frames.values).isDisjoint(with: Set(saved.frames.values)), "refresh generates all new sizes for pinned project")
            }
        }
        try direct.removeUnusedPhotos()
        try verify(.first, legacy, "legacy")
        try verify(.second, two, "wings")
        do {
            try direct.save(two, photos: [:], frames: [.small: Data([9])])
            fatalError("incomplete refresh accepted")
        } catch LibraryIssue.image {
            let afterFailed = try direct.records()
            check(afterFailed.map(\.frames) == afterRefresh.map(\.frames), "failed refresh leaves every published frame intact")
        }
        let migratedLinks = try Data(contentsOf: settingsFile)
        let catalog = direct.directory.appendingPathComponent("Catalog-v1.json")
        let migratedCatalog = try Data(contentsOf: catalog)
        try direct.syncDisplay()
        check(try Data(contentsOf: settingsFile) == migratedLinks, "migration preserves assignments")
        check(try Data(contentsOf: catalog) == migratedCatalog, "migration leaves originals as-is")
        func displayed(_ key: QuickSlot, _ name: String?) throws {
            for size in CardSize.allCases {
                let value = try direct.desktopData(key, size: size)
                check(value == name.flatMap { payload($0)[size] }, "independent desktop output for \(key), \(size)")
            }
        }
        let isolated = direct.directory.appendingPathComponent("Desktop-v2")
        func allThree(_ a: String?, _ b: String?, _ c: String?) throws {
            try displayed(.first, a)
            try displayed(.second, b)
            try displayed(.third, c)
        }
        check(QuickSlot.allCases.map(\.rawValue) == ["FormaPhotoOneV2", "FormaPhotoTwoV2", "FormaPhotoThreeV2"], "stable kinds")
        check(QuickSlot.allCases.map(\.title) == ["Виджет 1", "Виджет 2", "Виджет 3"], "numbered titles")
        check(try FileManager.default.contentsOfDirectory(atPath: isolated.path).count == 3, "publish only three slots")
        try allThree("legacy", "wings", "extra")
        // No project picker, catalog, or editor process required to read the three slots.
        try FileManager.default.removeItem(at: catalog)
        try FileManager.default.removeItem(at: settingsFile)
        try allThree("legacy", "wings", "extra")
        try migratedCatalog.write(to: catalog)
        try migratedLinks.write(to: settingsFile)
        try direct.save(legacy, photos: [:], frames: payload("green"))
        try direct.syncDisplay(changes: [legacy.id])
        try direct.removeUnusedPhotos()
        try allThree("green", "wings", "extra")
        let thirdPath = isolated.appendingPathComponent(QuickSlot.third.fileName)
        let firstPath = isolated.appendingPathComponent(QuickSlot.first.fileName)
        let secondPath = isolated.appendingPathComponent(QuickSlot.second.fileName)
        let firstBytes = try Data(contentsOf: firstPath)
        let secondBytes = try Data(contentsOf: secondPath)
        try direct.connect(spare.id, to: .third)
        try direct.syncDisplay(changes: [spare.id])
        try allThree("green", "wings", "spare")
        try direct.save(spare, photos: [:], frames: payload("grey"))
        try direct.syncDisplay(changes: [spare.id])
        try direct.removeUnusedPhotos()
        try allThree("green", "wings", "grey")
        check(try Data(contentsOf: firstPath) == firstBytes, "third update leaves first pointer untouched")
        check(try Data(contentsOf: secondPath) == secondBytes, "third update leaves second pointer untouched")
        try Data([0]).write(to: thirdPath, options: .atomic)
        do {
            _ = try direct.desktopData(.third, size: .medium)
            fatalError("broken pointer accepted")
        } catch is DecodingError { check(true, "corrupt third pointer detected") }
        try displayed(.first, "green")
        try displayed(.second, "wings")
        try direct.syncDisplay()
        try allThree("green", "wings", "grey")
        try direct.delete(spare.id)
        try direct.syncDisplay(changes: [spare.id])
        try direct.removeUnusedPhotos()
        try allThree("green", "wings", nil)
        let later = try addPhoto("later")
        try direct.syncDisplay()
        try allThree("green", "wings", nil)
        try direct.connect(later.id, to: .third)
        try direct.syncDisplay(changes: [later.id])
        try allThree("green", "wings", "later")
        try direct.connect(extra.id, to: .first)
        try direct.syncDisplay(changes: [extra.id])
        try allThree("extra", "wings", "later")
        try direct.deleteMany([extra.id, two.id])
        try direct.syncDisplay(changes: [extra.id, two.id])
        try allThree(nil, nil, "later")

        let undoDB = Library(directory: tmp.appendingPathComponent("Undo"))
        var actions = History(one)
        let oldPicture = one.layers[0].asset!
        try undoDB.save(one, photos: [oldPicture: data], frames: frames)
        actions.change(to: replacement)
        try undoDB.save(replacement, photos: [now: data], frames: frames)
        try undoDB.removeUnusedPhotos(keeping: actions.undoAssets)
        actions.undo()
        let oldData = try Data(contentsOf: undoDB.photo(actions.current.layers[0].asset!))
        check(oldData == data && actions.current == one, "old image remains available for undo")
        actions.redo()
        check(actions.current == replacement && actions.undoAssets.count == 2, "redo retains both assets")
        try undoDB.removeUnusedPhotos()
        check(!FileManager.default.fileExists(atPath: undoDB.photo(oldPicture).path), "closing releases history files")
        check(FileManager.default.fileExists(atPath: undoDB.photo(now).path), "current file persists after close")
        print("Forma: \(count) checks passed")
    }
}
