import WidgetKit
import SwiftUI

// Widget „Infrastruktur-Puls“: Erreichbarkeit der Rechner im Heimnetz mit Antwortzeit, Prometheus-Alarme und die GPU-Temperatur
// des Spark mit Abstand zur Drosselgrenze. Quellen: Dashboard (:7070 ops.json, status.json) und Prometheus (:9090).
// Fällt eine Teilquelle aus, zeigt das Widget den Rest und kennzeichnet die Lücke.
// Größen: klein, mittel, groß, extraGroß. Klick öffnet den Bereich „Systeme“ des Fensters „CyberSec-Lagebild“.

// MARK: - Daten

struct PulsHost: Codable {
    var id: String
    var kurz: String
    var erreichbar: Bool
    /// darf aus sein (zum Beispiel der Laptop): wird bei Ausfall nicht als Störung gewertet
    var optional: Bool
    var ms: Int?
    var stufe: Stufe
    /// erster offener Hinweis des Rechners („Sicherung fehlt“), nur zur Anzeige
    var hinweis: String?
}

struct PulsAlarm: Codable {
    var name: String
    var stufe: Stufe
    var seit: Date?
}

struct PulsGpu: Codable {
    var temp: Double
    /// Abstand zur Drosselgrenze in °C (Prometheus: nvidia_gpu_temperature_tlimit_celsius); `nil`, wenn die Quelle fehlt
    var abstand: Double?
    var drossel: Bool

    var stufe: Stufe {
        if drossel { return .kritisch }
        if let a = abstand {
            if a <= 3 { return .kritisch }
            if a < 10 { return .warnung }
            if a <= 20 { return .hinweis }
            return .ok
        }
        // Ohne Abstand nur grob nach der Temperatur
        if temp >= 90 { return .kritisch }
        if temp >= 85 { return .warnung }
        return .ok
    }

    /// Anteil der Skala bis zur Drosselgrenze (0 bis 1)
    var anteil: Double {
        guard let a = abstand else { return min(1, temp / 95) }
        return min(1, temp / max(1, temp + a))
    }
}

struct PulsDaten: Codable {
    var hosts: [PulsHost]
    /// `nil`: Alarmquelle nicht erreichbar (nicht gleichbedeutend mit „keine Alarme“)
    var alarme: [PulsAlarm]?
    var gpu: PulsGpu?
    var dienste: Int?
    var diensteOben: Int?
    /// Namen der Teilquellen, die nicht geantwortet haben
    var luecken: [String]

    /// Nicht-optionale Rechner plus optionale, die gerade laufen
    private var gezaehlt: [PulsHost] { hosts.filter { !$0.optional || $0.erreichbar } }
    var erreichbar: Int { gezaehlt.filter { $0.erreichbar }.count }
    var rechnerGesamt: Int { gezaehlt.count }
    var diensteDown: Int { (dienste ?? 0) - (diensteOben ?? 0) }

    /// Alles, was nicht in Ordnung ist: Rechner mit Hinweis oder Ausfall, Alarme, GPU, ausgefallene Dienste
    var auffaelligkeiten: Int {
        gezaehlt.filter { $0.stufe < .ok }.count + (alarme?.count ?? 0) + ((gpu?.stufe ?? .ok) < .ok ? 1 : 0) + (diensteDown > 0 ? 1 : 0)
    }

    var gesamt: Stufe {
        var s = Stufe.ok
        for h in gezaehlt { s = Swift.min(s, h.stufe) }
        for a in alarme ?? [] { s = Swift.min(s, a.stufe) }
        if let g = gpu { s = Swift.min(s, g.stufe) }
        if diensteDown > 0 { s = Swift.min(s, .warnung) }
        return s
    }
}

