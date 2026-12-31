import AppKit
import SwiftUI
import WidgetKit
import UniformTypeIdentifiers

@MainActor
final class Editor: ObservableObject {
    @Published private(set) var history: History
    @Published private(set) var saved: [Design] = []
    @Published private(set) var photos: [UUID: NSImage] = [:]
    @Published private(set) var selected: UUID?
    @Published var face: CardSize = .large
    @Published var previewZoom = 1.0
    @Published var errorMessage: String?
    @Published var showingGuide = false
    @Published var showUpgradeTip = false
    @Published var showingLibrary = false
    @Published var savedToast = false
    @Published private(set) var assigned: [UUID: Int] = [:]
    @Published private(set) var sizes: [UUID: Int64] = [:]
    @Published private(set) var usageKnown = false
    @Published private(set) var previewFiles: [UUID: URL] = [:]
    private var db: Library?
    @Published private(set) var quick = QuickLinks()
    private var quickUsage: [QuickSlot: Int] = [:]

    func assignedCard(_ slot: QuickSlot) -> Design? {
        saved.first { $0.id == quick[slot] }
    }

    var slot: QuickSlot? { quick.slot(for: project.id) }
    var hint: String {
        if published {
            if dirty {
                return "«Обновить» изменит «\(slot?.title ?? project.title)». Чтобы оставить прежнее фото, нажмите «Сохранить отдельно»."
            }
            if let slot {
                return "На рабочем столе откройте «Изменить виджеты» → Forma → «\(slot.title)». Выберите любой размер."
            }
            return "Откройте «Мои виджеты» (⌘O) и выберите «\(project.title)» под нужным номером."
        }
        if project.layers.isEmpty && !saved.isEmpty {
            return "В «Моих виджетах» (⌘O) можно выбрать фото для каждого из трёх номеров."
        }
        if let next = quick.unused {
            return "После сохранения это фото появится в «\(next.title)». Для другой фотографии нажмите «Новый из фото»."
        }
        return "Макет сохранится в библиотеке. Чтобы показать его на рабочем столе, выберите номер в «Моих виджетах» (⌘O)."
    }
    func connect(_ card: Design, to slot: QuickSlot) {
        guard let db, quick[slot] != card.id else { return }
        if let old = assignedCard(slot) {
            let alert = NSAlert()
            alert.messageText = "Изменить «\(slot.title)»?"
            alert.informativeText = "Вместо «\(old.title)» будет показан макет «\(card.title)». Обе фотографии останутся в Forma."
            alert.addButton(withTitle: "Заменить")
            alert.addButton(withTitle: "Отмена").keyEquivalent = "\u{1b}"
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        do {
            let oldID = quick[slot]
            quick = try db.connect(card.id, to: slot)
            try db.syncDisplay(changes: [card.id])
            let count = quickUsage[slot, default: 0]
            if let oldID { assigned[oldID] = max(0, assigned[oldID, default: 0] - count) }
            assigned[card.id, default: 0] += count
            WidgetCenter.shared.reloadTimelines(ofKind: slot.rawValue)
        } catch { errorMessage = error.localizedDescription }
    }
    var published: Bool { saved.contains { $0.id == project.id } }
    var canSave: Bool { !project.layers.isEmpty && (dirty || !published) && db != nil }
    var saveLabel: String {
        if savedToast { return "Сохранено ✓" }
        if published { return dirty ? "Обновить" : "Сохранено" }
        return "Сохранить"
    }
    private var start: (UUID, Placement)?
    private var notification = 0
    private var opened: Design?

    var project: Design { history.current }
    var item: Piece? { project.layers.first { $0.id == selected } }
    var dirty: Bool { project != (saved.first(where: { $0.id == project.id }) ?? opened) }

    init() {
        history = History(Design())
        do {
            let storage = try Library.shared()
            saved = try storage.load()
            db = storage
            do { quick = try storage.links() } catch { errorMessage = "Не удалось прочитать привязки виджетов. Ваши фотографии сохранены." }
            show(Design.blank(among: saved))
        } catch {
            // In case of signing or catalog problems, never replace the real catalog with a fallback.
            db = nil
            show(Design.blank(among: []))
            errorMessage = error.localizedDescription
        }
    }

    // Build the small desktop index before the first WidgetKit refresh.
    // Migration preserves all layers, source images and assignments.
    func requestInitialRefresh() {
        let marker = "formaWidgetDisplayBuild"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "9"
        guard let db else { return }
        let migrated = UserDefaults.standard.string(forKey: marker) != build
        do {
            try db.syncDisplay()
        } catch {
            errorMessage = "Не удалось подготовить фото для рабочего стола. " + error.localizedDescription
            return
        }
        guard migrated else { return }
        if !saved.isEmpty {
            showUpgradeTip = true
            showingLibrary = true
        }
        WidgetCenter.shared.reloadAllTimelines()
        UserDefaults.standard.set(build, forKey: marker)
    }

    @Published private(set) var refreshing = false
    @Published private(set) var refreshSent = false

    // Manual refresh uses the saved designs, even if a different draft is open.
    // A previous publication stays readable until all three new frames are ready.
    func refreshWidgets() {
        guard let db, !refreshing else { return }
        refreshing = true
        refreshSent = false
        Task { @MainActor in
            defer { refreshing = false }
            var failed = 0
            do {
                let links = try db.links()
                let ids = Set(QuickSlot.allCases.compactMap { links[$0] })
                let designs = try db.load().filter { ids.contains($0.id) }
                for design in designs {
                    do {
                        try autoreleasepool {
                            let pictures = Pictures.images(for: design, in: db)
                            let frames = try CardPublisher.render(design, photos: pictures)
                            try db.save(design, photos: [:], frames: frames)
                        }
                    } catch { failed += 1 }
                }
                if failed > 0 {
                    errorMessage = "Не удалось пересобрать изображения для некоторых макетов (\(failed)). Прежние версии этих макетов сохранены."
                }
                if showingLibrary, let index = try? db.widgetIndex() {
                    for row in index.ordered where ids.contains(row.design.id) {
                        if let key = row.frames[CardSize.small.rawValue] { previewFiles[row.design.id] = db.photo(key) }
                    }
                }
                try db.syncDisplay()
            } catch { errorMessage = error.localizedDescription; return }
            WidgetCenter.shared.reloadAllTimelines()
            refreshSent = true
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            refreshSent = false
        }
    }

    // No names, identifiers, user paths or images are included in the report.
    func inspectDisplay() {
        guard let db else { errorMessage = LibraryIssue.group.localizedDescription; return }
        Task { @MainActor in
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
            let system = ProcessInfo.processInfo.operatingSystemVersion
            var lines = ["Forma \(version) · macOS \(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"]
            let widgets = try? await WidgetCenter.shared.currentConfigurations()
            let slots = QuickSlot.allCases
            if let widgets {
                let counts = slots.map { slot in
                    slot.title + " × " + String(widgets.filter { $0.kind == slot.rawValue }.count)
                }
                lines.append("В macOS — " + counts.joined(separator: ", "))
            } else {
                lines.append("macOS не вернула список установленных виджетов.")
            }
            do {
                let links = try db.links()
                let projects = try db.records()
                lines.append("Сохранено макетов — \(projects.count)")
                lines.append("Проверка в редакторе · малый / средний / большой")
                for slot in slots {
                    let title = slot.title
                    guard let id = links[slot] else { lines.append(title + " — фото не назначено"); continue }
                    guard projects.contains(where: { $0.design.id == id }) else {
                        lines.append(title + " — макет не найден")
                        continue
                    }
                    var results: [String] = []
                    for family: WidgetFamily in [.systemSmall, .systemMedium, .systemLarge] {
                        let result: String = try autoreleasepool {
                            let frame = try FrameEntry.read(db, key: slot, family: family)
                            return DisplayInspection.check(frame, family: family)
                        }
                        results.append(result)
                    }
                    lines.append(title + " — " + results.joined(separator: " / "))
                }
            } catch { lines.append("Ошибка чтения данных (\((error as NSError).code)).") }
            let report = lines.joined(separator: "\n")
            let panel = NSAlert()
            panel.messageText = "Проверка виджетов Forma"
            panel.informativeText = report + "\n\nПроверка показывает результат в редакторе. Отображение на рабочем столе проверяется отдельно."
            panel.addButton(withTitle: "Закрыть")
            panel.addButton(withTitle: "Скопировать отчёт")
            if panel.runModal() == .alertSecondButtonReturn {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(report, forType: .string)
            }
        }
    }

    private func show(_ p: Design) {
        opened = p
        history = History(p)
        selected = p.layers.first(where: { $0.type == .photo })?.id ?? p.layers.first?.id
        photos = Pictures.images(for: p, in: db)
        if p.assets.count != photos.count { errorMessage = LibraryIssue.missing.localizedDescription }
        face = .large
        previewZoom = 1
        savedToast = false
        start = nil
    }

    func select(_ id: UUID?) {
        guard id != selected else { return }
        history.finish()
        selected = id
        start = nil
    }
    func update(_ key: String = "", _ change: (inout Design) -> Void) {
        var p = project
        change(&p)
        guard p != project else { return }
        let assetChange = p.assets != project.assets
        history.change(to: p, key: key)
        if assetChange { reconcilePhotos() }
        savedToast = false
    }
    func alter(_ id: UUID, key: String = "", force: Bool = false, change: (inout Piece) -> Void) {
        guard let i = project.layers.firstIndex(where: { $0.id == id }), force || !project.layers[i].locked else { return }
        update(key.isEmpty ? "" : id.uuidString + key) { change(&$0.layers[i]) }
    }
    func value<T>(_ layer: Piece, _ path: WritableKeyPath<Piece, T>) -> Binding<T> {
        Binding(get: { self.project.layers.first(where: { $0.id == layer.id })?[keyPath: path] ?? layer[keyPath: path] },
                set: { v in self.alter(layer.id, key: String(describing: path)) { $0[keyPath: path] = v } })
    }
    func layout<T>(_ layer: Piece, _ path: WritableKeyPath<Placement, T>) -> Binding<T> {
        let size = face
        return Binding(get: { (self.project.layers.first(where: { $0.id == layer.id }) ?? layer)[size][keyPath: path] },
                       set: { v in self.alter(layer.id, key: String(describing: path) + size.rawValue) { $0[size][keyPath: path] = v } })
    }
    // Keep full-size bitmaps only for active layers and unsaved undo states.
    private func reconcilePhotos() {
        guard let db else { return }
        let visible = project.assets
        let live = history.undoAssets
        let old = photos.keys.filter { !visible.contains($0) }
        for id in old where !live.contains(id) || FileManager.default.fileExists(atPath: db.photo(id).path) {
            photos.removeValue(forKey: id)
        }
        for id in visible where photos[id] == nil {
            if let image = Pictures.read(db.photo(id), limit: 2048) { photos[id] = image }
            else { errorMessage = LibraryIssue.missing.localizedDescription }
        }
    }

    func undo() {
        let before = project.assets
        history.undo()
        if before != project.assets { reconcilePhotos() }
        syncSelection()
    }
    func redo() {
        let before = project.assets
        history.redo()
        if before != project.assets { reconcilePhotos() }
        syncSelection()
    }
    private func syncSelection() {
        if item == nil { selected = project.layers.first?.id }
        start = nil
        savedToast = false
    }
    func add(_ type: ItemType) {
        if type == .photo { choosePhoto(); return }
        let piece = Piece(type)
        update { $0.layers.insert(piece, at: 0) }
        select(piece.id)
    }
    func remove(_ id: UUID) {
        guard let layer = project.layers.first(where: { $0.id == id }), !layer.locked else { return }
        update { $0.layers.removeAll { $0.id == id } }
        syncSelection()
    }
    func clone(_ id: UUID) {
        var newID: UUID?
        update { newID = $0.duplicate(id) }
        if let newID { select(newID) }
    }
    func shift(_ id: UUID, _ step: Int) {
        guard let i = project.layers.firstIndex(where: { $0.id == id }) else { return }
        update { $0.move(id, to: i + step) }
    }
    func reorder(_ value: String, onto target: UUID) -> Bool {
        guard let id = UUID(uuidString: value), project.layers.contains(where: { $0.id == id && !$0.locked }),
              let i = project.layers.firstIndex(where: { $0.id == target }) else { return false }
        update { $0.move(id, to: i) }
        select(id)
        return true
    }
    func drag(_ id: UUID, by offset: CGSize, in size: CGSize) {
        select(id)
        guard let piece = item, !piece.locked, size.width > 0, size.height > 0 else { return }
        if start?.0 != id { history.finish(); start = (id, piece[face]) }
        guard let position = start?.1 else { return }
        alter(id, key: "drag") { layer in
            layer[self.face].move(from: position, dx: offset.width / size.width, dy: offset.height / size.height, photo: piece.type == .photo)
        }
    }
    func endDrag() { start = nil; history.finish() }
    func magnify(_ id: UUID, start initial: Double, scale: Double) {
        alter(id, key: "zoom") { $0[self.face].zoom = min(4, max(0.1, initial * scale)) }
    }

    func choosePhoto(replacing id: UUID? = nil, newProject: Bool = false) {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = false
        picker.allowsMultipleSelection = false
        picker.allowedContentTypes = [.image]
        picker.prompt = "Выбрать"
        if picker.runModal() == .OK, let url = picker.url { importPhoto(url, replacing: id, newProject: newProject) }
    }
    func importPhoto(_ url: URL, replacing id: UUID? = nil, newProject: Bool = false) {
        guard url.isFileURL else { errorMessage = LibraryIssue.image.localizedDescription; return }
        if let id, !project.layers.contains(where: { $0.id == id && $0.type == .photo && !$0.locked }) { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let image = Pictures.read(url, limit: 2048) else { errorMessage = LibraryIssue.image.localizedDescription; return }
        if newProject && (!project.layers.isEmpty || dirty || published) {
            guard mayLeave() else { return }
            showingLibrary = false
            show(Design.blank(among: saved))
        }
        let key = UUID()
        photos[key] = image
        if let id {
            alter(id) { $0.asset = key; $0.places.removeAll(); $0.visible = true }
            select(id)
        } else {
            let piece = Piece(.photo, asset: key)
            update {
                $0.layers.insert(piece, at: $0.layers.firstIndex(where: { $0.type == .photo }) ?? $0.layers.count)
            }
            select(piece.id)
        }
    }

    @discardableResult
    func save(asNew: Bool = false) -> Bool {
        guard let db else { errorMessage = LibraryIssue.group.localizedDescription; return false }
        guard !project.layers.isEmpty else { errorMessage = "Сначала добавьте фото или слой."; return false }
        let existing = saved.first { $0.id == project.id }
        if existing == project && !asNew { return true }
        var target = project
        if existing != nil && asNew {
            target = project.independentCopy(named: Design.nextName(among: saved), among: saved)
        } else if existing == nil {
            target.title = Design.pickerTitle(target.title, among: saved)
        }
        let isUpdate = existing?.id == target.id
        do {
            var buffers: [UUID: Data] = [:]
            for id in target.assets where id != Design.examplePhoto && !FileManager.default.fileExists(atPath: db.photo(id).path) {
                guard let image = photos[id] else { throw LibraryIssue.missing }
                buffers[id] = try Pictures.png(image)
            }
            let reuse: [CardSize: UUID] = isUpdate ? try db.unchangedFrames(for: target) : [:]
            let changed = CardSize.allCases.filter { reuse[$0] == nil }
            let frames = try CardPublisher.render(target, photos: photos, sizes: changed)
            saved = try db.save(target, photos: buffers, frames: frames, reusing: reuse)
            if target.id != project.id {
                // Undo must not ever cross into the original project's identity.
                history = History(target)
                opened = target
                photos = photos.filter { target.assets.contains($0.key) }
            } else if target.title != project.title {
                update { $0.title = target.title }
            }
            history.finish()
            if !isUpdate {
                do { quick = try db.connectNew(target.id) }
                catch { errorMessage = "Не удалось назначить фото. Откройте «Мои виджеты» и выберите его вручную." }
            }
            do { try db.syncDisplay(changes: [target.id]) }
            catch {
                errorMessage = "Макет сохранён. Не удалось опубликовать фото. " + error.localizedDescription
                return true
            }
            if !isUpdate || !changed.isEmpty {
                if let slot = quick.slot(for: target.id) {
                    WidgetCenter.shared.reloadTimelines(ofKind: slot.rawValue)
                }
            }
            notification += 1
            let nonce = notification
            savedToast = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
                if self?.notification == nonce { self?.savedToast = false }
            }
            return true
        } catch { errorMessage = error.localizedDescription; return false }
    }
    func mayLeave() -> Bool {
        guard dirty else { return true }
        let alert = NSAlert()
        alert.messageText = "Сохранить изменения в «\(project.title)»?"
        alert.informativeText = "При выходе без сохранения последние правки будут потеряны."
        alert.addButton(withTitle: published ? "Обновить" : "Сохранить")
        alert.addButton(withTitle: "Отмена").keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "Не сохранять")
        switch alert.runModal() { case .alertFirstButtonReturn: return save(); case .alertThirdButtonReturn: return true; default: return false }
    }
    func create() {
        guard mayLeave() else { return }
        showingLibrary = false
        show(Design.blank(among: saved))
    }
    func load(_ project: Design) {
        guard self.project.id != project.id else { showingLibrary = false; return }
        guard mayLeave() else { return }
        showingLibrary = false
        show(project)
    }
    func copyProject() {
        guard mayLeave(), let original = saved.first(where: { $0.id == project.id }) else { return }
        let copy = original.independentCopy(named: Design.nextName(among: saved), among: saved)
        showingLibrary = false
        show(copy)
        opened = nil
    }
    func refreshUsage() async {
        if let store = db {
            let urls = await Task.detached(priority: .userInitiated) { () -> [UUID: URL] in
                guard let index = try? store.widgetIndex() else { return [:] }
                var files: [UUID: URL] = [:]
                for row in index.ordered {
                    if let image = row.frames[CardSize.small.rawValue] { files[row.design.id] = store.photo(image) }
                }
                return files
            }.value
            guard !Task.isCancelled else { return }
            previewFiles = urls
            let bytes = await Task.detached(priority: .utility) { (try? store.diskUsage()) ?? [:] }.value
            guard !Task.isCancelled else { return }
            sizes = bytes
        }
        do {
            let widgets = try await WidgetCenter.shared.currentConfigurations()
            var counts: [UUID: Int] = [:]
            var quickCounts: [QuickSlot: Int] = [:]
            for w in widgets {
                if let slot = QuickSlot(rawValue: w.kind) {
                    quickCounts[slot, default: 0] += 1
                    if let id = quick[slot] { counts[id, default: 0] += 1 }
                }
            }
            quickUsage = quickCounts
            assigned = counts
            usageKnown = true
        } catch { usageKnown = false }
    }

