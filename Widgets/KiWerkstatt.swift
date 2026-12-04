import WidgetKit
import SwiftUI
import os

// Widget „KI-Werkstatt“: was gerade auf dem Mac (LM Studio) und auf dem Spark (vLLM) läuft, und wie die letzte Messreihe des Harness ausging.
//
// Quellen (nur lesend, ohne Anmeldung):
//   Mac    GET <LM Studio>/api/v0/models          geladene Modelle samt Kontext. Ist LM Studio aus, ist das kein Fehler, nur eine Lücke.
//   Spark  GET <Spark>:8000/v1/models und /metrics (Prometheus-Text, nur wenige Zähler werden ausgewertet, nichts davon wird gespeichert)
//   Reihe  Dateien <Konfiguration.messreihenOrdner>/<JJJJMMTT-HHMMSS>/results.jsonl
//
// „Letzte Messreihe“ heißt hier wie in evals/aggregate.py: Die Messreihe läuft in Etappen (ein Modell nach dem anderen, einzelne
// Aufgaben nach einer Korrektur erneut). Je (Modell, Aufgabe) zählt deshalb der NEUESTE Ordner, der diese Aufgabe für dieses Modell
// enthält; dessen Wiederholungen ergeben das Urteil der Aufgabe:
//   stabil      = alle Wiederholungen bestanden
//   wackelig    = ein Teil bestanden (Aufgaben, die mal bestehen und mal nicht)
//   durchgefallen = keine bestanden
// Je Modell gezeigt wird „stabile Aufgaben von gemessenen Aufgaben“ und das Datum des neuesten Laufs dieses Modells.
//
// Die Erweiterung läuft in der Sandbox und liest den Ordner nur über die Ausnahme `files.home-relative-path.read-only` (build.sh), mit
// dem absoluten Pfad aus der Konfiguration (NSHomeDirectory() zeigte in der Sandbox auf den Container). Schlägt das Lesen fehl, fällt
// nur dieser Teil aus („Messreihe nicht lesbar“); der Grund steht im Protokoll:
//   log show --last 1h --predicate 'category == "werkstatt"'

private let werkstattLog = Logger(subsystem: Konfiguration.kennung, category: "werkstatt")

// MARK: - Daten

struct WerkstattModell: Codable {
    var id: String
    var typ: String
    var quantisierung: String?
    var geladen: Bool
    /// Geladener Kontext (nur bei geladenen Modellen)
    var kontext: Int?
    var maximal: Int
}

struct WerkstattMac: Codable {
    var modelle: [WerkstattModell]
}

struct WerkstattSpark: Codable {
    var modell: String?
    var maximalerKontext: Int?
    var laufend: Double
    var wartend: Double
    /// 0…1
    var kvCache: Double
    var promptTokens: Double
    var generierteTokens: Double
    /// Zahl der abgeschlossenen Anfragen seit dem Start (nil, wenn der Zähler fehlt)
    var anfragenGesamt: Double? = nil
    /// 0…1, Anteil der Treffer im Präfix-Cache (nil, wenn der Zähler fehlt)
    var praefixTreffer: Double?
}

struct WerkstattReiheModell: Codable {
    var alias: String
    /// Urteil je Aufgabe, nach Aufgabenname sortiert: 0 stabil, 1 wackelig, 2 durchgefallen
    var aufgaben: [Int]
    var datum: Date
    /// Kennungen der Aufgaben in derselben Reihenfolge (zum Beispiel „04-log-analysis“)
    var namen: [String]? = nil

    /// Nummern der Aufgaben mit dem Urteil: „04“, „05“ (Teil der Kennung vor dem ersten Bindestrich)
    func nummern(urteil: Int) -> [String] {
        guard let namen else { return [] }
        return zip(namen, aufgaben).filter { $0.1 == urteil }.map { String($0.0.split(separator: "-").first ?? Substring($0.0)) }
    }

    var stabil: Int { aufgaben.filter { $0 == 0 }.count }
    var wackelig: Int { aufgaben.filter { $0 == 1 }.count }
    var durchgefallen: Int { aufgaben.filter { $0 == 2 }.count }
}

struct WerkstattReihe: Codable {
    var modelle: [WerkstattReiheModell]
}

/// Jede Teilquelle darf fehlen (`nil` = nicht erreichbar beziehungsweise nicht lesbar), der Rest wird trotzdem gezeigt.
struct KiWerkstattDaten: Codable {
    var mac: WerkstattMac?
    var spark: WerkstattSpark?
    var reihe: WerkstattReihe?
}

// MARK: - Quelle