extension PulsDaten {
    /// Erfundene Beispieldaten für Galerie, Platzhalter und Vorschau
    static var beispiel: PulsDaten {
        PulsDaten(
            hosts: [
                PulsHost(id: "nas", kurz: "NAS", erreichbar: true, optional: false, ms: 6, stufe: .ok, hinweis: nil),
                PulsHost(id: "spark", kurz: "Spark", erreichbar: true, optional: false, ms: 640, stufe: .ok, hinweis: nil),
                PulsHost(id: "jetson", kurz: "Jetson", erreichbar: true, optional: false, ms: 1800, stufe: .ok, hinweis: nil),
                PulsHost(id: "dbserver", kurz: "SQL-Server", erreichbar: true, optional: false, ms: 5, stufe: .warnung, hinweis: "Sicherung seit 6 Tagen überfällig"),
                PulsHost(id: "vm", kurz: "VM", erreichbar: true, optional: false, ms: 4, stufe: .ok, hinweis: nil),
                PulsHost(id: "laptop", kurz: "Laptop", erreichbar: false, optional: true, ms: nil, stufe: .aus, hinweis: nil),
                PulsHost(id: "netz", kurz: "Netz", erreichbar: true, optional: false, ms: nil, stufe: .ok, hinweis: nil),
            ],
            alarme: [],
            gpu: PulsGpu(temp: 71, abstand: 24, drossel: false),
            dienste: 23, diensteOben: 23,
            luecken: [])
    }
}

// MARK: - Quelle

enum InfrastrukturPulsQuelle {
    private struct OpsRoh: Decodable {
        struct Host: Decodable {
            struct Erreichbar: Decodable { let up: Bool?; let ms: Double? }
            struct Punkt: Decodable { let name: String?; let status: String?; let detail: String? }
            let id: String
            let name: String?
            let reach: Erreichbar?
            let optional: Bool?
            let items: [Punkt]?
        }
        let hosts: [Host]
    }

    /// Kurznamen der Rollen-Kennungen des Dashboards
    private static let kurzNamen = ["nas": "NAS", "spark": "Spark", "jetson": "Jetson", "dbserver": "SQL-Server", "vm": "VM", "laptop": "Laptop", "netz": "Netz"]

    static func laden() async throws -> PulsDaten {
        async let opsTeil = try? Abruf.json(Konfiguration.nas(7070, "/ops.json"), als: OpsRoh.self)
        async let statusTeil = try? Abruf.objekt(Konfiguration.nas(7070, "/status.json"))
        async let alarmTeil = try? Abruf.objekt(Konfiguration.nas(9090, "/api/v1/alerts"))
        async let tempTeil = try? Abruf.objekt(promURL("nvidia_gpu_temperature_celsius"))
        async let abstandTeil = try? Abruf.objekt(promURL("nvidia_gpu_temperature_tlimit_celsius"))
        async let drosselTeil = try? Abruf.objekt(promURL("max(nvidia_gpu_throttle_active)"))
        let (ops, status, alarmRoh, tempRoh, abstandRoh, drosselRoh) = await (opsTeil, statusTeil, alarmTeil, tempTeil, abstandTeil, drosselTeil)

        var luecken: [String] = []

        // Rechner
        var hosts: [PulsHost] = []
        if let ops { hosts = ops.hosts.map(host) } else { luecken.append("Rechner") }

        // Dienste
        var dienste: Int?, oben: Int?
        if let dienstRoh = status?["services"] as? [String: Any] {
            let liste = dienstRoh.values.compactMap { $0 as? [String: Any] }
            dienste = liste.count
            oben = liste.filter { ($0["up"] as? Bool) == true }.count
        } else { luecken.append("Dienste") }

        // Alarme (Alertmanager läuft nicht: hier sind sie die einzige Stelle, an der man sie sieht)
        var alarme: [PulsAlarm]?
        if let a = alarmRoh, let roh = (a["data"] as? [String: Any])?["alerts"] as? [[String: Any]] {
            alarme = roh.map { e in
                let l = e["labels"] as? [String: Any] ?? [:]
                let schwere = (l["severity"] as? String)?.lowercased() ?? ""
                var stufe: Stufe = schwere == "critical" ? .kritisch : (schwere == "warning" ? .warnung : .hinweis)
                if (e["state"] as? String) == "pending" { stufe = max(stufe, .hinweis) }
                return PulsAlarm(name: (l["alertname"] as? String) ?? "Alarm", stufe: stufe, seit: (e["activeAt"] as? String).flatMap(zeitpunkt))
            }
        } else { luecken.append("Alarme") }

        // GPU des Spark: Temperatur und Abstand zur Drossel über Prometheus, sonst nur die Temperatur aus dem Dashboard
        var gpu: PulsGpu?
        if let temp = promWert(tempRoh) {
            gpu = PulsGpu(temp: temp, abstand: promWert(abstandRoh), drossel: (promWert(drosselRoh) ?? 0) > 0)
        } else if let t = (((status?["metrics"] as? [String: Any])?["spark"] as? [String: Any])?["temp"] as? Double) {
            gpu = PulsGpu(temp: t, abstand: nil, drossel: false)
            luecken.append("Drossel-Abstand")
        } else { luecken.append("GPU") }

        // Wenn gar nichts geantwortet hat, soll der Provider den gemerkten Stand zeigen
        if ops == nil && status == nil && alarmRoh == nil && tempRoh == nil { throw URLError(.cannotConnectToHost) }

        return PulsDaten(hosts: hosts, alarme: alarme, gpu: gpu, dienste: dienste, diensteOben: oben, luecken: luecken)
    }

