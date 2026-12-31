import AppKit
import SwiftUI

struct Workspace: View {
    @ObservedObject var model: Editor
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button { model.showingLibrary = true } label: { Label("Мои виджеты", systemImage: "square.grid.2x2") }
                    .help("Открыть, назначить или удалить макет ⌘O")
                Text(model.project.layers.isEmpty ? "Новое фото" : model.project.title)
                    .font(.headline).lineLimit(1).truncationMode(.middle)
                    .help("Имя в списке макетов. На фотографии оно не появится.")
                if model.dirty { Circle().fill(.secondary).frame(width: 6, height: 6).help("Есть несохранённые изменения") }
                Spacer()
                Button { model.choosePhoto(newProject: true) } label: {
                    Label("Новый из фото", systemImage: "photo.badge.plus")
                }.help("Открыть файл в новом макете ⌘I")
                Button { model.create() } label: { Image(systemName: "plus.square") }
                    .buttonStyle(.plain).help("Пустой макет ⌘N")
                Button { model.exportPNG() } label: { Image(systemName: "square.and.arrow.up") }
                    .buttonStyle(.plain).help("Сохранить PNG ⌘E")
                Button { model.showingGuide = true } label: { Image(systemName: "questionmark.circle") }
                    .buttonStyle(.plain).help("Как добавить виджет на рабочий стол")
                Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(.plain).disabled(!model.history.canUndo).help("Отменить ⌘Z")
                Button { model.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                    .buttonStyle(.plain).disabled(!model.history.canRedo).help("Повторить ⇧⌘Z")
                Divider().frame(height: 19)
                Button { model.save() } label: {
                    Text(model.saveLabel).fontWeight(.semibold).frame(minWidth: 86)
                }.controlSize(.large).buttonStyle(.borderedProminent).disabled(!model.canSave).help("Сохранить виджет ⌘S")
            }
            .padding(.leading, 86).padding(.trailing, 17).frame(height: 54)
            Divider()
            GeometryReader { geo in
                HStack(spacing: 0) {
                    Inspector(model: model).frame(width: max(260, min(330, geo.size.width * 0.27)))
                    Divider()
                    Layers(model: model).frame(width: max(178, min(226, geo.size.width * 0.17)))
                    Divider()
                    PreviewPanel(model: model)
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea(.container, edges: .top)
        .sheet(isPresented: $model.showingGuide) { Guide() }
        .sheet(isPresented: $model.showingLibrary) { ProjectList(model: model) }
        .alert("Forma", isPresented: Binding(get: { model.errorMessage != nil && !model.showingLibrary },
                                            set: { if !$0 { model.errorMessage = nil } })) {
            Button("Закрыть") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }
}

struct PreviewPanel: View {
    @ObservedObject var model: Editor
    @State private var dropping = false
    @State private var zoomOrigin: Double?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Предпросмотр").font(.title3.bold())
                Spacer()
                Button { model.previewZoom = max(0.4, model.previewZoom - 0.1) } label: { Image(systemName: "minus.magnifyingglass") }
                    .disabled(model.previewZoom < 0.41)
                Button { model.previewZoom = 1 } label: { Text("\(Int((model.previewZoom * 100).rounded())) %").monospacedDigit().frame(minWidth: 42) }
                    .help("Вписать в окно")
                Button { model.previewZoom = min(2, model.previewZoom + 0.1) } label: { Image(systemName: "plus.magnifyingglass") }
                    .disabled(model.previewZoom > 1.99)
            }.buttonStyle(.plain).frame(height: 48).padding(.horizontal, 20)
            GeometryReader { g in
                let aspect = model.face.aspect
                let w = max(60, min(g.size.width - 68, (g.size.height - 44) * aspect)) * model.previewZoom
                let h = w / aspect
                ZStack {
                    Canvas { context, canvas in
                        var dots = Path()
                        for y in stride(from: 6.0, to: Double(canvas.height), by: 14) {
                            for x in stride(from: 6.0, to: Double(canvas.width), by: 14) {
                                dots.addEllipse(in: CGRect(x: x, y: y, width: 1.6, height: 1.6))
                            }
                        }
                        context.fill(dots, with: .color(.secondary.opacity(0.23)))
                    }.allowsHitTesting(false)
                    ScrollView([.vertical, .horizontal], showsIndicators: false) {
                        Artwork(project: model.project, size: model.face, photos: model.photos, editor: model, selection: model.selected)
                            .frame(width: w, height: h)
                            .coordinateSpace(name: "artwork")
                            .clipShape(RoundedRectangle(cornerRadius: h * (model.face == .large ? 0.102 : 0.143), style: .continuous))
                            .shadow(color: .black.opacity(0.18), radius: 11, y: 6)
                            .overlay {
                                if model.project.layers.isEmpty {
                                    Button { model.choosePhoto() } label: {
                                        VStack(spacing: 8) {
                                            Image(systemName: "photo.badge.plus").font(.largeTitle)
                                            Text("Выбрать фото").font(.headline)
                                            Text("или перетащить из Finder").font(.callout)
                                        }.foregroundStyle(.white).padding(10)
                                    }.buttonStyle(.plain)
                                }
                            }
                            .simultaneousGesture(MagnifyGesture()
                                .onChanged { gesture in
                                    guard let layer = model.item else { return }
                                    if zoomOrigin == nil { zoomOrigin = layer[model.face].zoom }
                                    model.magnify(layer.id, start: zoomOrigin ?? 1, scale: gesture.magnification)
                                }
                                .onEnded { _ in zoomOrigin = nil; model.endDrag() })
                            .padding(18)
                            .frame(minWidth: g.size.width, minHeight: g.size.height)
                    }
                    if dropping {
                        RoundedRectangle(cornerRadius: 16).stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [6]))
                            .padding(6).allowsHitTesting(false)
                    }
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first, url.isFileURL else { return false }
                model.importPhoto(url, newProject: model.published)
                return true
            } isTargeted: { dropping = $0 }
            Text(model.refreshSent ? "Запрос на обновление отправлен в macOS." : (model.refreshing ? "Обновляем виджеты…" : model.hint))
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .lineLimit(3).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 20)
            HStack(spacing: 1) {
                ForEach(CardSize.allCases) { size in thumbnail(size) }
            }
            .padding(3).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
            .padding(.top, 5).padding(.bottom, 14)
        }
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.24))
    }

    private func thumbnail(_ size: CardSize) -> some View {
        let active = model.face == size
        let h: CGFloat = size == .large ? 40 : 27
        return Button {
            model.face = size
            model.previewZoom = 1
            model.endDrag()
        } label: {
            HStack(spacing: 8) {
                Artwork(project: model.project, size: size, photos: model.photos)
                    .frame(width: h * size.aspect, height: h)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                Text(size.title).font(.system(size: 12, weight: active ? .semibold : .regular))
            }
            .foregroundStyle(active ? Color.accentColor : Color.primary)
            .padding(.horizontal, 10).frame(height: 49)
            .background(Color.accentColor.opacity(active ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.accentColor.opacity(active ? 0.95 : 0)))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help("Своё положение и масштаб слоёв для каждого размера")
    }
}

