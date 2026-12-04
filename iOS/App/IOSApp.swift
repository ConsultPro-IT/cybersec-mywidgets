import SwiftUI
import UIKit

// App „Meine Widgets“ für iPhone und iPad. iOS-Widgets brauchen eine App als Hülle; diese App ist zugleich die Stelle für
// die Kalender-Freigabe, die Prüfung der Datenquellen und den vollen Text der Briefings.
// Klicks der Widgets kommen als URL an:
//   meine-widgets://kalender-zugriff   Start-Reiter, fragt die Kalender-Freigabe an
//   meine-widgets://briefing           Briefings
//   cybersec-lagebild://uebersicht|systeme|netz   öffnet das Lagebild im Browser (die Mac-Fenster gibt es hier nicht)
//   meine-widgets://kalender           öffnet die Kalender-App

@MainActor
final class IOSZustand: ObservableObject {
    enum Reiter: Int { case start = 0, quellen, briefing }

    @Published var reiter: Reiter = .start
    let recht = KalenderRecht()
    let quellen = QuellenStand()
    let briefings = BriefingStand()

    func starten() async {
        recht.aktualisieren()
        async let q: () = quellen.pruefen()
        async let b: () = briefings.laden()
        _ = await (q, b)
    }

    func oeffne(_ url: URL) {
        switch url.host {
        case "kalender-zugriff":
            reiter = .start
            recht.aktualisieren()
            if recht.status == .notDetermined { Task { await recht.anfragen() } }
        case "briefing":
            reiter = .briefing
        case "uebersicht", "systeme", "netz":
            UIApplication.shared.open(Konfiguration.nas(7073, "/"))
        case "kalender":
            if let u = URL(string: "calshow://") { UIApplication.shared.open(u) }
        default:
            break
        }
    }
}

@main
struct MeineWidgetsIOSApp: App {
    @StateObject private var zustand = IOSZustand()

    var body: some Scene {
        WindowGroup {
            IOSHaupt(zustand: zustand)
                .onOpenURL { zustand.oeffne($0) }
                .task { await zustand.starten() }
        }
    }
}
