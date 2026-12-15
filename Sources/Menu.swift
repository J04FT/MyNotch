import AppKit

// The small menu bar icon: Settings, show/hide the notch, Quit.
final class MenuBar: NSObject, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

    override init() {
        super.init()
        let image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "MyNotch")
        image?.isTemplate = true
        item.button?.image = image
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        add(menu, "Settings…", #selector(showSettings), key: ",")
        add(menu, "Show notch", #selector(toggleNotch)).state = model.islandOn ? .on : .off
        add(menu, "Check for Updates…", #selector(checkUpdates))
        add(menu, "Welcome Tour…", #selector(showWelcome))
        add(menu, "Join the Discord…", #selector(openDiscord))
        if model.prompterOn { add(menu, "Stop Teleprompter", #selector(stopPrompter)) }
        menu.addItem(.separator())
        add(menu, "Quit MyNotch", #selector(quit), key: "q")
    }

    @discardableResult
    func add(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        menu.addItem(i)
        return i
    }

    func say(_ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = text
        a.runModal()
    }

    @objc func showSettings() { SettingsWindow.show() }
    @objc func toggleNotch() { model.setIsland(!model.islandOn) }
    @objc func checkUpdates() { Updater.shared.checkFromMenu() }
    @objc func showWelcome() { WelcomeWindow.shared.open() }
    @objc func openDiscord() { if let u = URL(string: discordURL) { NSWorkspace.shared.open(u) } }
    @objc func stopPrompter() { Prompter.shared.stop() }
    @objc func quit() { NSApp.terminate(nil) }
}