/// Was es auf der jeweiligen Plattform gibt: Am Mac LM Studio auf 127.0.0.1 und der Messreihen-Ordner des Harness; auf iPhone und iPad
/// nur der Spark (und LM Studio, wenn LM_STUDIO_URL_MOBIL eine erreichbare Adresse nennt). Fehlende Teile werden nicht angezeigt.
enum KiWerkstattPlattform {
    #if os(iOS) || KI_MOBIL
    static var macURL: URL { Konfiguration.lmStudioMobil ?? Konfiguration.lmStudio }
    static var zeigeMac: Bool { Konfiguration.lmStudioMobil != nil }
    static let zeigeReihe = false
    #else
    static var macURL: URL { Konfiguration.lmStudio }
    static let zeigeMac = true
    static let zeigeReihe = true
    #endif
}

enum KiWerkstattQuelle {
    static func laden() async throws -> KiWerkstattDaten {
        async let m = macOderNichts()
        async let s = spark()
        let reihe = KiWerkstattPlattform.zeigeReihe ? messreihe() : nil
        let d = KiWerkstattDaten(mac: await m, spark: await s, reihe: reihe)
        // Nichts erreichbar und nichts lesbar: als Fehler melden, dann zeigt das Widget den gemerkten Stand mit Offline-Marke
        if d.mac == nil && d.spark == nil && d.reihe == nil { throw URLError(.cannotConnectToHost) }
        return d
    }

    // Mac: LM Studio

    private static func macOderNichts() async -> WerkstattMac? { KiWerkstattPlattform.zeigeMac ? await mac() : nil }

    private struct LMAntwort: Decodable {
        struct Eintrag: Decodable {
            let id: String
            let type: String?
            let quantization: String?
            let state: String?
            let loaded_context_length: Int?
            let max_context_length: Int?
        }
        let data: [Eintrag]
    }

    static func mac() async -> WerkstattMac? {
        guard let a = try? await Abruf.json(KiWerkstattPlattform.macURL.appendingPathComponent("api/v0/models"), als: LMAntwort.self, timeout: 4) else {
            return nil
        }
        let modelle = a.data.map {
            WerkstattModell(id: $0.id, typ: $0.type ?? "llm", quantisierung: $0.quantization, geladen: $0.state == "loaded",
                            kontext: $0.loaded_context_length, maximal: $0.max_context_length ?? $0.loaded_context_length ?? 0)
        }
        return WerkstattMac(modelle: modelle)
    }

    // Spark: vLLM

    private struct VLLMModelle: Decodable {
        struct Eintrag: Decodable { let id: String; let max_model_len: Int? }
        let data: [Eintrag]
    }

    static func spark() async -> WerkstattSpark? {
        guard let rohdaten = try? await Abruf.daten(Konfiguration.spark(8000, "/metrics"), timeout: 5),
              let text = String(data: rohdaten, encoding: .utf8) else { return nil }
        let modelle = try? await Abruf.json(Konfiguration.spark(8000, "/v1/models"), als: VLLMModelle.self, timeout: 5)
        let zaehler = metrikSummen(text, namen: [
            "vllm:num_requests_running", "vllm:num_requests_waiting", "vllm:kv_cache_usage_perc",
            "vllm:prompt_tokens_total", "vllm:generation_tokens_total",
            "vllm:prefix_cache_hits_total", "vllm:prefix_cache_queries_total", "vllm:request_success_total",
        ])
        let anfragen = zaehler["vllm:prefix_cache_queries_total"] ?? 0
        return WerkstattSpark(
            modell: modelle?.data.first?.id,
            maximalerKontext: modelle?.data.first?.max_model_len,
            laufend: zaehler["vllm:num_requests_running"] ?? 0,
            wartend: zaehler["vllm:num_requests_waiting"] ?? 0,
            kvCache: min(1, max(0, zaehler["vllm:kv_cache_usage_perc"] ?? 0)),
            promptTokens: zaehler["vllm:prompt_tokens_total"] ?? 0,
            generierteTokens: zaehler["vllm:generation_tokens_total"] ?? 0,
            anfragenGesamt: zaehler["vllm:request_success_total"],
            praefixTreffer: anfragen > 0 ? (zaehler["vllm:prefix_cache_hits_total"] ?? 0) / anfragen : nil)
    }

    /// Summiert je gesuchter Metrik alle Zeilen `name{…} wert` des Prometheus-Textes (mehrere Engines ergeben eine Summe).
    static func metrikSummen(_ text: String, namen: [String]) -> [String: Double] {
        var summen: [String: Double] = [:]
        for zeile in text.split(separator: "\n") where zeile.hasPrefix("vllm:") {
            for name in namen where zeile.hasPrefix(name + "{") || zeile.hasPrefix(name + " ") {
                if let letzter = zeile.split(separator: " ").last, let w = Double(letzter) { summen[name, default: 0] += w }
            }
        }
        return summen
    }

    // Messreihe des Harness

