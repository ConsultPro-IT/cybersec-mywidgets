import WidgetKit
import SwiftUI

// Widget „Wetter“: Open-Meteo (Vorhersage) und Brightsky (Warnungen des Deutschen Wetterdienstes), beides ohne Schlüssel.
// Aufbau: Daten (aufbereitet, klein) → Quelle (laden) → Ansicht (reine View, zeichnet auch die Vorschau) → Widget.
// Das Widget „Heute“ nutzt WetterQuelle, WetterDaten und die kleinen Ansichten dieser Datei mit.

// MARK: - Daten

struct WetterJetzt: Codable {
    var temperatur: Double
    var gefuehlt: Double
    var code: Int
    /// km/h
    var wind: Double
    /// mm in der letzten Stunde
    var niederschlag: Double
    var tag: Bool
}

struct WetterStunde: Codable {
    var zeit: Date
    var temperatur: Double
    var code: Int
    /// Regenwahrscheinlichkeit in Prozent
    var regen: Int
    var tag: Bool
}

struct WetterTag: Codable {
    var datum: Date
    var code: Int
    var maximal: Double
    var minimal: Double
    var regen: Int
    var aufgang: Date
    var untergang: Date
}

struct WetterWarnung: Codable {
    var titel: String
    var stufe: Stufe
}

struct WetterDaten: Codable {
    var ort: String
    var jetzt: WetterJetzt
    /// Stundenwerte ab 00:00 des heutigen Tages, etwa 36 Stunden
    var stunden: [WetterStunde]
    var tage: [WetterTag]
    var warnungen: [WetterWarnung]
}

enum WetterRechnung {
    /// Gregorianisch, Woche beginnt am Montag
    static let kal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        return c
    }()

    static func stunde(_ d: Date) -> Int { kal.component(.hour, from: d) }
}

extension WetterDaten {
    /// Der Tag, auf den `jetzt` fällt (sonst der erste der Vorhersage)
    func heute(_ jetzt: Date) -> WetterTag? {
        tage.first { WetterRechnung.kal.isDate($0.datum, inSameDayAs: jetzt) } ?? tage.first
    }

    /// Die nächsten Stundenwerte, beginnend mit der laufenden Stunde
    func ab(_ jetzt: Date, anzahl: Int) -> [WetterStunde] {
        Array(stunden.filter { $0.zeit > jetzt.addingTimeInterval(-3600) }.prefix(anzahl))
    }

    /// Volle Stunden der nächsten Stunden (zum Neuzeichnen der Stundenleiste)
    func stundenZeitpunkte(ab jetzt: Date, anzahl: Int = 4) -> [Date] {
        let kal = WetterRechnung.kal
        guard let voll = kal.dateInterval(of: .hour, for: jetzt)?.end else { return [] }
        return (0..<anzahl).compactMap { kal.date(byAdding: .hour, value: $0, to: voll) }
    }
}

// MARK: - Wettercode (WMO)

enum WetterCode {
    static func text(_ code: Int) -> String {
        switch code {
        case 0: return "Klar"
        case 1: return "Überwiegend klar"
        case 2: return "Teils bewölkt"
        case 3: return "Bedeckt"
        case 45: return "Nebel"
        case 48: return "Reifnebel"
        case 51: return "Leichter Nieselregen"
        case 53: return "Nieselregen"
        case 55: return "Starker Nieselregen"
        case 56, 57: return "Gefrierender Nieselregen"
        case 61: return "Leichter Regen"
        case 63: return "Regen"
        case 65: return "Starker Regen"
        case 66, 67: return "Gefrierender Regen"
        case 71: return "Leichter Schneefall"
        case 73: return "Schneefall"
        case 75: return "Starker Schneefall"
        case 77: return "Schneegriesel"
        case 80: return "Leichte Schauer"
        case 81: return "Schauer"
        case 82: return "Starke Schauer"
        case 85: return "Leichte Schneeschauer"
        case 86: return "Schneeschauer"
        case 95: return "Gewitter"
        case 96: return "Gewitter mit Hagel"
        case 99: return "Schweres Gewitter"
        default: return "Wetter"
        }
    }