struct ProjectList: View {
    @ObservedObject var model: Editor
    @State private var marked: Set<UUID> = []
    @State private var search = ""
    var filtered: [Design] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.saved.filter { term.isEmpty || $0.title.localizedCaseInsensitiveContains(term) }
    }
    private func toggle(_ id: UUID) {
        if marked.contains(id) { marked.remove(id) } else { marked.insert(id) }
    }
    private func remove(_ ids: Set<UUID>) {
        if model.deleteProjects(ids) { marked.subtract(ids) }
    }
    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("Мои виджеты").font(.title2.bold())
                Text(String(model.saved.count)).font(.title3).foregroundStyle(.secondary)
                Spacer()
                Button { model.refreshWidgets() } label: {
                    Label(model.refreshSent ? "Запрос отправлен" : "Обновить виджеты", systemImage: model.refreshSent ? "checkmark" : "arrow.clockwise")
                }.disabled(model.refreshing).help("Повторно подготовить сохранённые фотографии для рабочего стола ⌘R")
                Button { model.create() } label: { Label("Новый", systemImage: "plus") }.buttonStyle(.borderedProminent)
            }
            HStack(spacing: 12) {
                ForEach(QuickSlot.allCases) { slot in quickCard(slot) }
            }
            if model.showUpgradeTip {
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: "rectangle.on.rectangle.angled").foregroundStyle(Color.accentColor)
                    Text("Вместо «Выбор фото» добавьте на рабочий стол «Виджет 3». Выберите для него фото в меню выше. Виджеты 1 и 2 из версии 2.0 можно оставить.")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button { model.showUpgradeTip = false } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("Скрыть подсказку")
                }.padding(.horizontal, 4)
            }
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Найти по названию", text: $search).textFieldStyle(.roundedBorder)
                Button(marked.isEmpty ? "Выбрать все" : "Снять выделение") {
                    marked = marked.isEmpty ? Set(filtered.map(\.id)) : []
                }.disabled(filtered.isEmpty && marked.isEmpty)
            }
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(filtered) { item in cardRow(item) }
                }.padding(6)
            }
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                if filtered.isEmpty {
                    Text(model.saved.isEmpty ? "Здесь появятся сохранённые виджеты." : "Совпадений нет").foregroundStyle(.secondary)
                }
            }
            if let message = model.errorMessage {
                HStack {
                    Text(message).foregroundStyle(.red)
                    Button("Скрыть") { model.errorMessage = nil }
                }
            }
            HStack {
                if marked.isEmpty {
                    Button("Создать копию текущего") { model.copyProject() }.disabled(!model.saved.contains { $0.id == model.project.id })
                    Text("Нажмите на фотографию, чтобы открыть её").font(.caption).foregroundStyle(.secondary)
                } else {
                    Button(role: .destructive) { remove(marked) } label: {
                        Label("Удалить выбранные (\(marked.count))", systemImage: "trash")
                    }
                }
                Spacer()
                Button("Закрыть") { model.showingLibrary = false }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20).frame(width: 748, height: 540)
        .onChange(of: search) { _, _ in marked.removeAll() }
        .task { await model.refreshUsage() }
    }

    private func slotColor(_ slot: QuickSlot) -> Color {
        switch slot {
        case .first: return .blue
        case .second: return .teal
        case .third: return .purple
        }
    }

    private func quickCard(_ slot: QuickSlot) -> some View {
        let photo = model.assignedCard(slot)
        let tint = slotColor(slot)
        return HStack(spacing: 10) {
            if let photo {
                Button { model.load(photo) } label: {
                    CardThumb(file: model.previewFiles[photo.id])
                }.buttonStyle(.plain).help("Открыть для редактирования")
            } else {
                Image(systemName: "photo.badge.plus")
                    .font(.title2).foregroundStyle(tint)
                    .frame(width: 52, height: 52)
                    .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 7))
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(slot.title).font(.headline)
                Menu {
                    if model.saved.isEmpty {
                        Text("Сначала сохраните фото")
                    }
                    ForEach(model.saved) { card in
                        Button {
                            model.connect(card, to: slot)
                        } label: {
                            if card.id == photo?.id { Label(card.title, systemImage: "checkmark") }
                            else { Text(verbatim: card.title) }
                        }.disabled(model.quick.slot(for: card.id) != nil)
                    }
                } label: {
                    Text(photo?.title ?? "Выбрать фото…").lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(minWidth: 0, maxWidth: .infinity).help(photo?.title ?? "Закрепить сохранённое фото за этим виджетом")
            }
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
    }

    private func cardRow(_ card: Design) -> some View {
        HStack(spacing: 12) {
            Button { toggle(card.id) } label: {
                Image(systemName: marked.contains(card.id) ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(marked.contains(card.id) ? Color.accentColor : Color.secondary)
            }.buttonStyle(.plain).help("Выбрать для удаления")
            Button { model.load(card) } label: {
                HStack(spacing: 12) {
                    CardThumb(file: model.previewFiles[card.id])
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(card.title).font(.headline).lineLimit(1)
                            if let slot = model.quick.slot(for: card.id) {
                                Text(slot.title).font(.caption.weight(.medium))
                                    .foregroundStyle(slotColor(slot))
                            }
                            if card.id == model.project.id {
                                Image(systemName: "pencil").foregroundStyle(Color.accentColor)
                            }
                        }
                        HStack(spacing: 8) {
                            if let bytes = model.sizes[card.id] {
                                Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                                    .help("Включая фотографии, общие для нескольких макетов")
                            }
                            if let count = model.assigned[card.id], count > 0 {
                                Label("Используется × \(count)", systemImage: "macwindow").foregroundStyle(Color.accentColor)
                            }
                        }.font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button { remove([card.id]) } label: { Image(systemName: "trash") }.buttonStyle(.plain).help("Удалить макет")
        }
        .padding(9)
        .background(Color.accentColor.opacity(marked.contains(card.id) ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct CardThumb: View {
    let file: URL?
    @State private var thumbnail: NSImage?
    var body: some View {
        Group {
            if let thumbnail { Image(nsImage: thumbnail).resizable().scaledToFill() }
            else { Image(systemName: "photo").foregroundStyle(.secondary) }
        }
        .frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 7))
        .task(id: file) {
            thumbnail = nil
            guard let file else { return }
            let small = await Task.detached(priority: .utility) { Pictures.bitmap(file, limit: 112) }.value
            if let small, !Task.isCancelled {
                thumbnail = NSImage(cgImage: small, size: NSSize(width: small.width, height: small.height))
            }
        }
    }
}

struct Guide: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Отдельное фото для каждого виджета").font(.title2.bold())
            Text("1. Нажмите «Новый из фото» (⌘I), выберите файл и сохраните макет (⌘S). Повторите для других снимков.")
            Text("2. Откройте «Мои виджеты» (⌘O). В трёх меню сверху выберите по одному макету для каждого нужного номера.")
            Text("3. На рабочем столе откройте «Изменить виджеты» → Forma и добавьте нужные номера. Размеры могут совпадать.")
            Text("Как заменить снимок").font(.headline)
            Text("Выберите другой макет под нужным номером. Чтобы поменять фото в текущем макете, нажмите на миниатюру, затем «Заменить фото» → «Обновить».")
            Text("Копии одного номера показывают один снимок. В библиотеке можно хранить больше трёх макетов. После настройки можно закрыть Forma.")
                .foregroundStyle(.secondary)
            HStack { Spacer(); Button("Понятно") { dismiss() }.keyboardShortcut(.defaultAction) }
        }.padding(24).frame(width: 460).fixedSize(horizontal: false, vertical: true)
    }
}