    private static func host(_ h: OpsRoh.Host) -> PulsHost {
        let oben = h.reach?.up ?? false
        let optional = h.optional ?? false
        var stufe = Stufe.ok
        var hinweis: String?
        if !oben {
            stufe = optional ? .aus : .kritisch
        } else {
            let probleme = (h.items ?? []).filter { $0.status == "warn" || $0.status == "fail" }
            if probleme.contains(where: { $0.status == "fail" }) { stufe = .kritisch } else if !probleme.isEmpty { stufe = .warnung }
            if let p = probleme.first(where: { $0.status == "fail" }) ?? probleme.first {
                let detail = (p.detail ?? "").trimmingCharacters(in: .whitespaces)
                var text = (p.name ?? "Hinweis") + (detail.isEmpty ? "" : ": \(detail)")
                if probleme.count > 1 { text += " (+\(probleme.count - 1))" }
                hinweis = text
            }
        }
        return PulsHost(id: h.id, kurz: kurzNamen[h.id] ?? String((h.name ?? h.id).split(separator: " ").first ?? "?"),
                        erreichbar: oben, optional: optional, ms: h.reach?.ms.map { Int($0.rounded()) }, stufe: stufe, hinweis: hinweis)
    }

    private static func promURL(_ abfrage: String) -> URL {
        var c = URLComponents(url: Konfiguration.nas(9090, "/api/v1/query"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "query", value: abfrage)]
        return c.url!
    }

    /// Erster Wert einer Prometheus-Sofortabfrage (die Werte kommen als Zeichenketten)
    private static func promWert(_ antwort: [String: Any]?) -> Double? {
        guard let r = ((antwort?["data"] as? [String: Any])?["result"] as? [[String: Any]])?.first,
              let v = r["value"] as? [Any], v.count == 2, let s = v[1] as? String else { return nil }
        return Double(s)
    }

    private static func zeitpunkt(_ text: String) -> Date? {
        let mit = ISO8601DateFormatter()
        mit.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let ohne = ISO8601DateFormatter()
        ohne.formatOptions = [.withInternetDateTime]
        return mit.date(from: text) ?? ohne.date(from: text)
    }
}

// MARK: - Bausteine

private enum PulsText {
    /// „67 ms“, „2,3 s“, „–“
    static func ms(_ ms: Int?) -> String {
        guard let ms else { return "–" }
        return ms >= 1000 ? Zahl.dez(Double(ms) / 1000, 1) + " s" : "\(ms) ms"
    }

