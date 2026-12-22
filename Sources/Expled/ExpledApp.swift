import AppKit
import SwiftUI

@main
@MainActor
final class ExpledLauncher {
    static let delegate = ExpledAppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class ExpledAppDelegate: NSObject, NSApplicationDelegate {
    private var mainWindow: NSWindow?
    private let viewModel = ExpledViewModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        createAndShowMainWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            createAndShowMainWindow()
        } else {
            mainWindow?.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func createAndShowMainWindow() {
        if let existing = mainWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let contentView = ContentView(viewModel: viewModel)
            .preferredColorScheme(.dark)

        let hostingController = NSHostingController(rootView: contentView)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Expled — Navegador 3D"
        window.minSize = NSSize(width: 980, height: 640)
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(calibratedRed: 0.07, green: 0.08, blue: 0.10, alpha: 1.0)
        window.contentViewController = hostingController
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)

        self.mainWindow = window
        NSApp.activate(ignoringOtherApps: true)
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App Menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Expled")
        appMenu.addItem(
            withTitle: "Salir de Expled",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // File Menu
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "Archivo")

        let newFile = NSMenuItem(title: "Nuevo archivo...", action: #selector(menuNewFile), keyEquivalent: "n")
        newFile.target = self
        fileMenu.addItem(newFile)

        let newFolder = NSMenuItem(title: "Nueva carpeta...", action: #selector(menuNewFolder), keyEquivalent: "N")
        newFolder.keyEquivalentModifierMask = [.command, .shift]
        newFolder.target = self
        fileMenu.addItem(newFolder)

        fileMenu.addItem(.separator())

        let saveItem = NSMenuItem(title: "Guardar en editor", action: #selector(menuSaveEditor), keyEquivalent: "s")
        saveItem.target = self
        fileMenu.addItem(saveItem)

        fileMenu.addItem(.separator())

        let reloadItem = NSMenuItem(title: "Recargar carpeta", action: #selector(menuReload), keyEquivalent: "r")
        reloadItem.target = self
        fileMenu.addItem(reloadItem)

        let resetCam = NSMenuItem(title: "Centrar cámara 3D", action: #selector(menuResetCamera), keyEquivalent: "0")
        resetCam.target = self
        fileMenu.addItem(resetCam)

        let mapItem = NSMenuItem(title: "Alternar Mapa 3D (Desde arriba)", action: #selector(menuToggleMap), keyEquivalent: "m")
        mapItem.keyEquivalentModifierMask = [.command, .shift]
        mapItem.target = self
        fileMenu.addItem(mapItem)

        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // Standard Edit Menu (so TextField & TextEditor support Cmd+C/V/X/A/Z)
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edición")
        editMenu.addItem(withTitle: "Deshacer", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Rehacer", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cortar", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copiar", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Pegar", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Seleccionar todo", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // Window Menu
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Ventana")
        windowMenu.addItem(withTitle: "Minimizar", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Cerrar ventana", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }

    @objc private func menuNewFile() {
        viewModel.activeModal = .newFile
    }

    @objc private func menuNewFolder() {
        viewModel.activeModal = .newFolder
    }

    @objc private func menuSaveEditor() {
        viewModel.saveEditorChanges()
    }

    @objc private func menuReload() {
        viewModel.reloadCurrentLayer()
    }

    @objc private func menuResetCamera() {
        viewModel.resetCamera()
    }

    @objc private func menuToggleMap() {
        viewModel.toggleCameraMode()
    }
}
