import Foundation
import EventKit

// Modelle und Prüfungen der Host-App: Kalender-Berechtigung, Erreichbarkeit der Datenquellen, Briefings im vollen Wortlaut.
// Die App ist nicht sandboxed: Was hier funktioniert, beweist NICHT, dass die Widget-Erweiterung (Sandbox) es auch darf.

// MARK: - Kalender-Berechtigung

/// Eine Zeile der Übersicht „Kalender im Widget“
struct KalenderZeile: Identifiable {
    let id: String
    let konto: String
    let name: String
    let typ: String
    /// `true`, wenn eine Regel aus KALENDER_AUSSCHLUSS den Kalender ausblendet
    let ausgeblendet: Bool
}

/// Fragt den Kalenderzugriff an und zeigt den Stand. Nur die App darf fragen: Erweiterungen können keine Abfrage anzeigen.
@MainActor
final class KalenderRecht: ObservableObject {
    @Published private(set) var status: EKAuthorizationStatus
    @Published private(set) var termine: Int? = nil
    @Published private(set) var kalender: [KalenderZeile] = []
    @Published private(set) var fehler: String? = nil
    private let speicher = EKEventStore()

    init() { status = EKEventStore.authorizationStatus(for: .event) }

    var erlaubt: Bool { status == .fullAccess }

    var text: String {
        switch status {
        case .fullAccess: return "Erlaubt"
        case .notDetermined: return "Noch nicht gefragt"
        case .denied: return "Abgelehnt"
        case .restricted: return "Durch eine Richtlinie gesperrt"
        case .writeOnly: return "Nur Schreiben erlaubt (Lesen fehlt)"
        @unknown default: return "Unbekannt"
        }
    }

    /// Nur für den Selbsttest (`--beispiel`): erfundene Kalender, damit die Übersicht ohne Freigabe gezeichnet werden kann
    func beispielDaten() {
        status = .fullAccess
        termine = 9
        kalender = [
            KalenderZeile(id: "1", konto: "Firma", name: "Kalender", typ: "Exchange", ausgeblendet: false),
            KalenderZeile(id: "2", konto: "Firma", name: "Feiertage in Deutschland", typ: "Exchange", ausgeblendet: true),
            KalenderZeile(id: "3", konto: "iCloud", name: "Privat", typ: "CalDAV", ausgeblendet: false),
            KalenderZeile(id: "4", konto: "iCloud", name: "Fernsehprogramm", typ: "abonniert", ausgeblendet: true),
            KalenderZeile(id: "5", konto: "Subscribed Calendars", name: "Deutsche Feiertage", typ: "abonniert", ausgeblendet: false),
        ]
    }

    func aktualisieren() {
        status = EKEventStore.authorizationStatus(for: .event)
        guard erlaubt else { termine = nil; kalender = []; return }
        let jetzt = Date()
        let bis = Calendar.current.date(byAdding: .day, value: 7, to: jetzt) ?? jetzt
        termine = speicher.events(matching: speicher.predicateForEvents(withStart: jetzt, end: bis, calendars: nil)).count
        kalender = speicher.calendars(for: .event).map { k in
            KalenderZeile(id: k.calendarIdentifier, konto: k.source?.title ?? "", name: k.title,
                          typ: Self.typName(k.type), ausgeblendet: KalenderAuswahl.ausgeschlossen(k))
        }
        .sorted { ($0.konto.lowercased(), $0.name.lowercased()) < ($1.konto.lowercased(), $1.name.lowercased()) }
    }

    private static func typName(_ t: EKCalendarType) -> String {
        switch t {
        case .local: return "lokal"
        case .calDAV: return "CalDAV"
        case .exchange: return "Exchange"
        case .subscription: return "abonniert"
        case .birthday: return "Geburtstage"
        @unknown default: return "?"
        }
    }

    func anfragen() async {
        fehler = nil
        do { _ = try await speicher.requestFullAccessToEvents() } catch { fehler = error.localizedDescription }
        aktualisieren()
    }
}

// MARK: - Datenquellen

struct Quelle: Identifiable {
    let id: String
    let name: String
    let fuer: String       // welche Widgets die Quelle brauchen
    let url: URL
}

struct Ergebnis {
    var ok: Bool
    var ms: Int?
    var detail: String
}

enum Quellen {
    private static func prometheus(_ abfrage: String) -> URL {
        var c = URLComponents(url: Konfiguration.nas(9090, "/api/v1/query"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "query", value: abfrage)]
        return c.url!
    }