    /// „SparkGpuThrottling“ → „Spark Gpu Throttling“
    static func lesbar(_ name: String) -> String {
        var aus = ""
        var vorher: Character?
        for c in name {
            if let v = vorher, c.isUppercase, v.isLowercase || v.isNumber { aus.append(" ") }
            aus.append(c)
            vorher = c
        }
        return aus
    }

    static func erreichbarSatz(_ d: PulsDaten) -> String { "\(d.erreichbar) von \(d.rechnerGesamt) erreichbar" }

    static func ueberschrift(_ d: PulsDaten) -> String {
        let n = d.auffaelligkeiten
        if n == 0 { return "Alles in Ordnung" }
        if d.gesamt == .kritisch { return n == 1 ? "1 Störung" : "\(n) Auffälligkeiten" }
        return n == 1 ? "1 Auffälligkeit" : "\(n) Auffälligkeiten"
    }
}

/// Zustandspunkt eines Rechners; ein Rechner, der aus sein darf, erscheint als leerer Ring
private struct PulsLampe: View {
    let host: PulsHost
    let t: Thema
    var groesse: CGFloat = 7

    var body: some View {
        if host.stufe == .aus {
            Circle().strokeBorder(t.text3, lineWidth: 1.2).frame(width: groesse, height: groesse)
        } else {
            Punkt(farbe: t.farbe(host.stufe), groesse: groesse)
        }
    }
}

private struct PulsKachel<Inhalt: View>: View {
    let t: Thema
    var toenung: Color? = nil
    @ViewBuilder let inhalt: () -> Inhalt

    var body: some View {
        let form = RoundedRectangle(cornerRadius: 11, style: .continuous)
        inhalt()
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(form.fill(t.flaeche))
            .background(form.fill((toenung ?? .clear).opacity(0.08)))
            .overlay(form.strokeBorder(toenung?.opacity(0.35) ?? t.linie, lineWidth: 1))
    }
}

private struct PulsHostZeile: View {
    let host: PulsHost
    let t: Thema
    var schrift: CGFloat = 11
    var mitHinweis = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 7) {
                PulsLampe(host: host, t: t)
                Text(host.kurz)
                    .font(.system(size: schrift, weight: .medium))
                    .foregroundStyle(host.stufe == .aus ? t.text3 : t.text)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(host.erreichbar ? PulsText.ms(host.ms) : (host.optional ? "aus" : "ausgefallen"))
                    .font(.system(size: schrift - 1, weight: host.erreichbar || host.optional ? .regular : .semibold))
                    .monospacedDigit()
                    .foregroundStyle(host.erreichbar || host.optional ? t.text3 : t.schlecht)
                    .lineLimit(1)
            }
            if mitHinweis, host.erreichbar, let h = host.hinweis {
                Text(h)
                    .font(.system(size: 10))
                    .foregroundStyle(t.farbe(host.stufe).opacity(0.9))
                    .lineLimit(1)
                    .padding(.leading, 14)
            }
        }
    }
}

/// Temperatur der Spark-GPU mit Messbalken bis zur Drosselgrenze
private struct PulsGpuKarte: View {
    let gpu: PulsGpu?
    let t: Thema
    var gross = false

