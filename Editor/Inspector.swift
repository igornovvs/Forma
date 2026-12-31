import SwiftUI
import AppKit

struct RangeRow: View {
    let title: String
    @Binding var number: Double
    let range: ClosedRange<Double>
    var normal: Double = 0
    var percent = false
    init(_ title: String, _ number: Binding<Double>, _ range: ClosedRange<Double>, normal: Double = 0, percent: Bool = false) {
        self.title = title
        self._number = number
        self.range = range
        self.normal = normal
        self.percent = percent
    }
    var body: some View {
        let amount = Int(((number - normal) * 100).rounded())
        VStack(spacing: 3) {
            HStack {
                Text(title)
                Spacer()
                Text((amount > 0 && !percent ? "+" : "") + String(amount) + (percent ? " %" : ""))
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: $number, in: range, step: 0.01).accessibilityLabel(title)
        }.font(.system(size: 12))
    }
}

struct Inspector: View {
    @ObservedObject var model: Editor
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.item?.type.title ?? "Виджет").font(.title3.bold())
                Spacer()
                if let p = model.item {
                    Button {
                        model.alter(p.id) { piece in
                            var restored = Piece(piece.type, asset: piece.asset)
                            restored.text = piece.text; restored.name = piece.name
                            restored.fixedDate = piece.fixedDate; restored.zoneID = piece.zoneID
                            restored.id = piece.id; restored.visible = piece.visible
                            piece = restored
                        }
                    } label: { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(.plain).disabled(p.locked).help("Сбросить настройки этого слоя во всех размерах")
                }
            }.frame(height: 48).padding(.horizontal, 18)
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    if let p = model.item {
                        if p.locked {
                            Button("Снять блокировку") { model.alter(p.id, force: true) { $0.locked = false } }
                        }
                        VStack(alignment: .leading, spacing: 14) {
                            if p.type == .photo { photoControls(p) } else { textControls(p) }
                            Divider()
                            RangeRow("Непрозрачность", model.value(p, \.opacity), 0...1, percent: true)
                            if p.type != .photo {
                                TextField("Имя слоя", text: model.value(p, \.name))
                                    .textFieldStyle(.roundedBorder).help("Имя в списке слоёв")
                                Button("Вернуть на место") {
                                    model.alter(p.id) { $0.places.removeValue(forKey: model.face.rawValue) }
                                }.controlSize(.small)
                            }
                        }.disabled(p.locked).id(p.id)
                        Divider()
                    } else {
                        Text("Добавьте фото или выберите слой, чтобы настроить его.").foregroundStyle(.secondary)
                        Button("Выбрать фото…") { model.choosePhoto() }
                        Divider()
                    }
                    ColorPicker("Фон виджета", selection: Binding(get: { model.project.background.color }, set: { v in
                        model.update("background") { $0.background = RGB(v) }
                    }), supportsOpacity: false)
                }.padding(.horizontal, 18).padding(.bottom, 24)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.44))
    }

    @ViewBuilder private func photoControls(_ layer: Piece) -> some View {
        if let key = layer.asset, let image = model.photos[key] {
            Color.clear.frame(height: 126)
                .overlay { Image(nsImage: image).resizable().scaledToFill() }
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        Button { model.choosePhoto(replacing: layer.id) } label: {
            Label("Заменить фото", systemImage: "photo").frame(maxWidth: .infinity)
        }.controlSize(.large)
        if model.published {
            Button { model.save(asNew: true) } label: {
                Label("Сохранить отдельно", systemImage: "plus.square.on.square").frame(maxWidth: .infinity)
            }.help("Создать независимый макет с текущими правками ⇧⌘S")
        }
        Divider()
        Text("Кадрирование").font(.headline)
        Picker("Кадрирование", selection: model.layout(layer, \.fill)) {
            Text("Заполнить").tag(true)
            Text("Вписать").tag(false)
        }.labelsHidden().pickerStyle(.segmented)
        RangeRow("Масштаб", model.layout(layer, \.zoom), 0.10...4, percent: true)
        Divider()
        HStack {
            Button("По центру") {
                model.alter(layer.id) {
                    $0[model.face].x = 0.5
                    $0[model.face].y = 0.5
                }
            }
            Button("Сбросить кадр") {
                model.alter(layer.id) { $0.places.removeValue(forKey: model.face.rawValue) }
            }
        }.controlSize(.small)
        Text("Перетащите фото в области просмотра, чтобы выбрать кадр.")
            .font(.caption).foregroundStyle(.secondary)
        Text("Коррекция").font(.headline)
        RangeRow("Яркость", model.value(layer, \.brightness), -1...1)
        RangeRow("Контраст", model.value(layer, \.contrast), 0...2, normal: 1)
        RangeRow("Насыщенность", model.value(layer, \.saturation), 0...2, normal: 1)
    }

    @ViewBuilder private func textControls(_ layer: Piece) -> some View {
        if layer.type == .text {
            TextEditor(text: model.value(layer, \.text))
                .font(.body).padding(7).frame(height: 96)
                .scrollContentBackground(.hidden)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
        } else if layer.type == .date {
            Picker("Формат", selection: model.value(layer, \.dateStyle)) {
                Text("12 августа").tag(0)
                Text("среда, 12 августа").tag(1)
                Text("12.08.2026").tag(2)
                Text("12 августа 2026").tag(3)
            }
            DatePicker("Дата", selection: model.value(layer, \.fixedDate), displayedComponents: .date)
                .environment(\.timeZone, TimeZone(identifier: layer.zoneID) ?? .current)
                .environment(\.locale, Locale(identifier: "ru_RU"))
            Text("Дата останется такой, как вы её задали.").foregroundStyle(.secondary).font(.caption)
        } else {
            Picker("Формат", selection: model.value(layer, \.dateStyle)) {
                Text("24 часа").tag(0)
                Text("12 часов").tag(1)
            }
            DatePicker("Время", selection: model.value(layer, \.fixedDate), displayedComponents: .hourAndMinute)
                .environment(\.timeZone, TimeZone(identifier: layer.zoneID) ?? .current)
                .environment(\.locale, Locale(identifier: "ru_RU"))
            Text("Время служит подписью и остаётся фиксированным.").font(.caption).foregroundStyle(.secondary)
        }
        Divider()
        Picker("Шрифт", selection: model.value(layer, \.font)) {
            Text("Системный").tag(0)
            Text("С засечками").tag(1)
            Text("Скруглённый").tag(2)
            Text("Моноширинный").tag(3)
        }
        RangeRow("Размер шрифта", model.value(layer, \.letterSize), 0.03...0.45, percent: true)
            .help("В процентах от высоты виджета")
        RangeRow("Масштаб", model.layout(layer, \.zoom), 0.1...4, percent: true)
        ColorPicker("Цвет текста", selection: Binding(get: { layer.ink.color }, set: { color in
            model.alter(layer.id, key: "ink") { $0.ink = RGB(color) }
        }), supportsOpacity: false)
        Toggle("Полужирный", isOn: model.value(layer, \.bold))
        Toggle("Тень", isOn: model.value(layer, \.shadow))
    }
}