    private static let ordnerName = try! NSRegularExpression(pattern: "^[0-9]{8}-[0-9]{6}$")
    private static let ordnerDatum: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }()

    /// Reihenfolge der Modelle wie im Harness (qwen, 27b, oss), danach alphabetisch
    private static func modellRang(_ alias: String) -> String {
        let bekannt = ["qwen", "27b", "oss"]
        return (bekannt.firstIndex(of: alias).map { String($0) } ?? "9") + alias
    }

    static func messreihe() -> WerkstattReihe? {
        do {
            return try messreiheLesen(ordner: URL(fileURLWithPath: Konfiguration.messreihenOrdner, isDirectory: true))
        } catch {
            werkstattLog.error("Messreihen-Ordner nicht lesbar: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Wirft, wenn der Ordner nicht gelesen werden kann oder keine auswertbare Messreihe enthält (auch zum Prüfen mit Beispielordnern nutzbar).
    static func messreiheLesen(ordner: URL) throws -> WerkstattReihe {
        let namen = try FileManager.default.contentsOfDirectory(atPath: ordner.path)
            .filter { ordnerName.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil }
            .sorted()
        // (Modell, Aufgabe) → Ergebnisse der Wiederholungen im neuesten Ordner, der die Aufgabe für das Modell enthält
        var urteile: [String: [String: [Bool]]] = [:]
        var neuester: [String: String] = [:]
        var gelesen = 0
        for name in namen {
            let datei = ordner.appendingPathComponent(name).appendingPathComponent("results.jsonl")
            guard let text = try? String(contentsOf: datei, encoding: .utf8) else { continue }
            gelesen += 1
            var dieserOrdner: [String: [String: [Bool]]] = [:]
            for zeile in text.split(separator: "\n") {
                guard let d = zeile.data(using: .utf8),
                      let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                      let modell = o["model"] as? String, let aufgabe = o["task"] as? String,
                      let bestanden = o["passed"] as? Bool else { continue }
                if (o["skipped"] as? Bool) == true { continue }
                dieserOrdner[modell, default: [:]][aufgabe, default: []].append(bestanden)
                neuester[modell] = name   // Namen sind aufsteigend sortiert, der letzte gewinnt
            }
            for (modell, aufgaben) in dieserOrdner {
                for (aufgabe, ergebnisse) in aufgaben { urteile[modell, default: [:]][aufgabe] = ergebnisse }
            }
        }
        guard !urteile.isEmpty else { throw URLError(.cannotParseResponse) }
        werkstattLog.info("Messreihe gelesen: \(gelesen) Ordner, \(urteile.count) Modelle")
        let modelle = urteile.keys.sorted { modellRang($0) < modellRang($1) }.map { alias -> WerkstattReiheModell in
            let aufgaben = (urteile[alias] ?? [:]).sorted { $0.key < $1.key }.map { _, ergebnisse -> Int in
                if ergebnisse.allSatisfy({ $0 }) { return 0 }
                return ergebnisse.contains(true) ? 1 : 2
            }
            return WerkstattReiheModell(alias: alias, aufgaben: aufgaben,
                                        datum: neuester[alias].flatMap { ordnerDatum.date(from: $0) } ?? .distantPast,
                                        namen: (urteile[alias] ?? [:]).keys.sorted())
        }
        return WerkstattReihe(modelle: modelle)
    }

    static let beispiel = KiWerkstattDaten(
        mac: WerkstattMac(modelle: [
            WerkstattModell(id: "modell-a-27b-mlx", typ: "vlm", quantisierung: "8bit", geladen: true, kontext: 262_144, maximal: 262_144),
            WerkstattModell(id: "modell-b-120b", typ: "llm", quantisierung: "MXFP4", geladen: false, kontext: nil, maximal: 131_072),
            WerkstattModell(id: "modell-c-35b-a3b", typ: "vlm", quantisierung: "4bit", geladen: false, kontext: nil, maximal: 262_144),
            WerkstattModell(id: "embedding-d", typ: "embeddings", quantisierung: "Q4_K_M", geladen: false, kontext: nil, maximal: 2048),
        ]),
        spark: WerkstattSpark(modell: "anbieter/Modell-E-35B-NVFP4", maximalerKontext: 262_144, laufend: 2, wartend: 0, kvCache: 0.18,
                              promptTokens: 8_720_000, generierteTokens: 2_420_000, anfragenGesamt: 3652, praefixTreffer: 0.16),
        reihe: WerkstattReihe(modelle: [
            WerkstattReiheModell(alias: "qwen", aufgaben: [0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 2, 0, 0, 2],
                                 datum: Date().addingTimeInterval(-40 * 86400),
                                 namen: (1...14).map { String(format: "%02d-aufgabe", $0) }),
            WerkstattReiheModell(alias: "27b", aufgaben: [0, 0, 0],
                                 datum: Date().addingTimeInterval(-40 * 86400),
                                 namen: ["01-aufgabe", "13-aufgabe", "14-aufgabe"]),
        ]))
}

// MARK: - Hilfen für die Anzeige

/// Kontextgröße in der in der KI-Welt üblichen Schreibweise: 262144 → „256 k“, 131072 → „128 k“
private func werkstattKontext(_ n: Int) -> String {
    if n >= 1024 { return n % 1024 == 0 ? "\(n / 1024) k" : Zahl.tokens(Double(n)) }
    return "\(n)"
}

/// Letzter Teil der Modellkennung ohne Anhängsel: „qwen/qwen3.6-35b-a3b“ → „qwen3.6-35b-a3b“
private func werkstattKurzname(_ id: String) -> String {
    var s = id.split(separator: "/").last.map(String.init) ?? id
    if s.hasSuffix("-mlx") { s.removeLast(4) }
    return s
}

/// Anzeigename der Modell-Aliase des Harness (qwen schnell, 27b dicht, oss groß)
private func werkstattReiheName(_ alias: String) -> String {
    switch alias {
    case "qwen": return "Qwen 3.6"
    case "27b": return "Qwen 3.8"
    case "oss": return "GPT-OSS"
    default: return alias
    }
}

/// Unter dieser Kontextgröße ist ein Modell für Agentenbetrieb zu knapp (LM-Studio-Standard: 8192)
private let werkstattKontextMinimum = 32_768

private struct WerkstattTitel: View {
    @Environment(\.colorScheme) private var schema
    let text: String
    let farbe: Color
    var symbol: String? = nil

    var body: some View {
        let t = Thema.fuer(schema)
        HStack(spacing: 5) {
            Circle().fill(farbe).frame(width: 5, height: 5)
            Text(text.uppercased())
                .font(.system(size: 9.5, weight: .semibold))
                .tracking(0.9)
                .foregroundStyle(t.text3)
                .lineLimit(1)
            Spacer(minLength: 0)
            if let symbol { Image(systemName: symbol).font(.system(size: 9.5)).foregroundStyle(t.text3) }
        }
    }
}

/// Eine Zeile Hinweistext mit Symbol, zum Beispiel „LM Studio ist aus“
private struct WerkstattLuecke: View {
    @Environment(\.colorScheme) private var schema
    let symbol: String
    let text: String
    var warnend = false

    var body: some View {
        let t = Thema.fuer(schema)
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(warnend ? t.warn : t.text3)
            Text(text).font(.system(size: 11.5)).foregroundStyle(warnend ? t.warn : t.text2).lineLimit(2)
        }
    }
}

/// Punktreihe der Aufgaben einer Messreihe: grün stabil, gelb wackelig, rot durchgefallen
private struct WerkstattPunkte: View {
    @Environment(\.colorScheme) private var schema
    let aufgaben: [Int]
    var groesse: CGFloat = 6.5

    var body: some View {
        let t = Thema.fuer(schema)
        HStack(spacing: 2.5) {
            ForEach(Array(aufgaben.enumerated()), id: \.offset) { _, u in
                Circle()
                    .fill(u == 0 ? t.ok : (u == 1 ? t.warn : t.schlecht))
                    .frame(width: groesse, height: groesse)
            }
        }
    }
}

// MARK: - Blöcke

/// Mac und LM Studio: geladene Modelle mit Kontext, darunter die nicht geladenen
private struct WerkstattMacBlock: View {
    @Environment(\.colorScheme) private var schema
    let mac: WerkstattMac?
    let zeilen: Int
    var listeNichtGeladen = false
    /// Ohne Zeile zu Quantisierung und ohne Hinweis auf nicht geladene Modelle (mittleres Widget, dort ist die Höhe knapp)
    var kompakt = false

    var body: some View {
        let t = Thema.fuer(schema)
        VStack(alignment: .leading, spacing: 7) {
            WerkstattTitel(text: "Mac · LM Studio", farbe: t.akzent, symbol: "laptopcomputer")
            if let mac {
                let geladen = mac.modelle.filter { $0.geladen }
                let rest = mac.modelle.filter { !$0.geladen }
                if geladen.isEmpty {
                    WerkstattLuecke(symbol: "moon.zzz", text: "Kein Modell geladen")
                } else {
                    ForEach(Array(geladen.prefix(zeilen).enumerated()), id: \.offset) { _, m in zeile(m, t) }
                    if geladen.count > zeilen {
                        Text("+ \(geladen.count - zeilen) weitere geladen").font(.system(size: 10)).foregroundStyle(t.text3)
                    }
                }
                if listeNichtGeladen && !rest.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(rest.enumerated()), id: \.offset) { _, m in
                            HStack(spacing: 6) {
                                Circle().stroke(t.text3.opacity(0.7), lineWidth: 1).frame(width: 6, height: 6)
                                Text(werkstattKurzname(m.id)).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 4)
                                Text(m.typ == "embeddings" ? "Embed." : werkstattKontext(m.maximal)).monospacedDigit()
                            }
                            .font(.system(size: 10.5))
                            .foregroundStyle(t.text3)
                        }
                    }
                } else if !rest.isEmpty && !kompakt {
                    Text("\(rest.count) bereit, nicht geladen").font(.system(size: 10)).foregroundStyle(t.text3)
                }
            } else {
                WerkstattLuecke(symbol: "moon.zzz", text: "LM Studio ist aus")
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func zeile(_ m: WerkstattModell, _ t: Thema) -> some View {
        let ctx = m.kontext ?? 0
        let knapp = ctx > 0 && ctx < werkstattKontextMinimum
        let farbe = knapp ? t.warn : t.akzent
        return VStack(alignment: .leading, spacing: 3.5) {
            HStack(spacing: 6) {
                Punkt(farbe: t.ok, groesse: 6)
                Text(werkstattKurzname(m.id))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(t.text)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
            }
            HStack(spacing: 6) {
                Text(werkstattKontext(ctx)).font(.system(size: 17, weight: .semibold)).monospacedDigit().tracking(-0.4).foregroundStyle(farbe)
                if knapp {
                    Chip(text: "zu knapp", farbe: t.warn, symbol: "exclamationmark.triangle.fill")
                } else {
                    Text("Kontext").font(.system(size: 10.5)).foregroundStyle(t.text3)
                }
                Spacer(minLength: 0)
            }
            Balken(anteil: m.maximal > 0 ? Double(ctx) / Double(m.maximal) : 0, farbe: farbe, hoehe: 4)
            if !kompakt {
                Text([m.quantisierung, m.typ == "vlm" ? "Bild" : nil,
                      m.maximal > 0 && ctx < m.maximal ? "max. \(werkstattKontext(m.maximal))" : nil]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 10)).foregroundStyle(t.text3).lineLimit(1)
            }
        }
    }
}