    var body: some View {
        let farbe = gpu.map { t.farbe($0.stufe) } ?? t.text3
        PulsKachel(t: t, toenung: (gpu?.stufe ?? .ok) < .ok ? farbe : nil) {
            VStack(alignment: .leading, spacing: gross ? 6 : 3) {
                HStack(spacing: 5) {
                    Text((gpu?.drossel ?? false) ? "GPU" : "SPARK-GPU").font(.system(size: 9.5, weight: .semibold)).tracking(0.9).foregroundStyle(t.text3).lineLimit(1)
                    Spacer(minLength: 0)
                    if let g = gpu, g.drossel {
                        Chip(text: "Drossel", farbe: t.schlecht, symbol: "thermometer.high").fixedSize()
                    }
                }
                if let g = gpu {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Zahl.grad(g.temp))
                            .font(.system(size: gross ? 30 : 24, weight: .semibold))
                            .tracking(-0.6)
                            .monospacedDigit()
                            .foregroundStyle(t.text)
                        if let a = g.abstand {
                            Text("\(Int(a.rounded()))° bis Drossel")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(g.stufe == .ok ? t.text2 : farbe)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    Balken(anteil: g.anteil, farbe: farbe, hoehe: 5)
                } else {
                    Text("keine Messung").font(.system(size: 11)).foregroundStyle(t.warn)
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

/// Aktive Prometheus-Alarme
private struct PulsAlarmKarte: View {
    let alarme: [PulsAlarm]?
    let t: Thema
    /// 1 Zeile (mittel) oder bis zu `liste` Namen
    var liste = 0
    /// „seit …“ rechts neben dem Namen (breite Karte) statt darunter
    var seitRechts = false

    var body: some View {
        let schlimmste = alarme?.map { $0.stufe }.min() ?? .ok
        PulsKachel(t: t, toenung: (alarme?.isEmpty ?? true) ? nil : t.farbe(schlimmste)) {
            VStack(alignment: .leading, spacing: 5) {
                if liste > 0 {
                    Text("ALARME").font(.system(size: 9.5, weight: .semibold)).tracking(0.9).foregroundStyle(t.text3)
                }
                if let a = alarme {
                    if a.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(t.ok)
                            Text("Keine Alarme").font(.system(size: 11.5, weight: .medium)).foregroundStyle(t.text)
                        }
                    } else if liste == 0 {
                        HStack(spacing: 6) {
                            Image(systemName: schlimmste.symbol).font(.system(size: 12)).foregroundStyle(t.farbe(schlimmste))
                            Text(a.count == 1 ? "1 Alarm: \(a[0].name)" : "\(a.count) Alarme")
                                .font(.system(size: 11.5, weight: .medium)).foregroundStyle(t.text).lineLimit(1)
                        }
                    } else {
                        ForEach(Array(a.prefix(liste).enumerated()), id: \.offset) { _, x in
                            HStack(alignment: .top, spacing: 6) {
                                Punkt(farbe: t.farbe(x.stufe), groesse: 6).padding(.top, 4.5)
                                VStack(alignment: .leading, spacing: 0.5) {
                                    HStack(spacing: 6) {
                                        Text(PulsText.lesbar(x.name)).font(.system(size: 11.5, weight: .medium)).foregroundStyle(t.text).lineLimit(1).minimumScaleFactor(0.85)
                                        if seitRechts, let s = x.seit {
                                            Spacer(minLength: 0)
                                            Text(Zeit.seit(s.timeIntervalSince1970)).font(.system(size: 10)).foregroundStyle(t.text3).lineLimit(1)
                                        }
                                    }
                                    if !seitRechts, let s = x.seit {
                                        Text(Zeit.seit(s.timeIntervalSince1970)).font(.system(size: 10)).foregroundStyle(t.text3).lineLimit(1)
                                    }
                                }
                            }
                        }
                        if a.count > liste { Text("+ \(a.count - liste) weitere").font(.system(size: 10)).foregroundStyle(t.text3) }
                    }
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "questionmark.circle.fill").font(.system(size: 12)).foregroundStyle(t.warn)
                        Text("Alarmquelle fehlt").font(.system(size: 11.5, weight: .medium)).foregroundStyle(t.warn).lineLimit(1)
                    }
                }
            }
        }
    }
}

/// Dienste aus dem Dashboard als Balken (erreichbar von gesamt)
private struct PulsDiensteKarte: View {
    let daten: PulsDaten
    let t: Thema