    static var alle: [Quelle] {
        [
            Quelle(id: "lage", name: "Lage (Board)", fuer: "Lage-Ampel", url: Konfiguration.nas(7076, "/api/lage")),
            Quelle(id: "ops", name: "Betrieb der Rechner", fuer: "Infrastruktur-Puls", url: Konfiguration.nas(7070, "/ops.json")),
            Quelle(id: "status", name: "Dienste und Messwerte", fuer: "Infrastruktur-Puls", url: Konfiguration.nas(7070, "/status.json")),
            Quelle(id: "alarme", name: "Prometheus-Alarme", fuer: "Infrastruktur-Puls", url: Konfiguration.nas(9090, "/api/v1/alerts")),
            Quelle(id: "gpu", name: "Spark-GPU-Temperatur", fuer: "Infrastruktur-Puls", url: prometheus("nvidia_gpu_temperature_tlimit_celsius")),
            Quelle(id: "speedtest", name: "Speedtest", fuer: "Netz und Internet", url: Konfiguration.nas(7072, "/")),
            Quelle(id: "geraete", name: "Geräte im Netz", fuer: "Netz und Internet", url: Konfiguration.nas(7073, "/api/network")),
            Quelle(id: "wlan", name: "WLAN (Omada)", fuer: "Netz und Internet", url: Konfiguration.nas(7070, "/wlan.json")),
            Quelle(id: "lmstudio", name: "LM Studio (dieser Mac)", fuer: "KI-Werkstatt", url: Konfiguration.lmStudio.appendingPathComponent("api/v0/models")),
            Quelle(id: "vllm", name: "vLLM auf dem Spark", fuer: "KI-Werkstatt", url: Konfiguration.spark(8000, "/v1/models")),
            Quelle(id: "briefings", name: "Briefings", fuer: "Morgenbriefing", url: Konfiguration.nas(7071, "/briefings.json")),
            Quelle(id: "wetter", name: "Open-Meteo", fuer: "Wetter, Heute",
                   url: URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(Konfiguration.ortBreite)&longitude=\(Konfiguration.ortLaenge)&current=temperature_2m")!),
            Quelle(id: "dwd", name: "DWD-Warnungen (Brightsky)", fuer: "Wetter, Heute",
                   url: URL(string: "https://api.brightsky.dev/alerts?lat=\(Konfiguration.ortBreite)&lon=\(Konfiguration.ortLaenge)")!),
        ]
    }

    /// Prüft eine Quelle: Antwort 200 und lesbares JSON (außer dem Speedtest-Text, der auch JSON ist)
    static func pruefen(_ q: Quelle) async -> Ergebnis {
        let start = Date()
        do {
            let d = try await Abruf.daten(q.url, timeout: 6)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            guard (try? JSONSerialization.jsonObject(with: d)) != nil else {
                return Ergebnis(ok: false, ms: ms, detail: "Antwort ist kein JSON")
            }
            return Ergebnis(ok: true, ms: ms, detail: "\(max(1, d.count / 1024)) KB")
        } catch let e as URLError {
            let text: String
            switch e.code {
            case .timedOut: text = "Zeitüberschreitung"
            case .cannotConnectToHost, .cannotFindHost: text = "nicht erreichbar"
            case .notConnectedToInternet: text = "kein Netz"
            case .badServerResponse: text = "Antwort ungleich 200"
            default: text = e.localizedDescription
            }
            return Ergebnis(ok: false, ms: nil, detail: text)
        } catch {
            return Ergebnis(ok: false, ms: nil, detail: error.localizedDescription)
        }
    }

    /// Ergebnisordner der Messreihen: wie viele Läufe mit `results.jsonl` liegen dort (die App ist nicht sandboxed)
    static func messreihen() -> Ergebnis {
        let ordner = URL(fileURLWithPath: Konfiguration.messreihenOrdner, isDirectory: true)
        guard let inhalt = try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil) else {
            return Ergebnis(ok: false, ms: nil, detail: "Ordner nicht lesbar")
        }
        let n = inhalt.filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("results.jsonl").path) }.count
        return Ergebnis(ok: n > 0, ms: nil, detail: "\(n) Läufe")
    }
}

// MARK: - Briefings im vollen Wortlaut

struct Briefing: Decodable, Identifiable {
    let id: String
    let title: String
    let date: String?
    let updatedAt: String?
    let headline: String?
    let content: String

    var aktualisiert: Date? {
        guard let s = updatedAt else { return nil }
        let f = ISO8601DateFormatter()
        return f.date(from: s)
    }
}

enum BriefingQuelle {
    private struct Antwort: Decodable { let briefings: [String: Briefing] }

    /// Reihenfolge wie im Dashboard: KI und Tech, LLM, Hugging Face, Nahost, danach alles andere
    private static let reihenfolge = ["ki-tech", "llm", "huggingface", "nahost"]

    static func holen() async throws -> [Briefing] {
        let a: Antwort = try await Abruf.json(Konfiguration.nas(7071, "/briefings.json"), timeout: 8)
        return a.briefings.values.sorted {
            let i = reihenfolge.firstIndex(of: $0.id) ?? 99, j = reihenfolge.firstIndex(of: $1.id) ?? 99
            return i == j ? $0.id < $1.id : i < j
        }
    }
}
