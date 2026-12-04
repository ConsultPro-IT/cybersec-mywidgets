import WidgetKit
import SwiftUI

// Widget „Netz und Internet“: Download, Upload und Ping aus dem Speedtest mit Verlauf über etwa 14 Tage, Geräte im Netz
// (online, unbekannt, neue offene Ports) und das WLAN. Quellen: Speedtest (:7072), Lagebild (:7073 /api/network), Dashboard (:7070 /wlan.json).
// Teilquellen dürfen einzeln ausfallen. Größen: klein, mittel, groß, extraGroß. Klick öffnet den Bereich „Netz“ des Fensters „CyberSec-Lagebild“.

// MARK: - Daten

struct NetzDaten: Codable {
    var dl: Double?
    var ul: Double?
    var ping: Double?
    var messZeit: Date?
    /// Die letzten Messungen (höchstens 56, im 6-Stunden-Takt etwa 14 Tage), älteste zuerst
    var verlaufDl: [Double]
    var verlaufUl: [Double]
    var verlaufPing: [Double]
    var medianDl: Double?
    var medianUl: Double?
    var medianPing: Double?
    var geraeteOnline: Int?
    var unbekanntAnzahl: Int?
    /// Namen der unbekannten, erreichbaren Geräte (höchstens 5)
    var unbekannt: [String]
    var neuePorts: Int?
    var wlanAps: Int?
    var wlanApsOnline: Int?
    var wlanClients: Int?
    var wlanAuslastung: Int?
    /// Teilquellen, die nicht geantwortet haben („Speedtest“, „Geräte“, „WLAN“)
    var luecken: [String]
}

extension NetzDaten {
    /// Anteil des aktuellen Downloads am Üblichen (Median), `nil` ohne Werte
    var dlAnteil: Double? {
        guard let d = dl, let m = medianDl, m > 0 else { return nil }
        return d / m
    }

    var dlStufe: Stufe {
        guard let a = dlAnteil else { return .ok }
        if a < 0.6 { return .warnung }
        if a < 0.85 { return .hinweis }
        return .ok
    }

    var ulStufe: Stufe {
        guard let u = ul, let m = medianUl, m > 0 else { return .ok }
        if u / m < 0.6 { return .warnung }
        if u / m < 0.85 { return .hinweis }
        return .ok
    }

    var pingStufe: Stufe {
        guard let p = ping, let m = medianPing, m > 0 else { return .ok }
        if p > max(m * 3, m + 30) { return .warnung }
        if p > max(m * 2, m + 10) { return .hinweis }
        return .ok
    }

    var geraeteStufe: Stufe {
        var s = Stufe.ok
        let u = unbekanntAnzahl ?? 0
        if u >= 3 { s = .warnung } else if u > 0 { s = .hinweis }
        if (neuePorts ?? 0) > 0 { s = Swift.min(s, .hinweis) }
        return s
    }

    var wlanStufe: Stufe {
        if let a = wlanAps, let o = wlanApsOnline, o < a { return .warnung }
        return .ok
    }

    var gesamt: Stufe { Swift.min(Swift.min(dlStufe, ulStufe), Swift.min(pingStufe, Swift.min(geraeteStufe, wlanStufe))) }

    /// Der letzte Test ist deutlich älter als der Takt von sechs Stunden
    func messungVeraltet(_ jetzt: Date) -> Bool {
        guard let z = messZeit else { return false }
        return jetzt.timeIntervalSince(z) > 13 * 3600
    }

