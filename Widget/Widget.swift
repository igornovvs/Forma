import SwiftUI
import WidgetKit

// A snapshot and its timeline go through exactly the same photo path.
// A failed read is an explicit, usable screen, never a nil timeline.
private enum Desktop {
    static func frame(_ key: QuickSlot, _ context: TimelineProviderContext) -> FrameEntry {
        do {
            return try FrameEntry.read(Library.shared(), key: key, family: context.family,
                                       display: context.displaySize)
        } catch {
            if let problem = error as? CocoaError, problem.code == .fileReadNoPermission {
                return FrameEntry(image: nil, title: "Нет доступа к папке «Изображения»")
            }
            return FrameEntry(image: nil, title: "Откройте Forma и нажмите ⌘R")
        }
    }

    static func still(_ entry: FrameEntry) -> Timeline<FrameEntry> {
        Timeline(entries: [entry], policy: .never)
    }
}

private struct PinnedPhoto: TimelineProvider {
    let slot: QuickSlot
    func placeholder(in context: Context) -> FrameEntry { .guide(slot) }
    func getSnapshot(in context: Context, completion: @escaping (FrameEntry) -> Void) {
        let entry = Desktop.frame(slot, context)
        completion(context.isPreview && entry.image == nil ? .guide(slot) : entry)
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<FrameEntry>) -> Void) {
        completion(Desktop.still(Desktop.frame(slot, context)))
    }
}

@MainActor
private func makePinnedPhoto(_ slot: QuickSlot) -> some WidgetConfiguration {
        StaticConfiguration(kind: slot.rawValue, provider: PinnedPhoto(slot: slot)) { frame in
            FrameView(entry: frame)
        }
        .configurationDisplayName(Text(verbatim: slot.title))
        .description("Выберите снимок в Forma → Мои виджеты.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
        .containerBackgroundRemovable(false)
}

private struct FirstPhoto: Widget {
    var body: some WidgetConfiguration { makePinnedPhoto(.first) }
}

private struct SecondPhoto: Widget {
    var body: some WidgetConfiguration { makePinnedPhoto(.second) }
}

private struct ThirdPhoto: Widget {
    var body: some WidgetConfiguration { makePinnedPhoto(.third) }
}

@main
struct FormaWidgets: WidgetBundle {
    var body: some Widget {
        FirstPhoto()
        SecondPhoto()
        ThirdPhoto()
    }
}