    var body: some View {
        let ok = daten.diensteDown <= 0
        PulsKachel(t: t, toenung: ok ? nil : t.warn) {
            VStack(alignment: .leading, spacing: 6) {
                Text("DIENSTE").font(.system(size: 9.5, weight: .semibold)).tracking(0.9).foregroundStyle(t.text3)
                if let n = daten.dienste, let o = daten.diensteOben {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(o)").font(.system(size: 22, weight: .semibold)).tracking(-0.4).monospacedDigit().foregroundStyle(ok ? t.text : t.warn)
                        Text("von \(n) erreichbar").font(.system(size: 10.5)).foregroundStyle(t.text2)
                    }
                    Balken(anteil: n > 0 ? Double(o) / Double(n) : 0, farbe: ok ? t.ok : t.warn, hoehe: 5)
                } else {
                    Text("keine Angabe").font(.system(size: 11)).foregroundStyle(t.warn)
                }
            }
        }
    }
}

/// Fläche des Widgets, getönt in der Stufenfarbe
struct PulsFlaeche: View {
    @Environment(\.colorScheme) private var schema
    let stufe: Stufe?

    var body: some View {
        let t = Thema.fuer(schema)
        WidgetFlaeche(toenung: stufe.map { t.farbe($0) })
    }
}

// MARK: - Ansicht

struct PulsAnsicht: View {
    @Environment(\.colorScheme) private var schema
    let daten: PulsDaten?
    let offline: Bool
    let stand: Date?
    let groesse: Groesse
    var jetzt: Date = Date()

    var body: some View {
        let t = Thema.fuer(schema)
        Group {
            if let d = daten {
                switch groesse {
                case .klein: klein(d, t)
                case .mittel: mittel(d, t)
                case .gross: gross(d, t)
                case .extraGross: extraGross(d, t)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    kopf(nil, t)
                    KeineDaten(text: "Keine Daten vom Dashboard")
                }
            }
        }
        .padding(groesse == .klein ? 13 : 14)
    }

    private func kopf(_ d: PulsDaten?, _ t: Thema) -> some View {
        HStack(spacing: 6) {
            WidgetKopf(symbol: "waveform.path.ecg", titel: groesse == .klein ? "Puls" : "Infrastruktur",
                       zusatz: (offline || d == nil || groesse != .mittel || !(d?.luecken.isEmpty ?? true)) ? nil : PulsText.erreichbarSatz(d!),
                       farbe: d.map { t.farbe($0.gesamt) })
            if offline {
                if groesse == .klein { Chip(text: "Offline", farbe: t.warn, symbol: "wifi.slash").fixedSize() } else { OfflineMarke(stand: stand) }
            } else if let d, !d.luecken.isEmpty {
                Chip(text: (groesse == .klein || groesse == .mittel) ? "Lücke" : "Lücke: \(d.luecken.joined(separator: ", "))", farbe: t.warn, symbol: "exclamationmark.triangle.fill").fixedSize()
            }
        }
    }

    /// Siebenerreihe der Rechner als Punkte
    private func punktereihe(_ d: PulsDaten, _ t: Thema, _ groesse: CGFloat) -> some View {
        HStack(spacing: groesse * 0.8) {
            ForEach(Array(d.hosts.enumerated()), id: \.offset) { _, h in PulsLampe(host: h, t: t, groesse: groesse) }
        }
    }

