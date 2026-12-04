import Foundation

// Netzabruf und Zwischenspeicher für alle Widgets. Die Widget-Erweiterung läuft in der Sandbox und darf nur
// ins Netz (Entitlement network.client); der Zwischenspeicher liegt im eigenen Container der Erweiterung.

enum Abruf {
    /// Gemeinsame Sitzung ohne Cache: Widgets sollen immer frische Werte holen
    private static let sitzung: URLSession = {
        let k = URLSessionConfiguration.ephemeral
        k.requestCachePolicy = .reloadIgnoringLocalCacheData
        k.waitsForConnectivity = false
        return URLSession(configuration: k)
    }()

    /// Rohdaten per GET, Antwort muss 200 sein
    static func daten(_ url: URL, timeout: TimeInterval = 8) async throws -> Data {
        var a = URLRequest(url: url)
        a.timeoutInterval = timeout
        a.cachePolicy = .reloadIgnoringLocalCacheData
        let (d, antwort) = try await sitzung.data(for: a)
        guard let h = antwort as? HTTPURLResponse, h.statusCode == 200 else { throw URLError(.badServerResponse) }
        return d
    }

    /// JSON per GET lesen und in den Typ umwandeln
    static func json<T: Decodable>(_ url: URL, als typ: T.Type = T.self, timeout: TimeInterval = 8) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await daten(url, timeout: timeout))
    }

    /// Beliebiges JSON als Wörterbuch (für Quellen mit wechselnder Form, zum Beispiel Prometheus)
    static func objekt(_ url: URL, timeout: TimeInterval = 8) async throws -> [String: Any] {
        let d = try await daten(url, timeout: timeout)
        guard let o = try JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw URLError(.cannotParseResponse) }
        return o
    }

    /// Antwortzeit in Millisekunden und Statuscode (für Erreichbarkeitsprüfungen), ohne Fehlerwurf
    static func ping(_ url: URL, timeout: TimeInterval = 4) async -> (ok: Bool, ms: Int?) {
        let start = Date()
        var a = URLRequest(url: url)
        a.timeoutInterval = timeout
        a.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (_, antwort) = try await sitzung.data(for: a)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            return ((antwort as? HTTPURLResponse).map { $0.statusCode < 500 } ?? false, ms)
        } catch {
            return (false, nil)
        }
    }
}

/// Letzter guter Stand je Widget, damit bei Netzausfall die zuletzt bekannten Werte mit „Offline“-Marke erscheinen
enum Zwischenspeicher {
    private static func datei(_ schluessel: String) -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("MeineWidgets", isDirectory: true)
            .appendingPathComponent(schluessel + ".json")
    }

    static func merken<T: Encodable>(_ wert: T, schluessel: String) {
        guard let f = datei(schluessel), let d = try? JSONEncoder().encode(wert) else { return }
        try? FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? d.write(to: f, options: .atomic)
    }

    /// Gemerkter Wert samt Zeitpunkt des Speicherns
    static func gemerkt<T: Decodable>(_ typ: T.Type, schluessel: String) -> (wert: T, stand: Date)? {
        guard let f = datei(schluessel), let d = try? Data(contentsOf: f), let w = try? JSONDecoder().decode(T.self, from: d) else { return nil }
        let stand = (try? FileManager.default.attributesOfItem(atPath: f.path)[.modificationDate] as? Date) ?? Date()
        return (w, stand)
    }
}