    /// Erfundene Beispieldaten für Galerie, Platzhalter und Vorschau
    static var beispiel: NetzDaten {
        // Schrittweise gerechnet, sonst braucht der Compiler zu lange für die Typen
        func reihe(_ grund: Double, _ ausschlag: Double, _ takt: Double, _ ausreisser: Int, _ tiefe: Double) -> [Double] {
            var r: [Double] = []
            for i in 0..<56 {
                var w: Double = grund + ausschlag * sin(Double(i) * takt)
                if i == ausreisser { w += tiefe }
                r.append(w)
            }
            return r
        }
        let dlReihe = reihe(148, 3, 0.7, 31, -46)
        let ulReihe = reihe(26, 0.5, 0.9, 31, -4)
        let pingReihe = reihe(4, 0.7, 1.3, 41, 24)
        return NetzDaten(
            dl: dlReihe.last, ul: ulReihe.last, ping: pingReihe.last, messZeit: Date().addingTimeInterval(-2 * 3600 - 600),
            verlaufDl: dlReihe, verlaufUl: ulReihe, verlaufPing: pingReihe,
            medianDl: 149, medianUl: 26, medianPing: 4,
            geraeteOnline: 24, unbekanntAnzahl: 2, unbekannt: ["Smart-Steckdose-3F2A", "Gast-Tablet"], neuePorts: 1,
            wlanAps: 2, wlanApsOnline: 2, wlanClients: 9, wlanAuslastung: 14,
            luecken: [])
    }
}

// MARK: - Quelle

enum NetzInternetQuelle {
    private struct Messung: Decodable { let ts: String?; let dl: Double?; let ul: Double?; let ping: Double? }
    private struct SpeedRoh: Decodable { let latest: Messung?; let history: [Messung]? }