    static func symbol(_ code: Int, tag: Bool) -> String {
        switch code {
        case 0: return tag ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return tag ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55: return "cloud.drizzle.fill"
        case 56, 57, 66, 67: return "cloud.sleet.fill"
        case 61, 63: return "cloud.rain.fill"
        case 65, 82: return "cloud.heavyrain.fill"
        case 71, 73, 75, 85, 86: return "cloud.snow.fill"
        case 77: return "snowflake"
        case 80, 81: return tag ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case 95: return "cloud.bolt.fill"
        case 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    /// Farben der drei Symbolebenen auf hellem Grund (Reihenfolge wie bei SF Symbols: Wolke bzw. Hauptform, dann Sonne/Regen, dann Regen)
    static func paletteHell(_ symbol: String) -> [Color] {
        let wolke = Color(hex: 0x8497b0), sonne = Color(hex: 0xf5a30a), regen = Color(hex: 0x3b82f6)
        let mond = Color(hex: 0x6b7bdc), schnee = Color(hex: 0x60a5fa), blitz = Color(hex: 0xf59e0b), nebel = Color(hex: 0x94a3b8)
        switch symbol {
        case "sun.max.fill": return [sonne, sonne, sonne]
        case "moon.stars.fill": return [mond, sonne, sonne]
        case "cloud.sun.fill": return [wolke, sonne, sonne]
        case "cloud.moon.fill": return [wolke, mond, mond]
        case "cloud.fog.fill": return [wolke, nebel, nebel]
        case "cloud.drizzle.fill", "cloud.rain.fill", "cloud.heavyrain.fill": return [wolke, regen, regen]
        case "cloud.sleet.fill": return [wolke, schnee, regen]
        case "cloud.snow.fill": return [wolke, schnee, schnee]
        case "snowflake": return [schnee, schnee, schnee]
        case "cloud.sun.rain.fill": return [wolke, sonne, regen]
        case "cloud.moon.rain.fill": return [wolke, mond, regen]
        case "cloud.bolt.fill": return [wolke, blitz, blitz]
        case "cloud.bolt.rain.fill": return [wolke, blitz, regen]
        default: return [wolke, wolke, wolke]
        }
    }

    /// Grundstimmung für den zarten Farbschein im Hintergrund
    static func stimmung(_ code: Int, tag: Bool) -> Color {
        switch code {
        case 0, 1, 2: return tag ? Color(hex: 0xfbbf24) : Color(hex: 0x8b9cff)
        case 51...67, 80...82: return Color(hex: 0x60a5fa)
        case 71...77, 85, 86: return Color(hex: 0x93c5fd)
        case 95...99: return Color(hex: 0xc084fc)
        default: return Color(hex: 0x94a3b8)
        }
    }

    /// Farbverlauf der Temperaturbalken: kalt blau, mild grün, warm gelb, heiß rot
    static func temperaturFarbe(_ grad: Double) -> Color {
        let stufen: [(Double, UInt32)] = [(-10, 0x60a5fa), (0, 0x7dd3fc), (10, 0x5eead4), (20, 0xfbbf24), (30, 0xf87171)]
        if grad <= stufen[0].0 { return Color(hex: stufen[0].1) }
        for i in 1..<stufen.count where grad <= stufen[i].0 {
            let (a, ca) = stufen[i - 1], (b, cb) = stufen[i]
            let f = (grad - a) / (b - a)
            return mische(ca, cb, f)
        }
        return Color(hex: stufen[stufen.count - 1].1)
    }

    private static func mische(_ a: UInt32, _ b: UInt32, _ f: Double) -> Color {
        func teil(_ v: UInt32, _ s: UInt32) -> Double { Double((v >> s) & 0xff) }
        let r = teil(a, 16) + (teil(b, 16) - teil(a, 16)) * f
        let g = teil(a, 8) + (teil(b, 8) - teil(a, 8)) * f
        let bl = teil(a, 0) + (teil(b, 0) - teil(a, 0)) * f
        return Color(.sRGB, red: r / 255, green: g / 255, blue: bl / 255, opacity: 1)
    }
}

// MARK: - Quelle

enum WetterQuelle {
    private static let blau = Color(hex: 0x60a5fa)

    /// Holt Vorhersage und Warnungen gleichzeitig. Fehler der Warnungen kippen das Widget nicht.
    static func laden() async throws -> WetterDaten {
        async let vorhersage = vorhersageHolen()
        async let warnungen = warnungenHolen()
        var daten = try await vorhersage
        daten.warnungen = await warnungen
        return daten
    }

    // Open-Meteo: ein Aufruf für jetzt, Stunden und Tage
    private struct Antwort: Decodable {
        struct Aktuell: Decodable {
            let temperatur: Double
            let gefuehlt: Double
            let code: Double
            let wind: Double
            let niederschlag: Double
            let istTag: Double
            enum CodingKeys: String, CodingKey {
                case temperatur = "temperature_2m", gefuehlt = "apparent_temperature", code = "weather_code"
                case wind = "wind_speed_10m", niederschlag = "precipitation", istTag = "is_day"
            }
        }
        struct Stuendlich: Decodable {
            let zeit: [String]
            let temperatur: [Double?]
            let code: [Double?]
            let regen: [Double?]
            enum CodingKeys: String, CodingKey {
                case zeit = "time", temperatur = "temperature_2m", code = "weather_code", regen = "precipitation_probability"
            }
        }
        struct Taeglich: Decodable {
            let zeit: [String]
            let code: [Double?]
            let maximal: [Double?]
            let minimal: [Double?]
            let aufgang: [String?]
            let untergang: [String?]
            let regen: [Double?]
            enum CodingKeys: String, CodingKey {
                case zeit = "time", code = "weather_code", maximal = "temperature_2m_max", minimal = "temperature_2m_min"
                case aufgang = "sunrise", untergang = "sunset", regen = "precipitation_probability_max"
            }
        }
        let timezone: String
        let current: Aktuell
        let hourly: Stuendlich
        let daily: Taeglich
    }

    private static func vorhersageHolen() async throws -> WetterDaten {
        var k = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        k.queryItems = [
            URLQueryItem(name: "latitude", value: "\(Konfiguration.ortBreite)"),
            URLQueryItem(name: "longitude", value: "\(Konfiguration.ortLaenge)"),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,weather_code,wind_speed_10m,precipitation,is_day"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,precipitation_probability_max"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "7"),
        ]
        let a: Antwort = try await Abruf.json(k.url!, timeout: 10)

        // Zeiten kommen ohne Zeitzone („2026-12-04T09:00“) in der Ortszeit des Standorts
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: a.timezone) ?? .current
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        let tagFormat = DateFormatter()
        tagFormat.locale = f.locale
        tagFormat.timeZone = f.timeZone
        tagFormat.dateFormat = "yyyy-MM-dd"

        var tage: [WetterTag] = []
        for i in a.daily.zeit.indices {
            guard let datum = tagFormat.date(from: a.daily.zeit[i]),
                  let max = a.daily.maximal[i], let min = a.daily.minimal[i],
                  let auf = a.daily.aufgang[i].flatMap({ f.date(from: $0) }),
                  let unter = a.daily.untergang[i].flatMap({ f.date(from: $0) }) else { continue }
            tage.append(WetterTag(datum: datum, code: Int(a.daily.code[i] ?? 3), maximal: max, minimal: min,
                                  regen: Int((a.daily.regen[i] ?? 0).rounded()), aufgang: auf, untergang: unter))
        }
        guard !tage.isEmpty else { throw URLError(.cannotParseResponse) }

        // Stundenwerte: ab 00:00 des heutigen Tages, 36 Stück; Tag oder Nacht aus Auf- und Untergang des jeweiligen Tages
        let kal = WetterRechnung.kal
        var stunden: [WetterStunde] = []
        for i in a.hourly.zeit.indices {
            guard let z = f.date(from: a.hourly.zeit[i]), let temp = a.hourly.temperatur[i] else { continue }
            let sonne = tage.first { kal.isDate($0.datum, inSameDayAs: z) }
            let tag = sonne.map { z >= $0.aufgang.addingTimeInterval(-1800) && z < $0.untergang } ?? true
            stunden.append(WetterStunde(zeit: z, temperatur: temp, code: Int(a.hourly.code[i] ?? 3),
                                        regen: Int((a.hourly.regen[i] ?? 0).rounded()), tag: tag))
            if stunden.count >= 36 { break }
        }

        let c = a.current
        let jetzt = WetterJetzt(temperatur: c.temperatur, gefuehlt: c.gefuehlt, code: Int(c.code), wind: c.wind,
                                niederschlag: c.niederschlag, tag: c.istTag > 0)
        return WetterDaten(ort: Konfiguration.ortName, jetzt: jetzt, stunden: stunden, tage: tage, warnungen: [])
    }