    private func zusammenfassung(_ d: PulsDaten, _ t: Thema, symbol: CGFloat, titel: CGFloat) -> some View {
        HStack(spacing: 10) {
            Image(systemName: d.gesamt.symbol)
                .font(.system(size: symbol, weight: .semibold))
                .foregroundStyle(t.farbe(d.gesamt))
                .shadow(color: t.farbe(d.gesamt).opacity(0.5), radius: 5)
            VStack(alignment: .leading, spacing: 1) {
                Text(PulsText.ueberschrift(d))
                    .font(.system(size: titel, weight: .semibold))
                    .tracking(-0.3)
                    .foregroundStyle(d.gesamt == .ok ? t.text : t.farbe(d.gesamt))
                    .lineLimit(1)
                Text(PulsText.erreichbarSatz(d)).font(.system(size: 10.5)).foregroundStyle(t.text2).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: klein

    private func klein(_ d: PulsDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            kopf(d, t)
            Spacer(minLength: 4)
            Text("\(d.erreichbar)/\(d.rechnerGesamt)")
                .font(.system(size: 32, weight: .semibold))
                .tracking(-1)
                .monospacedDigit()
                .foregroundStyle(d.hosts.isEmpty ? t.text3 : (d.erreichbar < d.rechnerGesamt ? t.schlecht : t.text))
            Text("Rechner erreichbar").font(.system(size: 10.5)).foregroundStyle(t.text2).lineLimit(1)
            punktereihe(d, t, 8).padding(.top, 7)
            Spacer(minLength: 4)
            VStack(alignment: .leading, spacing: 3) {
                if let g = d.gpu {
                    HStack(spacing: 5) {
                        Image(systemName: "thermometer.medium").font(.system(size: 10)).foregroundStyle(t.farbe(g.stufe))
                        Text("\(Zahl.grad(g.temp))" + (g.abstand.map { " · \(Int($0.rounded()))° Reserve" } ?? ""))
                            .font(.system(size: 10.5, weight: .medium)).foregroundStyle(t.text).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                HStack(spacing: 5) {
                    let a = d.alarme
                    Image(systemName: a == nil ? "questionmark.circle.fill" : (a!.isEmpty ? "checkmark.circle.fill" : "bell.badge.fill"))
                        .font(.system(size: 10)).foregroundStyle(a == nil ? t.warn : (a!.isEmpty ? t.ok : t.schlecht))
                    Text(a == nil ? "Alarme unbekannt" : (a!.isEmpty ? "Keine Alarme" : (a!.count == 1 ? "1 Alarm" : "\(a!.count) Alarme")))
                        .font(.system(size: 10.5, weight: .medium)).foregroundStyle(t.text).lineLimit(1)
                }
            }
        }
    }

    // MARK: mittel

    private func mittel(_ d: PulsDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            kopf(d, t)
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 2.5) {
                    ForEach(Array(d.hosts.enumerated()), id: \.offset) { _, h in PulsHostZeile(host: h, t: t, schrift: 11) }
                }
                .frame(maxWidth: .infinity)
                VStack(spacing: 6) {
                    PulsGpuKarte(gpu: d.gpu, t: t)
                    PulsAlarmKarte(alarme: d.alarme, t: t)
                }
                .frame(width: 138)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: groß

    private func gross(_ d: PulsDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            kopf(d, t)
            HStack(spacing: 8) {
                zusammenfassung(d, t, symbol: 21, titel: 16)
                if let n = d.dienste, let o = d.diensteOben {
                    Chip(text: "\(o)/\(n) Dienste", farbe: d.diensteDown > 0 ? t.warn : t.ok, symbol: d.diensteDown > 0 ? "exclamationmark.triangle.fill" : "checkmark").fixedSize()
                }
            }
            VStack(spacing: 2.5) {
                ForEach(Array(d.hosts.enumerated()), id: \.offset) { _, h in PulsHostZeile(host: h, t: t, schrift: 12, mitHinweis: true) }
            }
            Spacer(minLength: 0)
            HStack(alignment: .top, spacing: 8) {
                PulsGpuKarte(gpu: d.gpu, t: t, gross: true)
                PulsAlarmKarte(alarme: d.alarme, t: t, liste: 2)
            }
        }
    }

    // MARK: extraGroß

    private func extraGross(_ d: PulsDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            kopf(d, t)
            HStack(alignment: .top, spacing: 22) {
                VStack(alignment: .leading, spacing: 10) {
                    zusammenfassung(d, t, symbol: 26, titel: 20)
                    VStack(spacing: 5) {
                        ForEach(Array(d.hosts.enumerated()), id: \.offset) { _, h in PulsHostZeile(host: h, t: t, schrift: 12.5, mitHinweis: true) }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                Rectangle().fill(t.linie).frame(width: 1)
                VStack(spacing: 9) {
                    PulsGpuKarte(gpu: d.gpu, t: t, gross: true)
                    PulsAlarmKarte(alarme: d.alarme, t: t, liste: 4, seitRechts: true)
                    PulsDiensteKarte(daten: d, t: t)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }
}

// MARK: - Widget

private struct PulsWidgetInhalt: View {
    @Environment(\.widgetFamily) private var familie
    let eintrag: Eintrag<PulsDaten>

    var body: some View {
        PulsAnsicht(daten: eintrag.daten, offline: eintrag.offline, stand: eintrag.stand, groesse: familie.groesse, jetzt: eintrag.date)
            .widgetURL(URL(string: "cybersec-lagebild://systeme")!)
    }
}

struct InfrastrukturPulsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: "MeineWidgets.InfrastrukturPuls",
            provider: DatenProvider<PulsDaten>(
                schluessel: "infrastruktur-puls", minuten: 10, beispiel: .beispiel,
                laden: { try await InfrastrukturPulsQuelle.laden() })
        ) { eintrag in
            PulsWidgetInhalt(eintrag: eintrag)
                .containerBackground(for: .widget) { PulsFlaeche(stufe: eintrag.daten?.gesamt) }
        }
        .configurationDisplayName("Infrastruktur-Puls")
        .description("Erreichbarkeit der Rechner mit Antwortzeit, Prometheus-Alarme und GPU-Temperatur des Spark.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
        .contentMarginsDisabled()
    }
}

// MARK: - Vorschau

enum InfrastrukturPulsVorschau {
    @MainActor
    static func bilder(live: Bool) async -> [VorschauBild] {
        var daten = PulsDaten.beispiel
        if live {
            do { daten = try await InfrastrukturPulsQuelle.laden() } catch { print("Infrastruktur-Puls: Live-Abruf fehlgeschlagen (\(error)), nehme Beispieldaten") }
        }
        let d = daten
        func bild(_ name: String, _ g: Groesse, _ x: PulsDaten, offline: Bool = false) -> VorschauBild {
            VorschauBild(name, g, PulsAnsicht(daten: x, offline: offline, stand: offline ? Date().addingTimeInterval(-1_900) : nil, groesse: g)
                .background(PulsFlaeche(stufe: x.gesamt)))
        }
        var liste = Groesse.allCases.map { bild($0.rawValue, $0, d) }

        // Zusatzbilder: Ausfall, heiße GPU mit Alarm, Lücke bei Prometheus
        var stoerung = PulsDaten.beispiel
        stoerung.hosts[1].erreichbar = false; stoerung.hosts[1].ms = nil; stoerung.hosts[1].stufe = .kritisch
        stoerung.gpu = PulsGpu(temp: 88, abstand: 2, drossel: true)
        stoerung.alarme = [PulsAlarm(name: "SparkGpuThrottling", stufe: .kritisch, seit: Date().addingTimeInterval(-1_200)),
                           PulsAlarm(name: "HoheLast", stufe: .warnung, seit: Date().addingTimeInterval(-7_200))]
        stoerung.diensteOben = 21
        liste.append(bild("mittel-stoerung", .mittel, stoerung))
        liste.append(bild("gross-stoerung", .gross, stoerung))
        liste.append(bild("klein-stoerung", .klein, stoerung))
        var luecke = PulsDaten.beispiel
        luecke.alarme = nil; luecke.gpu = PulsGpu(temp: 55, abstand: nil, drossel: false); luecke.luecken = ["Alarme", "Drossel-Abstand"]
        liste.append(bild("mittel-luecke", .mittel, luecke))
        liste.append(bild("klein-offline", .klein, d, offline: true))
        return liste
    }
}