/// Spark und vLLM: Zustand, Auslastung, Zähler
private struct WerkstattSparkBlock: View {
    @Environment(\.colorScheme) private var schema
    let spark: WerkstattSpark?
    /// Ohne eigene Zeile für den KV-Cache; der Wert steht dann neben dem Zustand (mittleres Widget)
    var kompakt = false
    /// 0 nur Zustand und Cache, 1 mit Treffern des Präfix-Caches, 2 zusätzlich mit Token-Zählern, 3 zusätzlich mit der Anfragenzahl
    let tiefe: Int

    var body: some View {
        let t = Thema.fuer(schema)
        VStack(alignment: .leading, spacing: 7) {
            WerkstattTitel(text: "Spark · vLLM", farbe: t.akzent2, symbol: "server.rack")
            if let s = spark {
                let aktiv = s.laufend + s.wartend > 0
                VStack(alignment: .leading, spacing: 3.5) {
                    HStack(spacing: 6) {
                        Punkt(farbe: aktiv ? t.akzent2 : t.ok, groesse: 6)
                        Text(s.modell.map(werkstattKurzname) ?? "vLLM")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(t.text)
                            .lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 6) {
                        Text(aktiv ? "\(Int(s.laufend)) aktiv" : "Bereit")
                            .font(.system(size: 17, weight: .semibold)).tracking(-0.4)
                            .foregroundStyle(aktiv ? t.akzent2 : t.ok)
                        if s.wartend > 0 {
                            Text("\(Int(s.wartend)) wartet").font(.system(size: 10.5)).foregroundStyle(t.warn)
                        } else if kompakt {
                            Text("KV-Cache \(Zahl.prozentGanz(s.kvCache * 100))").font(.system(size: 10.5)).foregroundStyle(t.text3)
                        } else if let k = s.maximalerKontext {
                            Text("\(werkstattKontext(k)) Kontext").font(.system(size: 10.5)).foregroundStyle(t.text3)
                        }
                        Spacer(minLength: 0)
                    }
                    Balken(anteil: s.kvCache, farbe: s.kvCache > 0.85 ? t.warn : t.akzent2, hoehe: 4)
                    if !kompakt {
                        HStack {
                            Text("KV-Cache \(Zahl.prozentGanz(s.kvCache * 100))").font(.system(size: 10)).foregroundStyle(t.text3)
                            Spacer(minLength: 0)
                            if let p = s.praefixTreffer, tiefe >= 1 {
                                Text("Treffer \(Zahl.prozentGanz(p * 100))").font(.system(size: 10)).foregroundStyle(t.text3)
                            }
                        }
                    }
                }
                if tiefe >= 2 {
                    Trenner()
                    HStack(alignment: .top, spacing: tiefe >= 3 ? 12 : 14) {
                        zaehler("\(Zahl.tokens(s.promptTokens))", "Tokens gelesen", t)
                        zaehler("\(Zahl.tokens(s.generierteTokens))", "Tokens erzeugt", t)
                        if tiefe >= 3, let a = s.anfragenGesamt { zaehler(Zahl.ganz(Int(a)), "Anfragen", t) }
                    }
                }
            } else {
                WerkstattLuecke(symbol: "wifi.slash", text: "Spark nicht erreichbar", warnend: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func zaehler(_ wert: String, _ titel: String, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(wert).font(.system(size: 15, weight: .semibold)).monospacedDigit().tracking(-0.3).foregroundStyle(t.text)
            Text(titel).font(.system(size: 9.5)).foregroundStyle(t.text3)
        }
    }
}

/// Letzte Messreihe: je Modell Punktreihe und Zahl
private struct WerkstattReiheBlock: View {
    @Environment(\.colorScheme) private var schema
    let reihe: WerkstattReihe?
    let zeilen: Int
    var legende = false

    var body: some View {
        let t = Thema.fuer(schema)
        VStack(alignment: .leading, spacing: 7) {
            WerkstattTitel(text: "Messreihe · Harness", farbe: t.warn, symbol: "checklist")
            if let r = reihe {
                ForEach(Array(r.modelle.prefix(zeilen).enumerated()), id: \.offset) { _, m in
                    VStack(alignment: .leading, spacing: 3.5) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(werkstattReiheName(m.alias)).font(.system(size: 12, weight: .semibold)).foregroundStyle(t.text).lineLimit(1)
                            Spacer(minLength: 4)
                            Text("\(m.stabil)").font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(farbe(m, t))
                            Text("von \(m.aufgaben.count) stabil").font(.system(size: 10.5)).foregroundStyle(t.text3).lineLimit(1)
                        }
                        HStack(spacing: 6) {
                            WerkstattPunkte(aufgaben: m.aufgaben)
                            Spacer(minLength: 2)
                            Text(Zeit.tagMonat(m.datum)).font(.system(size: 10)).foregroundStyle(t.text3).lineLimit(1)
                        }
                        let wackelnd = m.nummern(urteil: 1)
                        let offen = m.nummern(urteil: 2)
                        if !wackelnd.isEmpty || !offen.isEmpty || m.namen == nil && (m.wackelig > 0 || m.durchgefallen > 0) {
                            let chips = Group {
                                if m.wackelig > 0 { Chip(text: wackelnd.isEmpty ? "\(m.wackelig) wackelig" : "\(wackelnd.joined(separator: " ")) wackelig", farbe: t.warn) }
                                if m.durchgefallen > 0 { Chip(text: offen.isEmpty ? "\(m.durchgefallen) offen" : "\(offen.joined(separator: " ")) offen", farbe: t.schlecht) }
                            }
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 5) { chips; Spacer(minLength: 0) }
                                VStack(alignment: .leading, spacing: 3) { chips }
                            }
                        }
                    }
                }
                if legende {
                    Spacer(minLength: 0)
                    HStack(spacing: 10) {
                        ForEach([("stabil", t.ok), ("wackelig", t.warn), ("offen", t.schlecht)], id: \.0) { name, f in
                            HStack(spacing: 4) {
                                Circle().fill(f).frame(width: 6, height: 6)
                                Text(name).font(.system(size: 10)).foregroundStyle(t.text3)
                            }
                        }
                    }
                }
            } else {
                WerkstattLuecke(symbol: "doc.questionmark", text: "Messreihe nicht lesbar", warnend: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: legende ? .infinity : nil, alignment: .topLeading)
    }

    private func farbe(_ m: WerkstattReiheModell, _ t: Thema) -> Color {
        if m.durchgefallen > 0 { return t.schlecht }
        return m.wackelig > 0 ? t.warn : t.ok
    }
}

/// Eine Zeile für das mittlere Widget: Punkte und Zahl des ersten Modells, daneben die übrigen kurz
private struct WerkstattReiheZeile: View {
    @Environment(\.colorScheme) private var schema
    let reihe: WerkstattReihe?