    // Brightsky: Warnungen des DWD für den Standort. Jede Störung ergibt einfach „keine Warnung“.
    private static func warnungenHolen() async -> [WetterWarnung] {
        var k = URLComponents(string: "https://api.brightsky.dev/alerts")!
        k.queryItems = [
            URLQueryItem(name: "lat", value: "\(Konfiguration.ortBreite)"),
            URLQueryItem(name: "lon", value: "\(Konfiguration.ortLaenge)"),
        ]
        guard let url = k.url, let o = try? await Abruf.objekt(url, timeout: 8),
              let liste = o["alerts"] as? [[String: Any]] else { return [] }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso2 = ISO8601DateFormatter()
        func zeit(_ s: Any?) -> Date? {
            guard let s = s as? String else { return nil }
            return iso.date(from: s) ?? iso2.date(from: s)
        }
        let jetzt = Date()
        var out: [WetterWarnung] = []
        for a in liste {
            if let ende = zeit(a["expires"]), ende < jetzt { continue }
            if let beginn = zeit(a["onset"]), beginn > jetzt.addingTimeInterval(12 * 3600) { continue }
            let titel = (a["event_de"] as? String) ?? (a["headline_de"] as? String) ?? "Wetterwarnung"
            let stufe: Stufe
            switch (a["severity"] as? String)?.lowercased() {
            case "extreme", "severe": stufe = .kritisch
            case "moderate": stufe = .warnung
            default: stufe = .hinweis
            }
            if !out.contains(where: { $0.titel == titel }) { out.append(WetterWarnung(titel: titel, stufe: stufe)) }
        }
        return Array(out.sorted { $0.stufe < $1.stufe }.prefix(3))
    }
}