    private static let zeitFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current   // die Zeit der Messung ist lokale Zeit ohne Zonenangabe
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f
    }()

    static func laden() async throws -> NetzDaten {
        async let speedTeil = try? Abruf.json(Konfiguration.nas(7072, "/"), als: SpeedRoh.self)
        async let netzTeil = try? Abruf.objekt(Konfiguration.nas(7073, "/api/network"), timeout: 10)
        async let wlanTeil = try? Abruf.objekt(Konfiguration.nas(7070, "/wlan.json"))
        let (speed, netz, wlan) = await (speedTeil, netzTeil, wlanTeil)
        if speed == nil && netz == nil && wlan == nil { throw URLError(.cannotConnectToHost) }

        var luecken: [String] = []
        var d = NetzDaten(dl: nil, ul: nil, ping: nil, messZeit: nil, verlaufDl: [], verlaufUl: [], verlaufPing: [],
                          medianDl: nil, medianUl: nil, medianPing: nil, geraeteOnline: nil, unbekanntAnzahl: nil, unbekannt: [],
                          neuePorts: nil, wlanAps: nil, wlanApsOnline: nil, wlanClients: nil, wlanAuslastung: nil, luecken: [])

        // Speedtest: Verlauf der letzten 56 Messungen, Median als „das Übliche“
        if let s = speed {
            var reihe = (s.history ?? []).filter { $0.dl != nil }
            if let l = s.latest, l.dl != nil, reihe.last?.ts != l.ts { reihe.append(l) }
            let fenster = Array(reihe.suffix(56))
            d.verlaufDl = fenster.compactMap { $0.dl }
            d.verlaufUl = fenster.compactMap { $0.ul }
            d.verlaufPing = fenster.compactMap { $0.ping }
            let aktuell = s.latest ?? fenster.last
            d.dl = aktuell?.dl; d.ul = aktuell?.ul; d.ping = aktuell?.ping
            d.messZeit = aktuell?.ts.flatMap { zeitFormat.date(from: $0) }
            d.medianDl = median(d.verlaufDl); d.medianUl = median(d.verlaufUl); d.medianPing = median(d.verlaufPing)
        } else { luecken.append("Speedtest") }

        // Geräte im Netz: online = erreichbar, unbekannt = erreichbar, aber weder bekannt noch ausgeblendet
        if let n = netz, let geraete = n["devices"] as? [[String: Any]] {
            let online = geraete.filter { ($0["alive"] as? Bool) == true }
            let fremd = online.filter { ($0["known"] as? Bool) != true && ($0["ignored"] as? Bool) != true }
            d.geraeteOnline = online.count
            d.unbekanntAnzahl = fremd.count
            d.unbekannt = fremd.prefix(5).map { g in
                let name = (g["name"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
                return name.isEmpty ? ((g["ip"] as? String) ?? "Unbenannt") : name
            }
            if let z = n["new_ports"] as? Int { d.neuePorts = z } else if let l = n["new_ports"] as? [Any] { d.neuePorts = l.count } else { d.neuePorts = 0 }
        } else { luecken.append("Geräte") }

        // WLAN (Omada über das Dashboard)
        if let w = wlan, let sm = w["summary"] as? [String: Any] {
            func zahl(_ k: String) -> Int? { (sm[k] as? NSNumber)?.intValue }
            d.wlanAps = zahl("aps"); d.wlanApsOnline = zahl("aps_online"); d.wlanClients = zahl("clients"); d.wlanAuslastung = zahl("util")
        } else { luecken.append("WLAN") }

        d.luecken = luecken
        return d
    }

    private static func median(_ werte: [Double]) -> Double? {
        guard !werte.isEmpty else { return nil }
        let s = werte.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}

// MARK: - Bausteine

private enum NetzText {
    /// „154“ ab 100, sonst eine Nachkommastelle („27,1“)
    static func rate(_ x: Double?) -> String {
        guard let x else { return "–" }
        return x >= 100 ? "\(Int(x.rounded()))" : Zahl.dez(x, 1)
    }

    static func messung(_ d: NetzDaten, _ jetzt: Date) -> String? {
        d.messZeit.map { "Messung \(Zeit.vor($0, jetzt: jetzt))" }
    }
}

/// Verlaufskurve mit Fläche, gestrichelter Linie beim Üblichen (Median) und Punkt beim letzten Wert.
/// Die Skala bleibt nah am Üblichen; Ausreißer laufen an den Rand, statt die Kurve flach zu drücken.
private struct NetzKurve: View {
    let werte: [Double]
    let median: Double?
    let farbe: Color
    let t: Thema
    /// Download und Upload: hoch ist gut. Ping: niedrig ist gut, die Skala beginnt bei null.
    var hochIstGut = true

    private var skala: (lo: Double, hi: Double) {
        let m = median ?? (werte.sorted()[werte.count / 2])
        if hochIstGut {
            let hi = max(m, werte.filter { $0 <= m * 1.5 }.max() ?? m) * 1.05
            return (m * 0.72, hi)
        }
        let innen = werte.filter { $0 <= m * 5 }.max() ?? m
        return (0, max(m * 2, innen) * 1.08)
    }

    var body: some View {
        Canvas { ctx, size in
            guard werte.count > 1 else { return }
            let (lo, hi) = skala
            let n = Double(werte.count - 1)
            func y(_ w: Double) -> CGFloat { size.height - 3 - CGFloat((min(max(w, lo), hi) - lo) / (hi - lo)) * (size.height - 8) }
            var punkte: [CGPoint] = []
            for (i, w) in werte.enumerated() { punkte.append(CGPoint(x: size.width * Double(i) / n, y: y(w))) }

            // Das Übliche als gestrichelte Linie
            if let m = median {
                var l = Path()
                l.move(to: CGPoint(x: 0, y: y(m)))
                l.addLine(to: CGPoint(x: size.width, y: y(m)))
                ctx.stroke(l, with: .color(t.text3.opacity(0.55)), style: StrokeStyle(lineWidth: 0.8, dash: [2.5, 3]))
            }
            var linie = Path()
            linie.addLines(punkte)
            var flaeche = linie
            flaeche.addLine(to: CGPoint(x: size.width, y: size.height))
            flaeche.addLine(to: CGPoint(x: 0, y: size.height))
            flaeche.closeSubpath()
            ctx.fill(flaeche, with: .linearGradient(Gradient(colors: [farbe.opacity(0.26), farbe.opacity(0)]),
                                                    startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            ctx.stroke(linie, with: .color(farbe), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            if let l = punkte.last {
                ctx.fill(Path(ellipseIn: CGRect(x: l.x - 5.5, y: l.y - 5.5, width: 11, height: 11)), with: .color(farbe.opacity(0.22)))
                ctx.fill(Path(ellipseIn: CGRect(x: l.x - 2.6, y: l.y - 2.6, width: 5.2, height: 5.2)), with: .color(farbe))
            }
        }
    }
}

private struct NetzKachel<Inhalt: View>: View {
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

/// Eine Messgröße mit Zahl, Einheit und Verlauf; `kurz` lässt Kurve und Median weg (nur Zahl)
private struct NetzBlock: View {
    let t: Thema
    let symbol: String
    let titel: String
    let wert: Double?
    let einheit: String
    let farbe: Color
    let stufe: Stufe
    let werte: [Double]
    let median: Double?
    var hochIstGut = true
    var zahlGroesse: CGFloat = 26
    var kurveHoehe: CGFloat = 42
    var textBreite: CGFloat = 112

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: symbol).font(.system(size: 9.5, weight: .bold)).foregroundStyle(farbe)
                    Text(titel.uppercased()).font(.system(size: 9.5, weight: .semibold)).tracking(0.9).foregroundStyle(t.text3).lineLimit(1)
                }
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(NetzText.rate(wert))
                        .font(.system(size: zahlGroesse, weight: .semibold))
                        .tracking(-0.7)
                        .monospacedDigit()
                        .foregroundStyle(stufe == .ok ? t.text : t.farbe(stufe))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(einheit).font(.system(size: 10.5)).foregroundStyle(t.text2).lineLimit(1)
                }
                if let m = median {
                    Text("üblich \(NetzText.rate(m))").font(.system(size: 10)).foregroundStyle(t.text3).lineLimit(1)
                }
            }
            .frame(width: textBreite, alignment: .leading)
            NetzKurve(werte: werte, median: median, farbe: stufe == .ok ? farbe : t.farbe(stufe), t: t, hochIstGut: hochIstGut)
                .frame(height: kurveHoehe)
        }
    }
}