struct Layers: View {
    @ObservedObject var model: Editor
    @State private var hovered: UUID?
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Слои").font(.title3.bold())
                Spacer()
                Menu {
                    ForEach(ItemType.allCases) { type in
                        Button { model.add(type) } label: { Label(type.title, systemImage: type.symbol) }
                    }
                } label: { Image(systemName: "plus").font(.system(size: 16)) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Добавить слой")
            }.padding(.horizontal, 15).frame(height: 48)
            ScrollView {
                VStack(spacing: 3) {
                    ForEach(model.project.layers) { layer in row(layer) }
                    if model.project.layers.isEmpty {
                        Text("Нажмите +, чтобы добавить слой.").foregroundStyle(.secondary).padding(12)
                    }
                }.padding(.horizontal, 8)
            }
            Divider()
            HStack(spacing: 15) {
                Button { if let p = model.item { model.alter(p.id, force: true) { $0.locked.toggle() } } }
                    label: { Image(systemName: model.item?.locked == true ? "lock.fill" : "lock.open") }
                    .help("Заблокировать или разблокировать")
                Spacer()
                Button { if let p = model.item { model.clone(p.id) } } label: { Image(systemName: "square.on.square") }.help("Дублировать слой")
                Button { if let p = model.item { model.remove(p.id) } } label: { Image(systemName: "trash") }
                    .disabled(model.item?.locked == true).help("Удалить слой")
            }.font(.system(size: 15)).buttonStyle(.plain).disabled(model.item == nil).padding(15)
        }.background(Color(nsColor: .controlBackgroundColor).opacity(0.72))
    }

    private func row(_ layer: Piece) -> some View {
        let active = layer.id == model.selected
        return HStack(spacing: 7) {
            Image(systemName: "circle.grid.2x3.fill").font(.system(size: 11)).foregroundStyle(.secondary)
            if let id = layer.asset, let image = model.photos[id] {
                Image(nsImage: image).resizable().scaledToFill().frame(width: 24, height: 24).clipShape(RoundedRectangle(cornerRadius: 5))
            } else {
                Image(systemName: layer.type.symbol).font(.system(size: 16)).frame(width: 24)
            }
            Text(layer.name.isEmpty ? layer.type.title : layer.name).lineLimit(1).fontWeight(active ? .semibold : .regular)
            Spacer(minLength: 0)
            if layer.locked { Image(systemName: "lock.fill").font(.caption) }
            Button { model.alter(layer.id, force: true) { $0.visible.toggle() } }
                label: { Image(systemName: layer.visible ? "eye" : "eye.slash").frame(width: 20) }
                .buttonStyle(.plain).help(layer.visible ? "Скрыть" : "Показать")
        }
        .padding(.horizontal, 9).frame(height: 46).contentShape(Rectangle())
        .background(Color.accentColor.opacity(active ? 0.16 : 0), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor.opacity(hovered == layer.id ? 1 : 0)))
        .onTapGesture { model.select(layer.id) }
        .draggable(layer.id.uuidString)
        .dropDestination(for: String.self) { values, _ in
            model.reorder(values.first ?? "", onto: layer.id)
        } isTargeted: { hovering in
            if hovering { hovered = layer.id } else if hovered == layer.id { hovered = nil }
        }
        .contextMenu {
            Button("Дублировать") { model.clone(layer.id) }
            Button(layer.locked ? "Разблокировать" : "Заблокировать") { model.alter(layer.id, force: true) { $0.locked.toggle() } }
            Button("Выше") { model.shift(layer.id, -1) }.disabled(layer.locked || model.project.layers.first?.id == layer.id)
            Button("Ниже") { model.shift(layer.id, 1) }.disabled(layer.locked || model.project.layers.last?.id == layer.id)
            Divider()
            Button("Удалить", role: .destructive) { model.remove(layer.id) }.disabled(layer.locked)
        }
    }
}