    var body: some View {
        let t = Thema.fuer(schema)
        HStack(spacing: 8) {
            Image(systemName: "checklist").font(.system(size: 10.5)).foregroundStyle(t.warn)
            if let r = reihe, let m = r.modelle.first {
                WerkstattPunkte(aufgaben: m.aufgaben, groesse: 5.5)
                Text("\(m.alias) \(m.stabil)/\(m.aufgaben.count)")
                    .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(m.durchgefallen > 0 ? t.schlecht : (m.wackelig > 0 ? t.warn : t.ok))
                    .lineLimit(1).fixedSize()
                Spacer(minLength: 2)
                let andere = r.modelle.dropFirst().map { "\($0.alias) \($0.stabil)/\($0.aufgaben.count)" }.joined(separator: " · ")
                Text(andere.isEmpty ? Zeit.tagMonat(m.datum) : andere)
                    .font(.system(size: 10.5)).foregroundStyle(t.text3).lineLimit(1)
            } else {
                Text("Messreihe nicht lesbar").font(.system(size: 11)).foregroundStyle(t.warn)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(t.flaeche))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(t.linie, lineWidth: 1))
    }
}

/// Feld mit zarter Fläche und Rand, streckt sich auf die volle Höhe (extragroßes Widget)
private struct WerkstattKarte<Inhalt: View>: View {
    @Environment(\.colorScheme) private var schema
    let inhalt: Inhalt