// MARK: - Kleine Bausteine (auch vom Widget „Heute“ genutzt)

struct WetterSymbol: View {
    @Environment(\.colorScheme) private var schema
    let code: Int
    let tag: Bool
    var groesse: CGFloat = 22

    var body: some View {
        let name = WetterCode.symbol(code, tag: tag)
        // Dunkel: die mehrfarbigen Symbole des Systems. Hell: die Wolken sind dort weiß und verschwänden auf hellem Grund,
        // deshalb eigene Farben je Ebene (Wolke grau, Sonne gelb, Regen blau).
        if schema == .dark {
            Image(systemName: name).symbolRenderingMode(.multicolor).font(.system(size: groesse))
        } else {
            let f = WetterCode.paletteHell(name)
            Image(systemName: name).symbolRenderingMode(.palette)
                .foregroundStyle(f[0], f[1], f[2])
                .font(.system(size: groesse))
        }
    }
}

/// Eine Kopfzeile mit Ort; bei Netzausfall die Offline-Marke, bei Warnungen ein Warnzeichen
struct WetterKopf: View {
    @Environment(\.colorScheme) private var schema
    let daten: WetterDaten
    let offline: Bool
    let stand: Date?
    /// Warnung als Chip rechts in der Kopfzeile (für Größen, die keine eigene Warnzeile haben)
    var warnChip = false

    var body: some View {
        let t = Thema.fuer(schema)
        HStack(spacing: 6) {
            WidgetKopf(symbol: "location.fill", titel: daten.ort, farbe: t.akzent2)
            if offline {
                OfflineMarke(stand: stand)
            } else if warnChip, !daten.warnungen.isEmpty {
                WetterWarnZeile(warnungen: daten.warnungen)
            }
        }
    }
}

struct WetterWarnZeile: View {
    @Environment(\.colorScheme) private var schema
    let warnungen: [WetterWarnung]

    var body: some View {
        let t = Thema.fuer(schema)
        if let w = warnungen.first {
            let farbe = t.farbe(w.stufe)
            let mehr = warnungen.count > 1 ? " +\(warnungen.count - 1)" : ""
            HStack(spacing: 5) {
                Image(systemName: w.stufe.symbol).font(.system(size: 10, weight: .semibold))
                Text("Warnung: \(w.titel)\(mehr)").lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(farbe)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(farbe.opacity(0.15)))
        }
    }
}

/// Einzelner Messwert mit Symbol: „wind  11 km/h“
struct WetterFakt: View {
    @Environment(\.colorScheme) private var schema
    let symbol: String
    let text: String
    var farbe: Color? = nil

    var body: some View {
        let t = Thema.fuer(schema)
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 10.5, weight: .medium)).foregroundStyle(farbe ?? t.text3)
            Text(text).font(.system(size: 11.5, weight: .medium)).foregroundStyle(t.text2).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

/// Stundenleiste: Uhrzeit, Symbol, Temperatur, Regenwahrscheinlichkeit
struct WetterStundenLeiste: View {
    @Environment(\.colorScheme) private var schema
    let stunden: [WetterStunde]
    var symbolGroesse: CGFloat = 19
    var zeigeRegen = true
    /// Nur die Stunde („10“) statt „10 Uhr“, wenn die Spalten schmal sind
    var kurz = false

