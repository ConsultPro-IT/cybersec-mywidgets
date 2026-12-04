import Foundation

// Zeit- und Zahlenformate auf Deutsch (Komma, Tausenderpunkt, 24 Stunden).

enum Zeit {
    private static func format(_ muster: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = muster
        return f
    }

    private static let uhrFormat = format("HH:mm")
    private static let kurzFormat = format("dd.MM. HH:mm")
    private static let tagFormat = format("dd.MM.yyyy")
    private static let wochentagFormat = format("EEE")
    private static let wochentagLangFormat = format("EEEE")
    private static let datumLangFormat = format("EEEE, d. MMMM")
    private static let tagMonatFormat = format("d. MMM")
    private static let monatJahrFormat = format("MMMM yyyy")

    /// „gerade eben“, „vor 9 Min.“, „vor 3 Std.“, „vor 2 Tagen“
    static func vor(_ datum: Date, jetzt: Date = Date()) -> String { vorSekunden(max(0, jetzt.timeIntervalSince(datum))) }

    static func vorSekunden(_ s: Double) -> String {
        if s < 20 { return "gerade eben" }
        if s < 90 { return "vor \(Int(s.rounded())) s" }
        if s < 3600 { return "vor \(Int((s / 60).rounded())) Min." }
        if s < 86400 { return "vor \(Int((s / 3600).rounded())) Std." }
        let tage = Int((s / 86400).rounded())
        return tage == 1 ? "vor 1 Tag" : "vor \(tage) Tagen"
    }

    /// „seit 4 Tagen“, „seit 3 Std.“ (vom Unix-Zeitpunkt bis jetzt)
    static func seit(_ unix: Double, jetzt: Date = Date()) -> String {
        let s = max(0, jetzt.timeIntervalSince(Date(timeIntervalSince1970: unix)))
        if s < 3600 { return "seit \(max(1, Int((s / 60).rounded()))) Min." }
        if s < 86400 { return "seit \(Int((s / 3600).rounded())) Std." }
        let tage = Int((s / 86400).rounded())
        return tage == 1 ? "seit 1 Tag" : "seit \(tage) Tagen"
    }

    /// „45 s“, „12 Min.“, „3 Std.“
    static func dauer(_ s: Double) -> String {
        if s < 90 { return "\(Int(s.rounded())) s" }
        if s < 5400 { return "\(Int((s / 60).rounded())) Min." }
        return "\(Int((s / 3600).rounded())) Std."
    }

    /// „in 12 Min.“, „in 3 Std.“, „jetzt“ (bis zu einem künftigen Zeitpunkt)
    static func in_(_ datum: Date, jetzt: Date = Date()) -> String {
        let s = datum.timeIntervalSince(jetzt)
        if s < 60 { return "jetzt" }
        if s < 5400 { return "in \(Int((s / 60).rounded())) Min." }
        if s < 86400 { return "in \(Int((s / 3600).rounded())) Std." }
        let tage = Int((s / 86400).rounded())
        return tage == 1 ? "in 1 Tag" : "in \(tage) Tagen"
    }

    static func uhr(_ d: Date) -> String { uhrFormat.string(from: d) }
    static func kurz(_ unix: Double) -> String { kurzFormat.string(from: Date(timeIntervalSince1970: unix)) }
    static func tag(_ unix: Double) -> String { tagFormat.string(from: Date(timeIntervalSince1970: unix)) }
    /// „Mo.“, „Di.“ …
    static func wochentag(_ d: Date) -> String { wochentagFormat.string(from: d) }
    /// „Montag“
    static func wochentagLang(_ d: Date) -> String { wochentagLangFormat.string(from: d) }
    /// „Freitag, 4. Dezember“
    static func datumLang(_ d: Date) -> String { datumLangFormat.string(from: d) }
    /// „4. Dez.“
    static func tagMonat(_ d: Date) -> String { tagMonatFormat.string(from: d) }
    /// „Dezember 2026“
    static func monatJahr(_ d: Date) -> String { monatJahrFormat.string(from: d) }
}

enum Zahl {
    private static let ganzFormat: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f
    }()

    /// Ganze Zahl mit Tausenderpunkt: 1.131
    static func ganz(_ n: Int) -> String { ganzFormat.string(from: NSNumber(value: n)) ?? "\(n)" }

    /// Dezimalzahl mit Komma: 3,8
    static func dez(_ x: Double, _ stellen: Int = 1) -> String {
        String(format: "%.\(stellen)f", x).replacingOccurrences(of: ".", with: ",")
    }

    /// Anteil 0…1 als Prozent mit Komma: 99,9 %
    static func prozent(_ anteil: Double, _ stellen: Int = 1) -> String { dez(anteil * 100, stellen) + " %" }

    /// Zahl von 0…100 als ganze Prozent: 92 %
    static func prozentGanz(_ wert: Double) -> String { "\(Int(wert.rounded())) %" }

    /// Temperatur: „-2°“ oder „-2,5°“ (ohne Einheit-Buchstabe, wie im Wetterbericht)
    static func grad(_ x: Double, _ stellen: Int = 0) -> String {
        let s = dez(x, stellen)
        return (s == "-0" ? "0" : s) + "°"
    }

    /// Anzahl Tokens kurz: 262.144 → „262 k“, 8.720.864 → „8,7 Mio.“
    static func tokens(_ n: Double) -> String {
        if n >= 1_000_000 { return dez(n / 1_000_000, 1) + " Mio." }
        if n >= 10_000 { return "\(Int((n / 1000).rounded())) k" }
        if n >= 1000 { return dez(n / 1000, 1) + " k" }
        return "\(Int(n))"
    }

    /// Flaggen-Emoji aus dem Ländercode („DE“ → 🇩🇪)
    static func flagge(_ code: String) -> String {
        let basis: UInt32 = 127397
        var s = ""
        for u in code.uppercased().unicodeScalars where u.value >= 65 && u.value <= 90 {
            if let z = UnicodeScalar(basis + u.value) { s.unicodeScalars.append(z) }
        }
        return s.count == 1 ? s : "🌐"
    }
}