    init(@ViewBuilder inhalt: () -> Inhalt) { self.inhalt = inhalt() }

    var body: some View {
        let t = Thema.fuer(schema)
        let form = RoundedRectangle(cornerRadius: 14, style: .continuous)
        inhalt
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(form.fill(t.flaeche))
            .overlay(form.strokeBorder(t.linie, lineWidth: 1))
    }
}

private struct WerkstattSenkrechtTrenner: View {
    @Environment(\.colorScheme) private var schema
    var body: some View { Rectangle().fill(Thema.fuer(schema).linie).frame(width: 1) }
}

// MARK: - Ansicht

struct KiWerkstattAnsicht: View {
    @Environment(\.colorScheme) private var schema
    let daten: KiWerkstattDaten?
    let offline: Bool
    let stand: Date?
    let groesse: Groesse

    var body: some View {
        let t = Thema.fuer(schema)
        VStack(alignment: .leading, spacing: 9) {
            ZStack(alignment: .trailing) {
                WidgetKopf(symbol: "cpu", titel: "KI-Werkstatt",
                           zusatz: (offline || groesse == .klein) ? nil : stand.map { Zeit.uhr($0) }, farbe: t.akzent)
                if offline && groesse != .klein { OfflineMarke(stand: stand) }
                if offline && groesse == .klein {
                    Image(systemName: "wifi.slash").font(.system(size: 10)).foregroundStyle(t.warn)
                }
            }
            if let d = daten {
                inhalt(d)
            } else {
                KeineDaten(symbol: "cpu", text: "Noch keine Daten, wartet auf Mac, Spark und Messreihe")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func inhalt(_ d: KiWerkstattDaten) -> some View {
        switch groesse {
        case .klein: klein(d)
        case .mittel:
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 12) {
                    if KiWerkstattPlattform.zeigeMac {
                        WerkstattMacBlock(mac: d.mac, zeilen: 1, kompakt: true)
                        WerkstattSenkrechtTrenner()
                    }
                    WerkstattSparkBlock(spark: d.spark, kompakt: KiWerkstattPlattform.zeigeMac, tiefe: KiWerkstattPlattform.zeigeMac ? 0 : 2)
                }
                .frame(maxHeight: .infinity, alignment: .top)
                if KiWerkstattPlattform.zeigeReihe { WerkstattReiheZeile(reihe: d.reihe) }
            }
        case .gross:
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    if KiWerkstattPlattform.zeigeMac {
                        WerkstattMacBlock(mac: d.mac, zeilen: 1, listeNichtGeladen: true)
                        WerkstattSenkrechtTrenner()
                    }
                    WerkstattSparkBlock(spark: d.spark, tiefe: KiWerkstattPlattform.zeigeMac ? 2 : 3)
                }
                if KiWerkstattPlattform.zeigeReihe {
                    Trenner()
                    WerkstattReiheBlock(reihe: d.reihe, zeilen: 2)
                }
                Spacer(minLength: 0)
            }
        case .extraGross:
            HStack(alignment: .top, spacing: 10) {
                if KiWerkstattPlattform.zeigeMac { WerkstattKarte { WerkstattMacBlock(mac: d.mac, zeilen: 2, listeNichtGeladen: true) } }
                WerkstattKarte { WerkstattSparkBlock(spark: d.spark, tiefe: 3) }
                if KiWerkstattPlattform.zeigeReihe { WerkstattKarte { WerkstattReiheBlock(reihe: d.reihe, zeilen: 3, legende: true) } }
            }
        }
    }

