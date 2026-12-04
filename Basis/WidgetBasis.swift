import WidgetKit
import SwiftUI

// Gemeinsamer Unterbau der Widgets: ein Eintrag mit Daten, Stand und Offline-Marke, und ein Provider, der holt, merkt und
// bei Netzausfall den letzten guten Stand zeigt. Jedes Widget gibt nur an, wie es seine Daten lädt.

struct Eintrag<D>: TimelineEntry {
    let date: Date
    /// Geladene (oder zuletzt gemerkte) Daten, `nil` nur beim allerersten Start ohne Netz
    let daten: D?
    /// Zeitpunkt, zu dem die Daten geholt wurden
    let stand: Date?
    /// `true`, wenn der Abruf scheiterte und der letzte gemerkte Stand gezeigt wird
    let offline: Bool
}

struct DatenProvider<D: Codable>: TimelineProvider {
    /// Name der Zwischenspeicher-Datei, eindeutig je Widget
    let schluessel: String
    /// Soll-Abstand bis zum nächsten Abruf (das System taktet ohnehin selbst, etwa alle 15 bis 20 Minuten)
    let minuten: Int
    /// Erfundene Beispieldaten für Galerie und Platzhalter
    let beispiel: D
    /// Holt frische Daten; wirft bei Fehlern
    let laden: () async throws -> D
    /// Zusätzliche Zeitpunkte, zu denen die Ansicht neu gezeichnet werden soll, ohne neu zu laden
    /// (zum Beispiel Beginn und Ende von Terminen). Parameter: die Daten und der Zeitpunkt des Abrufs.
    var zeitpunkte: (D, Date) -> [Date] = { _, _ in [] }

    func placeholder(in context: Context) -> Eintrag<D> {
        Eintrag(date: Date(), daten: beispiel, stand: nil, offline: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (Eintrag<D>) -> Void) {
        if context.isPreview { completion(placeholder(in: context)); return }
        Task { completion(await holen()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Eintrag<D>>) -> Void) {
        Task {
            let basis = await holen()
            var eintraege = [basis]
            if let d = basis.daten {
                for z in zeitpunkte(d, basis.date).filter({ $0 > basis.date }).sorted().prefix(40) {
                    eintraege.append(Eintrag(date: z, daten: d, stand: basis.stand, offline: basis.offline))
                }
            }
            completion(Timeline(entries: eintraege, policy: .after(Date().addingTimeInterval(Double(minuten) * 60))))
        }
    }

    private func holen() async -> Eintrag<D> {
        do {
            let d = try await laden()
            Zwischenspeicher.merken(d, schluessel: schluessel)
            return Eintrag(date: Date(), daten: d, stand: Date(), offline: false)
        } catch {
            let alt = Zwischenspeicher.gemerkt(D.self, schluessel: schluessel)
            return Eintrag(date: Date(), daten: alt?.wert, stand: alt?.stand, offline: true)
        }
    }
}

extension WidgetFamily {
    /// Größe, wie die Ansichten sie unterscheiden (nicht unterstützte Familien fallen auf „mittel“)
    var groesse: Groesse {
        switch self {
        case .systemSmall: return .klein
        case .systemLarge: return .gross
        case .systemExtraLarge: return .extraGross
        default: return .mittel
        }
    }
}