/// Kleine Kennzahl für die schmale Spalte: Symbol, Zahl, Einheit
private struct NetzMini: View {
    let t: Thema
    let symbol: String
    let wert: Double?
    let einheit: String
    let farbe: Color
    let stufe: Stufe

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 9.5, weight: .bold)).foregroundStyle(farbe)
            Text(NetzText.rate(wert)).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(stufe == .ok ? t.text : t.farbe(stufe))
            Text(einheit).font(.system(size: 10)).foregroundStyle(t.text3)
        }
        .lineLimit(1)
        .fixedSize()
    }
}

/// Fläche des Widgets, getönt in der Stufenfarbe
struct NetzFlaeche: View {
    @Environment(\.colorScheme) private var schema
    let stufe: Stufe?

    var body: some View {
        let t = Thema.fuer(schema)
        WidgetFlaeche(toenung: stufe.map { t.farbe($0) })
    }
}

// MARK: - Ansicht

struct NetzAnsicht: View {
    @Environment(\.colorScheme) private var schema
    let daten: NetzDaten?
    let offline: Bool
    let stand: Date?
    let groesse: Groesse
    var jetzt: Date = Date()

    private var dlFarbe: Color { Thema.fuer(schema).akzent }
    private var ulFarbe: Color { Thema.fuer(schema).akzent2 }
    private var pingFarbe: Color { schema == .dark ? Color(hex: 0xf472b6) : Color(hex: 0xbe185d) }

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
                    KeineDaten(text: "Keine Daten vom Netz")
                }
            }
        }
        .padding(groesse == .klein ? 13 : 14)
    }

    private func kopf(_ d: NetzDaten?, _ t: Thema) -> some View {
        HStack(spacing: 6) {
            WidgetKopf(symbol: "network", titel: groesse == .klein ? "Netz" : "Netz und Internet",
                       zusatz: (offline || d == nil || groesse == .klein || !(d?.luecken.isEmpty ?? true)) ? nil : NetzText.messung(d!, jetzt),
                       farbe: d.map { t.farbe($0.gesamt) })
            if offline {
                if groesse == .klein { Chip(text: "Offline", farbe: t.warn, symbol: "wifi.slash").fixedSize() } else { OfflineMarke(stand: stand) }
            } else if let d, !d.luecken.isEmpty {
                Chip(text: (groesse == .klein || groesse == .mittel) ? "Lücke" : "Lücke: \(d.luecken.joined(separator: ", "))",
                     farbe: t.warn, symbol: "exclamationmark.triangle.fill").fixedSize()
            } else if let d, d.messungVeraltet(jetzt) {
                Chip(text: "Messung veraltet", farbe: t.warn, symbol: "clock.badge.exclamationmark").fixedSize()
            }
        }
    }

    // MARK: Geräte

    private func geraeteChips(_ d: NetzDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let u = d.unbekanntAnzahl {
                if u == 0 {
                    Chip(text: "alle bekannt", farbe: t.ok, symbol: "checkmark")
                } else {
                    Chip(text: "\(u) unbekannt", farbe: u >= 3 ? t.warn : t.hinweis, symbol: "questionmark.circle.fill")
                }
            }
            if let p = d.neuePorts, p > 0 {
                Chip(text: p == 1 ? "1 neuer Port" : "\(p) neue Ports", farbe: t.hinweis, symbol: "door.left.hand.open")
            }
        }
        .fixedSize()
    }

    private func wlanZeile(_ d: NetzDaten, _ t: Thema) -> some View {
        HStack(spacing: 6) {
            if d.wlanAps == nil && d.wlanClients == nil {
                Image(systemName: "wifi.exclamationmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(t.warn)
                Text("WLAN: keine Angabe").foregroundStyle(t.warn)
                Spacer(minLength: 0)
            } else {
                Image(systemName: "wifi").font(.system(size: 10, weight: .semibold)).foregroundStyle(d.wlanStufe == .ok ? t.akzent2 : t.warn)
                if let a = d.wlanAps, let o = d.wlanApsOnline {
                    Text("\(o) von \(a) Access Points").foregroundStyle(d.wlanStufe == .ok ? t.text2 : t.warn)
                }
                if let c = d.wlanClients { Text("· \(c) Clients").foregroundStyle(t.text2) }
                if let u = d.wlanAuslastung { Text("· \(u) % Funk").foregroundStyle(t.text3) }
                Spacer(minLength: 0)
            }
        }
        .font(.system(size: 10.5))
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }

    /// Liste der unbekannten Geräte (Namen), oder die Meldung, dass es keine gibt
    private func unbekanntListe(_ d: NetzDaten, _ t: Thema, _ hoechstens: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if d.unbekanntAnzahl == nil {
                HStack(spacing: 6) {
                    Image(systemName: "questionmark.circle.fill").font(.system(size: 11)).foregroundStyle(t.warn)
                    Text("Geräteliste fehlt").font(.system(size: 11.5, weight: .medium)).foregroundStyle(t.warn)
                }
            } else if d.unbekannt.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(t.ok)
                    Text("Keine unbekannten Geräte").font(.system(size: 11.5, weight: .medium)).foregroundStyle(t.text)
                }
            } else {
                ForEach(Array(d.unbekannt.prefix(hoechstens).enumerated()), id: \.offset) { _, n in
                    HStack(spacing: 6) {
                        Punkt(farbe: t.farbe(d.geraeteStufe), groesse: 6)
                        Text(n).font(.system(size: 11.5, weight: .medium)).foregroundStyle(t.text).lineLimit(1)
                    }
                }
                if (d.unbekanntAnzahl ?? 0) > hoechstens {
                    Text("+ \((d.unbekanntAnzahl ?? 0) - hoechstens) weitere").font(.system(size: 10)).foregroundStyle(t.text3)
                }
            }
        }
    }

    // MARK: klein

    private func klein(_ d: NetzDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            kopf(d, t)
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                Image(systemName: "arrow.down").font(.system(size: 10, weight: .bold)).foregroundStyle(dlFarbe)
                Text("DOWNLOAD").font(.system(size: 9.5, weight: .semibold)).tracking(0.9).foregroundStyle(t.text3)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(NetzText.rate(d.dl))
                    .font(.system(size: 32, weight: .semibold)).tracking(-1).monospacedDigit()
                    .foregroundStyle(d.dlStufe == .ok ? t.text : t.farbe(d.dlStufe)).lineLimit(1).minimumScaleFactor(0.7)
                Text("Mbit/s").font(.system(size: 10.5)).foregroundStyle(t.text2)
            }
            NetzKurve(werte: d.verlaufDl, median: d.medianDl, farbe: d.dlStufe == .ok ? dlFarbe : t.farbe(d.dlStufe), t: t)
                .frame(height: 22).padding(.top, 1)
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                Image(systemName: "laptopcomputer.and.iphone").font(.system(size: 10)).foregroundStyle(d.geraeteStufe < .ok ? t.farbe(d.geraeteStufe) : t.text3)
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(d.geraeteOnline.map(String.init) ?? "–") Geräte online")
                        .font(.system(size: 10.5, weight: .medium)).foregroundStyle(t.text).lineLimit(1)
                    if let u = d.unbekanntAnzahl, u > 0 {
                        Text("\(u) unbekannt").font(.system(size: 10.5, weight: .medium)).foregroundStyle(t.farbe(d.geraeteStufe)).lineLimit(1)
                    }
                }
            }
            .minimumScaleFactor(0.8)
        }
    }

    // MARK: mittel

    private func mittel(_ d: NetzDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            kopf(d, t)
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "arrow.down").font(.system(size: 11, weight: .bold)).foregroundStyle(dlFarbe)
                        Text(NetzText.rate(d.dl))
                            .font(.system(size: 31, weight: .semibold)).tracking(-0.9).monospacedDigit()
                            .foregroundStyle(d.dlStufe == .ok ? t.text : t.farbe(d.dlStufe)).lineLimit(1).minimumScaleFactor(0.7)
                        Text("Mbit/s").font(.system(size: 10.5)).foregroundStyle(t.text2)
                        Spacer(minLength: 0)
                        if d.dlStufe != .ok, let a = d.dlAnteil {
                            Chip(text: "−\(Int(((1 - a) * 100).rounded())) %", farbe: t.farbe(d.dlStufe)).fixedSize()
                        }
                    }
                    NetzKurve(werte: d.verlaufDl, median: d.medianDl, farbe: d.dlStufe == .ok ? dlFarbe : t.farbe(d.dlStufe), t: t)
                        .frame(height: 32)
                    HStack(spacing: 14) {
                        NetzMini(t: t, symbol: "arrow.up", wert: d.ul, einheit: "Mbit/s", farbe: ulFarbe, stufe: d.ulStufe)
                        NetzMini(t: t, symbol: "timer", wert: d.ping, einheit: "ms", farbe: pingFarbe, stufe: d.pingStufe)
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Rectangle().fill(t.linie).frame(width: 1).padding(.vertical, 2)
                VStack(alignment: .leading, spacing: 5) {
                    Text("GERÄTE").font(.system(size: 9.5, weight: .semibold)).tracking(0.9).foregroundStyle(t.text3)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(d.geraeteOnline.map(String.init) ?? "–")
                            .font(.system(size: 31, weight: .semibold)).tracking(-0.9).monospacedDigit().foregroundStyle(t.text)
                        Text("online").font(.system(size: 10.5)).foregroundStyle(t.text2)
                    }
                    geraeteChips(d, t)
                }
                .frame(width: 100, alignment: .leading)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: groß

    private func bloecke(_ d: NetzDaten, _ t: Thema, kurveHoehe: CGFloat, zahl: CGFloat, textBreite: CGFloat) -> some View {
        VStack(spacing: 9) {
            NetzBlock(t: t, symbol: "arrow.down", titel: "Download", wert: d.dl, einheit: "Mbit/s", farbe: dlFarbe, stufe: d.dlStufe,
                      werte: d.verlaufDl, median: d.medianDl, zahlGroesse: zahl, kurveHoehe: kurveHoehe, textBreite: textBreite)
            NetzBlock(t: t, symbol: "arrow.up", titel: "Upload", wert: d.ul, einheit: "Mbit/s", farbe: ulFarbe, stufe: d.ulStufe,
                      werte: d.verlaufUl, median: d.medianUl, zahlGroesse: zahl, kurveHoehe: kurveHoehe, textBreite: textBreite)
            NetzBlock(t: t, symbol: "timer", titel: "Ping", wert: d.ping, einheit: "ms", farbe: pingFarbe, stufe: d.pingStufe,
                      werte: d.verlaufPing, median: d.medianPing, hochIstGut: false, zahlGroesse: zahl, kurveHoehe: kurveHoehe, textBreite: textBreite)
        }
    }

    private func gross(_ d: NetzDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            kopf(d, t)
            bloecke(d, t, kurveHoehe: 44, zahl: 27, textBreite: 108)
            Text("Verlauf der letzten \(max(1, Int((Double(d.verlaufDl.count) / 4).rounded()))) Tage · gestrichelt: das Übliche")
                .font(.system(size: 9.5)).foregroundStyle(t.text3).lineLimit(1)
            Spacer(minLength: 0)
            NetzKachel(t: t, toenung: d.geraeteStufe < .ok ? t.farbe(d.geraeteStufe) : nil) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("GERÄTE").font(.system(size: 9.5, weight: .semibold)).tracking(0.9).foregroundStyle(t.text3)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(d.geraeteOnline.map(String.init) ?? "–").font(.system(size: 24, weight: .semibold)).tracking(-0.6).monospacedDigit().foregroundStyle(t.text)
                            Text("online").font(.system(size: 10.5)).foregroundStyle(t.text2)
                        }
                        if let p = d.neuePorts, p > 0 {
                            Text(p == 1 ? "1 neuer Port" : "\(p) neue Ports").font(.system(size: 10)).foregroundStyle(t.hinweis)
                        }
                    }
                    .frame(width: 86, alignment: .leading)
                    unbekanntListe(d, t, 2).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            wlanZeile(d, t)
        }
    }

    // MARK: extraGroß

    private func extraGross(_ d: NetzDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            kopf(d, t)
            HStack(alignment: .top, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    bloecke(d, t, kurveHoehe: 62, zahl: 30, textBreite: 118)
                    Text("Verlauf der letzten \(max(1, Int((Double(d.verlaufDl.count) / 4).rounded()))) Tage · gestrichelt: das Übliche")
                        .font(.system(size: 9.5)).foregroundStyle(t.text3).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                Rectangle().fill(t.linie).frame(width: 1)
                VStack(alignment: .leading, spacing: 10) {
                    NetzKachel(t: t, toenung: d.geraeteStufe < .ok ? t.farbe(d.geraeteStufe) : nil) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("GERÄTE IM NETZ").font(.system(size: 9.5, weight: .semibold)).tracking(0.9).foregroundStyle(t.text3)
                            HStack(alignment: .firstTextBaseline, spacing: 5) {
                                Text(d.geraeteOnline.map(String.init) ?? "–").font(.system(size: 28, weight: .semibold)).tracking(-0.8).monospacedDigit().foregroundStyle(t.text)
                                Text("online").font(.system(size: 11)).foregroundStyle(t.text2)
                                Spacer(minLength: 0)
                                if let p = d.neuePorts, p > 0 {
                                    Chip(text: p == 1 ? "1 neuer Port" : "\(p) neue Ports", farbe: t.hinweis, symbol: "door.left.hand.open").fixedSize()
                                }
                            }
                            unbekanntListe(d, t, 4)
                        }
                    }
                    NetzKachel(t: t, toenung: d.wlanStufe < .ok ? t.farbe(d.wlanStufe) : nil) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("WLAN").font(.system(size: 9.5, weight: .semibold)).tracking(0.9).foregroundStyle(t.text3)
                            wlanZeile(d, t)
                            if let u = d.wlanAuslastung {
                                Balken(anteil: Double(u) / 100, farbe: u > 70 ? t.warn : t.akzent2, hoehe: 5)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }
}