    /// Klein: das wichtigste geladene Modell mit Kontext, darunter der Spark in einer Zeile
    private func klein(_ d: KiWerkstattDaten) -> some View {
        let t = Thema.fuer(schema)
        let geladen = d.mac?.modelle.first { $0.geladen }
        // Ohne Mac-Teil (iPhone, iPad): der Spark steht allein im Mittelpunkt
        if !KiWerkstattPlattform.zeigeMac {
            return AnyView(WerkstattSparkBlock(spark: d.spark, kompakt: true, tiefe: 0))
        }
        return AnyView(VStack(alignment: .leading, spacing: 6) {
            if let m = geladen {
                let ctx = m.kontext ?? 0
                let knapp = ctx > 0 && ctx < werkstattKontextMinimum
                VStack(alignment: .leading, spacing: 2) {
                    Text(werkstattKurzname(m.id)).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(t.text)
                        .lineLimit(1).truncationMode(.middle)
                    Text(werkstattKontext(ctx)).font(.system(size: 30, weight: .semibold)).monospacedDigit().tracking(-1)
                        .foregroundStyle(knapp ? t.warn : t.akzent)
                    Text(knapp ? "Kontext, zu knapp" : "Kontext geladen").font(.system(size: 10.5)).foregroundStyle(knapp ? t.warn : t.text3)
                }
                Balken(anteil: m.maximal > 0 ? Double(ctx) / Double(m.maximal) : 0, farbe: knapp ? t.warn : t.akzent, hoehe: 4)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Image(systemName: d.mac == nil ? "moon.zzz" : "tray").font(.system(size: 20, weight: .light)).foregroundStyle(t.text3)
                    Text(d.mac == nil ? "LM Studio ist aus" : "Kein Modell geladen").font(.system(size: 12, weight: .medium)).foregroundStyle(t.text2)
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                if let s = d.spark {
                    Punkt(farbe: s.laufend + s.wartend > 0 ? t.akzent2 : t.ok, groesse: 6)
                    Text(s.laufend + s.wartend > 0 ? "Spark · \(Int(s.laufend)) aktiv" : "Spark bereit")
                        .font(.system(size: 11)).foregroundStyle(t.text2)
                } else {
                    Image(systemName: "wifi.slash").font(.system(size: 10)).foregroundStyle(t.warn)
                    Text("Spark offline").font(.system(size: 11)).foregroundStyle(t.warn)
                }
            }
        })
    }
}

