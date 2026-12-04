import SwiftUI

// Zustand der App-Ansichten, gemeinsam für das Fenster am Mac und die App auf iPhone und iPad.

/// Stand der Quellenprüfung
@MainActor
final class QuellenStand: ObservableObject {
    @Published var ergebnisse: [String: Ergebnis] = [:]
    @Published var messreihen: Ergebnis? = nil
    @Published var laeuft = false
    @Published var geprueft: Date? = nil

    func pruefen() async {
        guard !laeuft else { return }
        laeuft = true
        defer { laeuft = false; geprueft = Date() }
        messreihen = Quellen.messreihen()
        await withTaskGroup(of: (String, Ergebnis).self) { gruppe in
            for q in Quellen.alle { gruppe.addTask { (q.id, await Quellen.pruefen(q)) } }
            for await (id, e) in gruppe { ergebnisse[id] = e }
        }
    }
}

@MainActor
final class BriefingStand: ObservableObject {
    @Published var liste: [Briefing] = []
    @Published var auswahl: String? = nil
    @Published var fehler: String? = nil
    @Published var geladen = false

    var aktuell: Briefing? { liste.first { $0.id == auswahl } ?? liste.first }

    func laden() async {
        do {
            liste = try await BriefingQuelle.holen()
            fehler = nil
            if auswahl == nil || !liste.contains(where: { $0.id == auswahl }) { auswahl = liste.first?.id }
        } catch {
            fehler = "Briefings nicht erreichbar"
        }
        geladen = true
    }
}
