import AppKit
import SwiftUI

@main
@MainActor
final class FormaDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private lazy var editor = Editor()
    private var approvedClose = false

    static func main() {
        let app = NSApplication.shared
        let delegate = FormaDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()
        let visible = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1280, height: 800)
        let size = CGSize(width: min(1190, visible.width - 30), height: min(758, visible.height - 30))
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "Forma"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        let host = NSHostingView(rootView: Workspace(model: editor))
        host.sizingOptions = []
        window.contentView = host
        window.minSize = NSSize(width: 900, height: 560)
        window.center()
        window.setFrameAutosaveName("Forma.Workspace")
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        editor.requestInitialRefresh()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard editor.mayLeave() else { return false }
        approvedClose = true
        return true
    }
    func windowWillClose(_ notification: Notification) {
        // A colour panel must not keep an otherwise closed app running.
        NSColorPanel.shared.orderOut(nil)
        if approvedClose { DispatchQueue.main.async { NSApp.terminate(nil) } }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        (approvedClose || editor.mayLeave()) ? .terminateNow : .terminateCancel
    }
    func applicationWillTerminate(_ notification: Notification) { editor.finishSession() }

    private func installMenu() {
        let bar = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let item = NSMenuItem()
            let submenu = NSMenu(title: title)
            item.submenu = submenu
            bar.addItem(item)
            return submenu
        }
        let app = menu("Forma")
        app.addItem(withTitle: "О программе Forma", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Скрыть Forma", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Завершить Forma", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = menu("Файл")
        file.addItem(withTitle: "Новый виджет", action: #selector(newCard), keyEquivalent: "n").target = self
        file.addItem(withTitle: "Мои виджеты…", action: #selector(openCards), keyEquivalent: "o").target = self
        file.addItem(withTitle: "Обновить виджеты", action: #selector(refreshCards), keyEquivalent: "r").target = self
        file.addItem(withTitle: "Новый из фото…", action: #selector(addPhoto), keyEquivalent: "i").target = self
        file.addItem(withTitle: "Сохранить", action: #selector(saveCard), keyEquivalent: "s").target = self
        let saveNew = file.addItem(withTitle: "Сохранить отдельно", action: #selector(saveCopy), keyEquivalent: "s")
        saveNew.keyEquivalentModifierMask = [.command, .shift]
        saveNew.target = self
        file.addItem(withTitle: "Экспортировать PNG…", action: #selector(exportImage), keyEquivalent: "e").target = self
        file.addItem(.separator())
        file.addItem(withTitle: "Закрыть", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = menu("Правка")
        edit.addItem(withTitle: "Отменить", action: #selector(undo), keyEquivalent: "z").target = self
        let redoItem = edit.addItem(withTitle: "Повторить", action: #selector(redo), keyEquivalent: "z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        redoItem.target = self
        edit.addItem(.separator())
        edit.addItem(withTitle: "Вырезать", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Скопировать", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Вставить", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Выделить всё", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let help = menu("Справка")
        help.addItem(withTitle: "Проверить виджеты…", action: #selector(inspectWidgets), keyEquivalent: "").target = self
        help.addItem(withTitle: "Как добавить виджет", action: #selector(guide), keyEquivalent: "?").target = self
        NSApp.mainMenu = bar
    }
    @objc private func newCard() { if window?.attachedSheet == nil { editor.create() } }
    @objc private func openCards() { if window?.attachedSheet == nil { editor.showingLibrary = true } }
    @objc private func refreshCards() { if window?.attachedSheet == nil || editor.showingLibrary { editor.refreshWidgets() } }
    @objc private func addPhoto() { if window?.attachedSheet == nil { editor.choosePhoto(newProject: true) } }
    @objc private func exportImage() { if window?.attachedSheet == nil { editor.exportPNG() } }
    @objc private func saveCard() { if window?.attachedSheet == nil { editor.save() } }
    @objc private func saveCopy() { if window?.attachedSheet == nil { editor.save(asNew: true) } }
    @objc private func undo() { if window?.attachedSheet == nil { editor.undo() } }
    @objc private func redo() { if window?.attachedSheet == nil { editor.redo() } }
    @objc private func inspectWidgets() { editor.inspectDisplay() }
    @objc private func guide() { if window?.attachedSheet == nil { editor.showingGuide = true } }
}