// MARK: - Widget

struct KiWerkstattInhalt: View {
    @Environment(\.widgetFamily) private var familie
    let eintrag: Eintrag<KiWerkstattDaten>

    var body: some View {
        KiWerkstattAnsicht(daten: eintrag.daten, offline: eintrag.offline, stand: eintrag.stand, groesse: familie.groesse)
            .widgetURL(URL(string: "meine-widgets://werkstatt")!)
    }
}

struct KiWerkstattWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: "MeineWidgets.KiWerkstatt",
            provider: DatenProvider<KiWerkstattDaten>(
                schluessel: "ki-werkstatt", minuten: 10, beispiel: KiWerkstattQuelle.beispiel,
                laden: { try await KiWerkstattQuelle.laden() })
        ) { eintrag in
            KiWerkstattInhalt(eintrag: eintrag)
                .containerBackground(for: .widget) { WidgetFlaeche() }
        }
        .configurationDisplayName("KI-Werkstatt")
        .description("Geladene Modelle mit Kontext auf dem Mac, Auslastung des vLLM auf dem Spark und das Ergebnis der letzten Messreihe des Harness.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
        .contentMarginsDisabled()
    }
}

// MARK: - Vorschau

enum KiWerkstattVorschau {
    @MainActor
    static func bilder(live: Bool) async -> [VorschauBild] {
        var daten = KiWerkstattQuelle.beispiel
        var stand: Date? = Date()
        if live {
            if let d = try? await KiWerkstattQuelle.laden() { daten = d } else { print("KI-Werkstatt: keine Live-Daten, Beispiel") }
        }
        var bilder = Groesse.allCases.map { g in
            VorschauBild(g.rawValue, g, KiWerkstattAnsicht(daten: daten, offline: false, stand: stand, groesse: g))
        }
        // Grenzfälle nur mit Beispieldaten: Teilausfälle, kleiner Kontext, Offline
        if !live {
            var knapp = KiWerkstattQuelle.beispiel
            knapp.mac?.modelle[0].kontext = 8192
            knapp.spark?.laufend = 0
            knapp.spark?.wartend = 0
            knapp.reihe = nil
            bilder.append(VorschauBild("mittel-knapp", .mittel, KiWerkstattAnsicht(daten: knapp, offline: false, stand: stand, groesse: .mittel)))
            var luecken = KiWerkstattQuelle.beispiel
            luecken.mac = nil
            luecken.spark = nil
            stand = Date().addingTimeInterval(-25 * 60)
            bilder.append(VorschauBild("gross-luecken", .gross, KiWerkstattAnsicht(daten: luecken, offline: true, stand: stand, groesse: .gross)))
            bilder.append(VorschauBild("klein-knapp", .klein, KiWerkstattAnsicht(daten: knapp, offline: false, stand: stand, groesse: .klein)))
        }
        return bilder
    }
}