    var body: some View {
        let t = Thema.fuer(schema)
        HStack(spacing: 0) {
            ForEach(Array(stunden.enumerated()), id: \.offset) { i, s in
                VStack(spacing: 4) {
                    Text(i == 0 ? "Jetzt" : (kurz ? "\(WetterRechnung.stunde(s.zeit))" : "\(WetterRechnung.stunde(s.zeit)) Uhr"))
                        .font(.system(size: 9.5, weight: i == 0 ? .semibold : .regular))
                        .foregroundStyle(i == 0 ? t.text : t.text3)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    WetterSymbol(code: s.code, tag: s.tag, groesse: symbolGroesse)
                        .frame(height: symbolGroesse + 2)
                    Text(Zahl.grad(s.temperatur))
                        .font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(t.text)
                    if zeigeRegen {
                        Text(s.regen >= 20 ? "\(s.regen) %" : " ")
                            .font(.system(size: 9, weight: .medium)).monospacedDigit()
                            .foregroundStyle(Color(hex: 0x60a5fa))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(i == 0 ? t.flaeche2.opacity(t.dunkel ? 0.55 : 0.9) : .clear))
            }
        }
    }
}

/// Tagesspanne als Balken innerhalb der Spanne der ganzen Woche
struct WetterBalken: View {
    @Environment(\.colorScheme) private var schema
    let tief: Double
    let hoch: Double
    let gesamtTief: Double
    let gesamtHoch: Double

