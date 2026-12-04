import SwiftUI
import AppKit

// Host-App „Meine Widgets“. macOS-Widgets brauchen eine App als Hülle. Diese App hat zugleich ein kleines Fenster
// (Kalender-Freigabe, Prüfung der Datenquellen, Briefings im vollen Text) und nimmt Klicks der Widgets entgegen:
//
//   meine-widgets://kalender          öffnet die Kalender-App und beendet sich wieder (kein Fenster, kein Dock-Symbol bleibt)
//   meine-widgets://wetter            öffnet die Wetter-App
//   meine-widgets://werkstatt         öffnet LM Studio (Pfad: LM_STUDIO_APP in konfiguration.local)
//   meine-widgets://kalender-zugriff  Fenster, fragt die Kalender-Freigabe an, falls noch nicht entschieden
//   meine-widgets://briefing          Fenster mit den Briefings
//
// Die App ohne SwiftUI-App-Gerüst: so lässt sich ein URL-Aufruf auswerten, bevor irgendein Fenster erscheint.

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let nav = Navigation()
    private let recht = KalenderRecht()
    private let quellen = QuellenStand()
    private let briefings = BriefingStand()
    private var fenster: NSWindow?
    private var urlBehandelt = false
    private var selbsttestAktiv = false

    func applicationWillFinishLaunching(_ n: Notification) {
        // Das URL-Ereignis kommt kurz nach dem Start; der Handler muss vorher stehen
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(urlEreignis(_:mitAntwort:)),
                                                     forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        hauptmenue()
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--selbsttest"), args.count > i + 1 {
            selbsttestAktiv = true
            Task { await selbsttest(ziel: args[i + 1]) }
            return
        }
        // Kam kein URL-Aufruf, ist es ein normaler Start: Fenster zeigen
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, !self.urlBehandelt else { return }
            self.zeigeFenster()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !selbsttestAktiv }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { zeigeFenster() }
        return true
    }

    func windowWillClose(_ notification: Notification) { fenster = nil }

    // MARK: URLs

    @objc private func urlEreignis(_ e: NSAppleEventDescriptor, mitAntwort: NSAppleEventDescriptor) {
        guard let s = e.paramDescriptor(forKeyword: keyDirectObject)?.stringValue, let url = URL(string: s),
              url.scheme == "meine-widgets" else { return }
        urlBehandelt = true
        oeffne(url)
    }

    private func oeffne(_ url: URL) {
        switch url.host {
        case "kalender": app("/System/Applications/Calendar.app")
        case "wetter": app("/System/Applications/Weather.app")
        case "werkstatt": app(Konfiguration.lmStudioApp)
        case "kalender-zugriff":
            nav.reiter = .start
            zeigeFenster()
            if recht.status == .notDetermined { Task { await recht.anfragen() } }
        case "briefing":
            nav.reiter = .briefing
            zeigeFenster()
        default: zeigeFenster()
        }
    }

    /// Öffnet eine andere App; war kein Fenster offen, beendet sich diese App danach (sie war nur Vermittler)
    private func app(_ pfad: String) {
        let ziel = URL(fileURLWithPath: pfad)
        guard FileManager.default.fileExists(atPath: pfad) else { zeigeFenster(); return }
        NSWorkspace.shared.openApplication(at: ziel, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, _ in
            DispatchQueue.main.async { if self?.fenster == nil { NSApp.terminate(nil) } }
        }
    }

    // MARK: Fenster

    private func wurzel(scrollen: Bool = true) -> Hauptfenster {
        Hauptfenster(nav: nav, recht: recht, quellen: quellen, briefings: briefings, scrollen: scrollen)
    }

    private func zeigeFenster() {
        if let f = fenster {
            f.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let f = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 700),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        f.title = "Meine Widgets"
        f.titlebarAppearsTransparent = true
        f.titleVisibility = .hidden
        f.minSize = NSSize(width: 720, height: 520)
        f.isReleasedWhenClosed = false
        f.delegate = self
        f.contentView = NSHostingView(rootView: wurzel())
        f.center()
        f.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        fenster = f
        recht.aktualisieren()
        Task { await quellen.pruefen() }
        Task { await briefings.laden() }
    }

    private func hauptmenue() {
        let menue = NSMenu()
        let appItem = NSMenuItem()
        menue.addItem(appItem)
        let appMenue = NSMenu()
        appMenue.addItem(withTitle: "Meine Widgets beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenue
        let fensterItem = NSMenuItem()
        menue.addItem(fensterItem)
        let fensterMenue = NSMenu(title: "Fenster")
        fensterMenue.addItem(withTitle: "Schließen", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fensterMenue.addItem(withTitle: "Im Dock ablegen", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        fensterItem.submenu = fensterMenue
        NSApp.mainMenu = menue
        NSApp.windowsMenu = fensterMenue
    }

    // MARK: Selbsttest

    /// `MeineWidgets --selbsttest <bild.png> [--reiter start|quellen|briefing]`: prüft die Quellen, lädt die Briefings, zeichnet
    /// das Fenster in ein PNG und beendet die App. Prüft Abruf und Anzeige ohne Bildschirmaufnahme-Recht und ohne Fenster.
    private func selbsttest(ziel: String) async {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--reiter"), args.count > i + 1, let r = Reiter(rawValue: args[i + 1]) { nav.reiter = r }
        if args.contains("--beispiel") { recht.beispielDaten() } else { recht.aktualisieren() }
        await quellen.pruefen()
        await briefings.laden()
        let gut = quellen.ergebnisse.values.filter { $0.ok }.count
        print("Selbsttest: Quellen \(gut) von \(quellen.ergebnisse.count) erreichbar; Briefings \(briefings.liste.count); Kalender: \(recht.text)")
        for q in Quellen.alle {
            if let e = quellen.ergebnisse[q.id], !e.ok { print("  nicht ok: \(q.name) (\(e.detail))") }
        }
        let ansicht = wurzel(scrollen: false).frame(width: 920).frame(minHeight: 700)
            .environment(\.colorScheme, args.contains("--hell") ? .light : .dark)
        let renderer = ImageRenderer(content: ansicht)
        renderer.scale = 1
        if let bild = renderer.cgImage, let png = NSBitmapImageRep(cgImage: bild).representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: ziel))
            print("Bild geschrieben: \(ziel) (\(bild.width) × \(bild.height))")
        } else {
            print("Bild konnte nicht gezeichnet werden")
        }
        exit(0)
    }
}

@main
enum Start {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}