    func exportPNG() {
        let picker = NSSavePanel()
        picker.allowedContentTypes = [.png]
        picker.canCreateDirectories = true
        picker.nameFieldStringValue = project.title + " — " + face.title + ".png"
        picker.prompt = "Экспортировать"
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do {
            let frames = try CardPublisher.render(project, photos: photos, sizes: [face])
            guard let data = frames[face] else { throw LibraryIssue.image }
            try data.write(to: url, options: .atomic)
        } catch { errorMessage = error.localizedDescription }
    }

    func deleteProjects(_ ids: Set<UUID>) -> Bool {
        let matches = saved.filter { ids.contains($0.id) }
        guard let db, let first = matches.first else { return false }
        let alert = NSAlert()
        alert.messageText = matches.count == 1 ? "Удалить «\(first.title)»?" : "Удалить выбранные макеты (\(matches.count))?"
        let inUse = matches.reduce(0) { $0 + (assigned[$1.id] ?? 0) }
        var detail = "Отменить действие нельзя. Исходные файлы в Finder останутся на месте."
        if ids.contains(project.id) && dirty { detail += " Несохранённые правки текущего макета будут потеряны." }
        if inUse > 0 { detail += " Эти макеты выбраны в виджетах (\(inUse))." }
        detail += " Размещённые виджеты останутся на рабочем столе. Им можно назначить другой макет."
        alert.informativeText = detail
        alert.addButton(withTitle: "Отмена").keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "Удалить").hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else { return false }
        do {
            saved = try db.deleteMany(ids)
            try db.syncDisplay(changes: ids)
            if ids.contains(project.id) { show(Design.blank(among: saved)) }
            try? db.removeUnusedPhotos(keeping: history.undoAssets)
            for id in ids { sizes.removeValue(forKey: id); previewFiles.removeValue(forKey: id) }
            for key in ids {
                if let slot = quick.slot(for: key) { WidgetCenter.shared.reloadTimelines(ofKind: slot.rawValue) }
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
    func finishSession() { try? db?.removeUnusedPhotos() }
}