// MARK: - Widget

private struct NetzWidgetInhalt: View {
    @Environment(\.widgetFamily) private var familie
    let eintrag: Eintrag<NetzDaten>

    var body: some View {
        NetzAnsicht(daten: eintrag.daten, offline: eintrag.offline, stand: eintrag.stand, groesse: familie.groesse, jetzt: eintrag.date)
            .widgetURL(URL(string: "cybersec-lagebild://netz")!)
    }
}

struct NetzInternetWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: "MeineWidgets.NetzInternet",
            provider: DatenProvider<NetzDaten>(
                schluessel: "netz-internet", minuten: 15, beispiel: .beispiel,
                laden: { try await NetzInternetQuelle.laden() })
        ) { eintrag in
            NetzWidgetInhalt(eintrag: eintrag)
                .containerBackground(for: .widget) { NetzFlaeche(stufe: eintrag.daten?.gesamt) }
        }
        .configurationDisplayName("Netz und Internet")
        .description("Download, Upload und Ping mit Verlauf, Geräte im Netz, unbekannte Geräte und WLAN.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
        .contentMarginsDisabled()
    }
}

// MARK: - Vorschau

enum NetzInternetVorschau {
    @MainActor
    static func bilder(live: Bool) async -> [VorschauBild] {
        var daten = NetzDaten.beispiel
        if live {
            do { daten = try await NetzInternetQuelle.laden() } catch { print("Netz und Internet: Live-Abruf fehlgeschlagen (\(error)), nehme Beispieldaten") }
        }
        let d = daten
        func bild(_ name: String, _ g: Groesse, _ x: NetzDaten, offline: Bool = false) -> VorschauBild {
            VorschauBild(name, g, NetzAnsicht(daten: x, offline: offline, stand: offline ? Date().addingTimeInterval(-2_400) : nil, groesse: g)
                .background(NetzFlaeche(stufe: x.gesamt)))
        }
        var liste = Groesse.allCases.map { bild($0.rawValue, $0, d) }

        // Zusatzbilder: schlechter Download mit vielen Unbekannten, Lücken, Offline
        var schlecht = NetzDaten.beispiel
        schlecht.dl = 61; schlecht.verlaufDl[schlecht.verlaufDl.count - 1] = 61
        schlecht.unbekanntAnzahl = 4; schlecht.unbekannt = ["Smart-Steckdose-3F2A", "Gast-Tablet", "PC-0A-11-22", "Kamera-Flur"]
        liste.append(bild("mittel-schlecht", .mittel, schlecht))
        liste.append(bild("gross-schlecht", .gross, schlecht))
        var ruhig = NetzDaten.beispiel
        ruhig.unbekanntAnzahl = 0; ruhig.unbekannt = []; ruhig.neuePorts = 0
        ruhig.dl = 150; ruhig.verlaufDl[ruhig.verlaufDl.count - 1] = 150
        liste.append(bild("mittel-ruhig", .mittel, ruhig))
        var luecke = NetzDaten.beispiel
        luecke.geraeteOnline = nil; luecke.unbekanntAnzahl = nil; luecke.unbekannt = []; luecke.neuePorts = nil
        luecke.wlanAps = nil; luecke.wlanApsOnline = nil; luecke.wlanClients = nil; luecke.wlanAuslastung = nil
        luecke.luecken = ["Geräte", "WLAN"]
        liste.append(bild("mittel-luecke", .mittel, luecke))
        liste.append(bild("gross-luecke", .gross, luecke))
        liste.append(bild("klein-offline", .klein, d, offline: true))
        return liste
    }
}