    var body: some View {
        let t = Thema.fuer(schema)
        GeometryReader { g in
            let spanne = max(gesamtHoch - gesamtTief, 1)
            let x0 = g.size.width * (tief - gesamtTief) / spanne
            let x1 = g.size.width * (hoch - gesamtTief) / spanne
            ZStack(alignment: .leading) {
                Capsule().fill(t.linie)
                Capsule()
                    .fill(LinearGradient(colors: [WetterCode.temperaturFarbe(tief), WetterCode.temperaturFarbe(hoch)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(6, x1 - x0))
                    .offset(x: x0)
            }
        }
        .frame(height: 5)
    }
}

struct WetterTageListe: View {
    @Environment(\.colorScheme) private var schema
    let tage: [WetterTag]
    let jetzt: Date
    var zeilenHoehe: CGFloat = 24
    var symbolGroesse: CGFloat = 15

    var body: some View {
        let t = Thema.fuer(schema)
        let tief = tage.map { $0.minimal }.min() ?? 0
        let hoch = tage.map { $0.maximal }.max() ?? 1
        VStack(spacing: 0) {
            ForEach(Array(tage.enumerated()), id: \.offset) { i, tag in
                HStack(spacing: 6) {
                    Text(i == 0 ? "Heute" : Zeit.wochentag(tag.datum))
                        .font(.system(size: 12.5, weight: i == 0 ? .semibold : .medium))
                        .foregroundStyle(i == 0 ? t.text : t.text2)
                        .frame(width: 42, alignment: .leading)
                    WetterSymbol(code: tag.code, tag: true, groesse: symbolGroesse).frame(width: 24)
                    Text(tag.regen >= 20 ? "\(tag.regen) %" : "")
                        .font(.system(size: 9.5, weight: .medium)).monospacedDigit()
                        .foregroundStyle(Color(hex: 0x60a5fa))
                        .frame(width: 28, alignment: .trailing)
                    Text(Zahl.grad(tag.minimal))
                        .font(.system(size: 12, weight: .medium)).monospacedDigit()
                        .foregroundStyle(t.text3)
                        .frame(width: 30, alignment: .trailing)
                    WetterBalken(tief: tag.minimal, hoch: tag.maximal, gesamtTief: tief, gesamtHoch: hoch)
                    Text(Zahl.grad(tag.maximal))
                        .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(t.text)
                        .frame(width: 30, alignment: .leading)
                }
                .frame(height: zeilenHoehe)
                if i < tage.count - 1 { Rectangle().fill(t.linie.opacity(0.6)).frame(height: 0.5) }
            }
        }
    }
}

/// Großer Temperaturblock: Zahl, Beschreibung, gefühlt, Höchst- und Tiefstwert
struct WetterJetztBlock: View {
    @Environment(\.colorScheme) private var schema
    let daten: WetterDaten
    let jetzt: Date
    var zahlGroesse: CGFloat = 46
    var symbolGroesse: CGFloat = 32
    var mitSymbol = true
    var zeigeGefuehlt = true
    /// Beschreibung und Höchst-/Tiefstwert neben der Zahl statt darunter (spart Höhe)
    var seitlich = false

    var body: some View {
        if seitlich { seitlichBody } else { gestapeltBody }
    }

    private var seitlichBody: some View {
        let t = Thema.fuer(schema)
        let tag = daten.heute(jetzt)
        return HStack(alignment: .center, spacing: 10) {
            Text(Zahl.grad(daten.jetzt.temperatur))
                .font(.system(size: zahlGroesse, weight: .semibold))
                .tracking(-zahlGroesse * 0.03)
                .foregroundStyle(t.text)
                .lineLimit(1).minimumScaleFactor(0.7)
            VStack(alignment: .leading, spacing: 2) {
                Text(WetterCode.text(daten.jetzt.code))
                    .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(t.text)
                    .lineLimit(1).minimumScaleFactor(0.8)
                if let tag {
                    HStack(spacing: 8) {
                        HStack(spacing: 2) {
                            Image(systemName: "arrow.up").font(.system(size: 9, weight: .bold))
                            Text(Zahl.grad(tag.maximal)).monospacedDigit()
                        }
                        HStack(spacing: 2) {
                            Image(systemName: "arrow.down").font(.system(size: 9, weight: .bold))
                            Text(Zahl.grad(tag.minimal)).monospacedDigit()
                        }
                    }
                    .font(.system(size: 11.5, weight: .medium)).foregroundStyle(t.text2)
                }
            }
            if mitSymbol {
                Spacer(minLength: 0)
                WetterSymbol(code: daten.jetzt.code, tag: daten.jetzt.tag, groesse: symbolGroesse)
            }
        }
    }

    private var gestapeltBody: some View {
        let t = Thema.fuer(schema)
        let tag = daten.heute(jetzt)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 6) {
                Text(Zahl.grad(daten.jetzt.temperatur))
                    .font(.system(size: zahlGroesse, weight: .semibold))
                    .tracking(-zahlGroesse * 0.03)
                    .foregroundStyle(t.text)
                    .lineLimit(1).minimumScaleFactor(0.7)
                if mitSymbol {
                    Spacer(minLength: 0)
                    WetterSymbol(code: daten.jetzt.code, tag: daten.jetzt.tag, groesse: symbolGroesse)
                        .padding(.top, 2)
                }
            }
            Text(WetterCode.text(daten.jetzt.code))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(t.text2)
                .lineLimit(1).minimumScaleFactor(0.8)
            HStack(spacing: 8) {
                if let tag {
                    HStack(spacing: 2) {
                        Image(systemName: "arrow.up").font(.system(size: 9, weight: .bold))
                        Text(Zahl.grad(tag.maximal)).monospacedDigit()
                    }
                    HStack(spacing: 2) {
                        Image(systemName: "arrow.down").font(.system(size: 9, weight: .bold))
                        Text(Zahl.grad(tag.minimal)).monospacedDigit()
                    }
                }
                if zeigeGefuehlt {
                    Text("Gefühlt \(Zahl.grad(daten.jetzt.gefuehlt))").monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(t.text3)
        }
    }
}

// MARK: - Ansicht

struct WetterAnsicht: View {
    @Environment(\.colorScheme) private var schema
    let daten: WetterDaten?
    let offline: Bool
    let stand: Date?
    let jetzt: Date
    let groesse: Groesse

    var body: some View {
        let t = Thema.fuer(schema)
        Group {
            if let d = daten {
                inhalt(d, t)
            } else {
                KeineDaten(text: "Kein Wetter abrufbar")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(schein(t))
    }

    /// Zarter Farbschein oben rechts in der Stimmung des Wetters
    private func schein(_ t: Thema) -> some View {
        let farbe = daten.map { WetterCode.stimmung($0.jetzt.code, tag: $0.jetzt.tag) } ?? t.akzent
        return RadialGradient(colors: [farbe.opacity(t.dunkel ? 0.14 : 0.14), .clear],
                              center: UnitPoint(x: 0.95, y: 0.02), startRadius: 0, endRadius: 220)
    }

    @ViewBuilder
    private func inhalt(_ d: WetterDaten, _ t: Thema) -> some View {
        switch groesse {
        case .klein: klein(d, t)
        case .mittel: mittel(d, t)
        case .gross: gross(d, t)
        case .extraGross: extraGross(d, t)
        }
    }

    private func tagText(_ d: WetterDaten) -> String {
        guard let tag = d.heute(jetzt) else { return "" }
        return "Regen \(tag.regen) %"
    }

    private func klein(_ d: WetterDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            WetterKopf(daten: d, offline: offline, stand: stand)
            Spacer(minLength: 4)
            WetterJetztBlock(daten: d, jetzt: jetzt, zahlGroesse: 44, symbolGroesse: 28, zeigeGefuehlt: false)
            Spacer(minLength: 6)
            HStack(spacing: 4) {
                Image(systemName: "umbrella.fill").font(.system(size: 10)).foregroundStyle(Color(hex: 0x60a5fa))
                Text(tagText(d)).font(.system(size: 11.5, weight: .medium)).foregroundStyle(t.text2).monospacedDigit()
                Spacer(minLength: 0)
                if let w = d.warnungen.first {
                    Image(systemName: w.stufe.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(t.farbe(w.stufe))
                }
            }
        }
    }

    private func mittel(_ d: WetterDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            WetterKopf(daten: d, offline: offline, stand: stand)
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    WetterJetztBlock(daten: d, jetzt: jetzt, zahlGroesse: 40, symbolGroesse: 26, zeigeGefuehlt: false)
                    if let w = d.warnungen.first {
                        WetterWarnZeile(warnungen: [w])
                    } else {
                        WetterFakt(symbol: "wind", text: "\(Int(d.jetzt.wind.rounded())) km/h")
                    }
                }
                .frame(width: 118, alignment: .leading)
                Rectangle().fill(t.linie).frame(width: 1)
                WetterStundenLeiste(stunden: d.ab(jetzt, anzahl: 5), symbolGroesse: 18, kurz: true)
            }
        }
    }

    private func fakten(_ d: WetterDaten, gefuehlt: Bool = false) -> some View {
        let tag = d.heute(jetzt)
        return HStack(spacing: 12) {
            WetterFakt(symbol: "wind", text: "\(Int(d.jetzt.wind.rounded())) km/h")
            if gefuehlt {
                WetterFakt(symbol: "thermometer.medium", text: "Gefühlt \(Zahl.grad(d.jetzt.gefuehlt))")
            } else {
                WetterFakt(symbol: "drop.fill", text: d.jetzt.niederschlag > 0 ? "\(Zahl.dez(d.jetzt.niederschlag)) mm" : "trocken",
                           farbe: Color(hex: 0x60a5fa))
            }
            if let tag {
                WetterFakt(symbol: "sunrise.fill", text: Zeit.uhr(tag.aufgang), farbe: Color(hex: 0xfbbf24))
                WetterFakt(symbol: "sunset.fill", text: Zeit.uhr(tag.untergang), farbe: Color(hex: 0xfb923c))
            }
            Spacer(minLength: 0)
        }
    }

    /// Passt die Höhe nicht, fällt die Fassung auf weniger Tage zurück (ViewThatFits wählt die erste, die hineinpasst)
    private func gross(_ d: WetterDaten, _ t: Thema) -> some View {
        ViewThatFits(in: .vertical) {
            grossInhalt(d, t, tage: 5)
            grossInhalt(d, t, tage: 4)
            grossInhalt(d, t, tage: 3)
        }
    }

    private func grossInhalt(_ d: WetterDaten, _ t: Thema, tage: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            WetterKopf(daten: d, offline: offline, stand: stand, warnChip: true)
            WetterJetztBlock(daten: d, jetzt: jetzt, zahlGroesse: 46, symbolGroesse: 38, zeigeGefuehlt: false, seitlich: true)
            fakten(d, gefuehlt: true)
            WetterStundenLeiste(stunden: d.ab(jetzt, anzahl: 6), symbolGroesse: 17)
            Spacer(minLength: 0)
            WetterTageListe(tage: Array(d.tage.prefix(tage)), jetzt: jetzt, zeilenHoehe: 21)
        }
    }

    private func extraGross(_ d: WetterDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            WetterKopf(daten: d, offline: offline, stand: stand)
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 9) {
                    WetterJetztBlock(daten: d, jetzt: jetzt, zahlGroesse: 54, symbolGroesse: 42)
                    fakten(d)
                    WetterWarnZeile(warnungen: d.warnungen)
                    Spacer(minLength: 0)
                    verlaufTemperatur(d, t)
                    WetterStundenLeiste(stunden: d.ab(jetzt, anzahl: 7), symbolGroesse: 18)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                Rectangle().fill(t.linie).frame(width: 1)
                WetterTageListe(tage: d.tage, jetzt: jetzt, zeilenHoehe: 38, symbolGroesse: 18)
                    .frame(maxWidth: .infinity, alignment: .top)
            }
        }
    }

    /// Temperaturlinie der nächsten 24 Stunden
    private func verlaufTemperatur(_ d: WetterDaten, _ t: Thema) -> some View {
        let werte = d.ab(jetzt, anzahl: 24).map { $0.temperatur }
        return VStack(alignment: .leading, spacing: 3) {
            Text("NÄCHSTE 24 STUNDEN")
                .font(.system(size: 9, weight: .semibold)).tracking(1).foregroundStyle(t.text3)
            Verlauf(werte: werte, farbe: t.akzent2, markiereLetzten: false)
                .frame(height: 34)
        }
    }
}

// MARK: - Widget

struct WetterInhalt: View {
    let eintrag: Eintrag<WetterDaten>
    @Environment(\.widgetFamily) private var familie

    var body: some View {
        WetterAnsicht(daten: eintrag.daten, offline: eintrag.offline, stand: eintrag.stand, jetzt: eintrag.date, groesse: familie.groesse)
            .widgetURL(URL(string: "meine-widgets://wetter")!)
    }
}

struct WetterWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: "MeineWidgets.Wetter",
            provider: DatenProvider<WetterDaten>(
                schluessel: "wetter", minuten: 20,
                beispiel: WetterBeispiel.daten(jetzt: WetterBeispiel.jetzt),
                laden: { try await WetterQuelle.laden() },
                zeitpunkte: { daten, abruf in daten.stundenZeitpunkte(ab: abruf) })
        ) { eintrag in
            WetterInhalt(eintrag: eintrag)
                .containerBackground(for: .widget) { WidgetFlaeche() }
        }
        .configurationDisplayName("Wetter")
        .description("Temperatur, Stundenverlauf und Vorhersage für Ihren Ort, mit Warnungen des Deutschen Wetterdienstes.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
        .contentMarginsDisabled()
    }
}

// MARK: - Beispieldaten und Vorschau

enum WetterBeispiel {
    /// Fester Zeitpunkt für stabile Vorschaubilder: heute 09:41
    static var jetzt: Date {
        let kal = WetterRechnung.kal
        return kal.date(bySettingHour: 9, minute: 41, second: 0, of: Date()) ?? Date()
    }

    static func daten(jetzt: Date) -> WetterDaten {
        let kal = WetterRechnung.kal
        let tag0 = kal.startOfDay(for: jetzt)
        let codes = [3, 3, 3, 3, 3, 3, 3, 3, 3, 2, 2, 3, 3, 61, 61, 63, 3, 3, 3, 3, 2, 2, 1, 0,
                     0, 0, 1, 2, 3, 3, 3, 3, 3, 3, 2, 2]
        // Regenwahrscheinlichkeit je Stunde des Tages (0 bis 23 Uhr)
        let regenProStunde = [0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 10, 20, 45, 70, 80, 65, 30, 15, 5, 0, 0, 0, 0, 0]
        var stunden: [WetterStunde] = []
        for h in 0..<36 {
            let z = kal.date(byAdding: .hour, value: h, to: tag0)!
            let uhr = h % 24
            let temp = 2.0 + 3.0 * sin(Double(uhr - 9) / 24 * 2 * .pi)
            stunden.append(WetterStunde(zeit: z, temperatur: temp, code: codes[h], regen: regenProStunde[uhr],
                                        tag: (8...16).contains(uhr)))
        }
        let codesTage = [61, 3, 71, 2, 0, 1, 3]
        let hoch: [Double] = [5, 3, 1, 4, 7, 8, 6]
        let tief: [Double] = [-1, 0, -2, -3, 0, 2, 3]
        let regen = [70, 30, 60, 10, 0, 5, 40]
        var tage: [WetterTag] = []
        for i in 0..<7 {
            let d = kal.date(byAdding: .day, value: i, to: tag0)!
            tage.append(WetterTag(datum: d, code: codesTage[i], maximal: hoch[i], minimal: tief[i], regen: regen[i],
                                  aufgang: kal.date(bySettingHour: 7, minute: 58, second: 0, of: d)!.addingTimeInterval(Double(i) * 60),
                                  untergang: kal.date(bySettingHour: 16, minute: 19, second: 0, of: d)!.addingTimeInterval(Double(i) * 90)))
        }
        return WetterDaten(
            ort: "Beispielstadt",
            jetzt: WetterJetzt(temperatur: 2.4, gefuehlt: -0.8, code: 2, wind: 11, niederschlag: 0, tag: true),
            stunden: stunden, tage: tage,
            warnungen: [WetterWarnung(titel: "Glätte", stufe: .warnung)])
    }
}

enum WetterVorschau {
    @MainActor
    static func bilder(live: Bool) async -> [VorschauBild] {
        var daten = WetterBeispiel.daten(jetzt: WetterBeispiel.jetzt)
        var jetzt = WetterBeispiel.jetzt
        if live, let echt = try? await WetterQuelle.laden() {
            daten = echt
            jetzt = Date()
        }
        return Groesse.allCases.map { g in
            VorschauBild(g.rawValue, g, WetterAnsicht(daten: daten, offline: false, stand: nil, jetzt: jetzt, groesse: g))
        }
    }
}
