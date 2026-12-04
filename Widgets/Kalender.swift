import WidgetKit
import SwiftUI
import EventKit
import os

// Widget „Kalender“ mit EventKit. Die Erweiterung läuft in der Sandbox (Entitlement personal-information.calendars).
// Sie liest nur den Berechtigungsstatus; die Freigabe selbst fragt die Host-App „Meine Widgets“ an, denn eine
// Erweiterung kann keine Abfrage zeigen. Fehlt der Zugriff, zeigt das Widget einen freundlichen Hinweis.
// Das Widget „Heute“ nutzt KalenderQuelle, KalenderDaten und die Listen-Bausteine dieser Datei mit.

// MARK: - Daten

struct KalenderTermin: Codable {
    var id: String
    var titel: String
    var ort: String?
    var beginn: Date
    var ende: Date
    var ganztaegig: Bool
    /// „#RRGGBB“, Farbe des Kalenders
    var farbe: String
    var kalender: String
}

struct KalenderDaten: Codable {
    /// `true`, wenn die Erweiterung Termine lesen darf
    var zugriff: Bool
    /// Lesbarer Berechtigungsstatus für den Hinweis im Widget
    var status: String
    /// Termine ab Monatsanfang bis fünf Wochen voraus, nach Beginn sortiert
    var termine: [KalenderTermin]
}

enum KalRechnung {
    /// Gregorianisch, Woche beginnt am Montag, ISO-Kalenderwochen
    static let kal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        return c
    }()

    static func tag(_ d: Date) -> Int { kal.component(.day, from: d) }
    static func kalenderwoche(_ d: Date) -> Int { kal.component(.weekOfYear, from: d) }
    static func monatsname(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "MMMM"
        return f.string(from: d)
    }
}

enum KalFarbe {
    static func von(_ hex: String) -> Color {
        let s = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        return Color(hex: UInt32(s, radix: 16) ?? 0x5b8def)
    }
}

extension KalenderDaten {
    /// Alle Termine, die den Kalendertag berühren; ganztägige zuerst, dann nach Beginn
    func tagesTermine(_ tag: Date) -> [KalenderTermin] {
        let kal = KalRechnung.kal
        let anfang = kal.startOfDay(for: tag)
        let ende = kal.date(byAdding: .day, value: 1, to: anfang)!
        return termine
            .filter { $0.beginn < ende && max($0.ende, $0.beginn.addingTimeInterval(1)) > anfang }
            .sorted { a, b in
                if a.ganztaegig != b.ganztaegig { return a.ganztaegig }
                return a.beginn != b.beginn ? a.beginn < b.beginn : a.titel < b.titel
            }
    }

    /// Zeitgebundene Termine, die noch nicht vorbei sind, nach Beginn
    func kommende(ab jetzt: Date) -> [KalenderTermin] {
        termine.filter { !$0.ganztaegig && $0.ende > jetzt }.sorted { $0.beginn < $1.beginn }
    }

    /// Zeitpunkte, zu denen die Ansicht neu gezeichnet werden soll, ohne neu zu laden: Beginn und Ende der Termine,
    /// die Mitternächte und alle Viertelstunde der nächsten zwei Stunden (für „in 12 Min.“)
    func zeitpunkte(ab jetzt: Date) -> [Date] {
        let kal = KalRechnung.kal
        let horizont = jetzt.addingTimeInterval(36 * 3600)
        var z = Set<Date>()
        for t in termine where !t.ganztaegig {
            for d in [t.beginn, t.ende] where d > jetzt && d < horizont { z.insert(d) }
        }
        if let morgen = kal.date(byAdding: .day, value: 1, to: kal.startOfDay(for: jetzt)) {
            z.insert(morgen)
            if let uebermorgen = kal.date(byAdding: .day, value: 1, to: morgen) { z.insert(uebermorgen) }
        }
        for i in 1...8 { z.insert(jetzt.addingTimeInterval(Double(i) * 900)) }
        return z.sorted()
    }
}

// MARK: - Auswahl der Kalender

/// Welche Kalender das Widget zeigt: Regeln aus konfiguration.local (KALENDER_AUSSCHLUSS), dazu der Schlüssel zum Zusammenfassen
/// identischer Termine. Die Host-App nutzt dieselbe Prüfung für die Übersicht auf dem Start-Reiter.
enum KalenderAuswahl {
    private static func norm(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `true`, wenn eine Regel den Kalender ausblendet: „Name“, „Konto/Name“, „typ:abo“ (abonnierte Kalender), „typ:geburtstag“
    static func ausgeschlossen(_ k: EKCalendar) -> Bool {
        let name = norm(k.title)
        let konto = norm(k.source?.title ?? "")
        for roh in Konfiguration.kalenderAusschluss {
            let regel = norm(roh)
            if regel == "typ:abo" { if k.type == .subscription { return true }; continue }
            if regel == "typ:geburtstag" { if k.type == .birthday { return true }; continue }
            if let i = regel.firstIndex(of: "/") {
                let k1 = String(regel[..<i]).trimmingCharacters(in: .whitespaces)
                let n1 = String(regel[regel.index(after: i)...]).trimmingCharacters(in: .whitespaces)
                if k1 == konto && n1 == name { return true }
            } else if regel == name {
                return true
            }
        }
        return false
    }

    /// Schlüssel zum Erkennen doppelter Termine: Titel, Beginn, Ende und Ganztags-Marke
    static func schluessel(_ e: EKEvent) -> String {
        let b = Int((e.startDate ?? .distantPast).timeIntervalSince1970)
        let z = Int((e.endDate ?? .distantPast).timeIntervalSince1970)
        return "\(norm(e.title ?? ""))|\(b)|\(z)|\(e.isAllDay)"
    }
}

// MARK: - Quelle

enum KalenderQuelle {
    private static let logger = Logger(subsystem: Konfiguration.kennung, category: "kalender")

    static func laden() async throws -> KalenderDaten { lesen() }

    /// Liest den Status und, wenn erlaubt, die Termine. Wirft nie: ohne Zugriff kommt ein Hinweis-Zustand zurück.
    /// Fragt nie nach Zugriff (eine Erweiterung kann das nicht zeigen).
    static func lesen(jetzt: Date = Date()) -> KalenderDaten {
        let status = EKEventStore.authorizationStatus(for: .event)
        let name = statusName(status)
        guard status == .fullAccess else {
            logger.info("Kalender-Status \(name, privacy: .public), kein Zugriff")
            return KalenderDaten(zugriff: false, status: name, termine: [])
        }
        let kal = KalRechnung.kal
        let store = EKEventStore()
        let von = kal.dateInterval(of: .month, for: jetzt)?.start ?? kal.startOfDay(for: jetzt)
        let bis = kal.date(byAdding: .day, value: 35, to: kal.startOfDay(for: jetzt)) ?? jetzt.addingTimeInterval(35 * 86400)
        // Kalender nach den Regeln aus konfiguration.local; ohne Regeln alle (calendars: nil)
        let alle = store.calendars(for: .event)
        let erlaubt = alle.filter { !KalenderAuswahl.ausgeschlossen($0) }
        let nur: [EKCalendar]? = erlaubt.count == alle.count ? nil : erlaubt
        var treffer: [EKEvent] = []
        if nur?.isEmpty != true {
            treffer = store.events(matching: store.predicateForEvents(withStart: von, end: bis, calendars: nur))
        }
        // Identische Termine aus mehreren Kalendern nur einmal; bei Doppelten bleibt der aus dem beschreibbaren (eigenen) Kalender
        let eigene = treffer.filter { $0.calendar?.allowsContentModifications ?? false }
        let fremde = treffer.filter { !($0.calendar?.allowsContentModifications ?? false) }
        var gesehen = Set<String>()

        var liste: [KalenderTermin] = []
        for e in eigene + fremde {
            if e.status == .canceled { continue }
            if let ich = e.attendees?.first(where: { $0.isCurrentUser }), ich.participantStatus == .declined { continue }
            guard let beginn = e.startDate, let ende = e.endDate else { continue }
            guard gesehen.insert(KalenderAuswahl.schluessel(e)).inserted else { continue }
            let titel = (e.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let ort = (e.location ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            liste.append(KalenderTermin(
                id: (e.eventIdentifier ?? UUID().uuidString) + "@\(Int(beginn.timeIntervalSince1970))",
                titel: titel.isEmpty ? "(ohne Titel)" : titel,
                ort: ort.isEmpty ? nil : ort,
                beginn: beginn, ende: ende, ganztaegig: e.isAllDay,
                farbe: hex(e.calendar?.cgColor), kalender: e.calendar?.title ?? ""))
        }
        liste.sort { $0.beginn != $1.beginn ? $0.beginn < $1.beginn : $0.titel < $1.titel }
        let begrenzt = Array(liste.prefix(200))
        logger.info("Kalender-Status \(name, privacy: .public), \(begrenzt.count, privacy: .public) Termine")
        return KalenderDaten(zugriff: true, status: name, termine: begrenzt)
    }

    private static func statusName(_ s: EKAuthorizationStatus) -> String {
        switch s {
        case .notDetermined: return "noch nicht entschieden"
        case .restricted: return "eingeschränkt"
        case .denied: return "abgelehnt"
        case .fullAccess: return "voller Zugriff"
        case .writeOnly: return "nur Schreiben"
        default: return "unbekannt"
        }
    }

    private static func hex(_ cg: CGColor?) -> String {
        // Nur CoreGraphics (gleicher Code auf macOS und iOS): in sRGB umrechnen, auf 0 bis 1 begrenzen
        guard let cg, let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let c = cg.converted(to: srgb, intent: .defaultIntent, options: nil),
              let k = c.components, k.count >= 3 else { return "#5B8DEF" }
        func byte(_ x: CGFloat) -> Int { Int((min(max(x, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(k[0]), byte(k[1]), byte(k[2]))
    }
}

// MARK: - Texte

enum KalText {
    /// Beginn mit Tag, wenn nicht heute: „10:30“, „Morgen 09:00“, „Sa. 09:00“
    static func beginn(_ t: KalenderTermin, jetzt: Date) -> String {
        let kal = KalRechnung.kal
        if kal.isDate(t.beginn, inSameDayAs: jetzt) || t.beginn < jetzt { return Zeit.uhr(t.beginn) }
        if let morgen = kal.date(byAdding: .day, value: 1, to: jetzt), kal.isDate(t.beginn, inSameDayAs: morgen) {
            return "Morgen \(Zeit.uhr(t.beginn))"
        }
        return "\(Zeit.wochentag(t.beginn)) \(Zeit.uhr(t.beginn))"
    }

    static func laeuft(_ t: KalenderTermin, jetzt: Date) -> Bool { !t.ganztaegig && t.beginn <= jetzt && t.ende > jetzt }

    /// Zweite Zeile eines Termins: „läuft · bis 11:00“, „in 12 Min. · 10:30“, „10:30–11:00 · Ort“
    static func untertitel(_ t: KalenderTermin, jetzt: Date, mitTag: Bool = false, mitOrt: Bool = true) -> String {
        var teile: [String] = []
        if laeuft(t, jetzt: jetzt) {
            teile.append("läuft · bis \(Zeit.uhr(t.ende))")
        } else if t.beginn > jetzt, t.beginn.timeIntervalSince(jetzt) < 3600 {
            teile.append("\(Zeit.in_(t.beginn, jetzt: jetzt)) · \(Zeit.uhr(t.beginn))")
        } else {
            let anfang = mitTag ? beginn(t, jetzt: jetzt) : Zeit.uhr(t.beginn)
            teile.append("\(anfang)–\(Zeit.uhr(t.ende))")
        }
        if mitOrt, let ort = t.ort { teile.append(ort) }
        return teile.joined(separator: " · ")
    }
}

// MARK: - Liste

enum KalStil {
    case kompakt, zweizeilig

    /// Höhe einer Terminzeile
    var hoehe: CGFloat { self == .kompakt ? 18 : 31 }
}

enum KalMasse {
    static let kopf: CGFloat = 12
    static let kopfAbstand: CGFloat = 4
    static let ganztag: CGFloat = 19
    static let leer: CGFloat = 18
    static let abstand: CGFloat = 3
}

enum KalZeile {
    case kopf(String, erster: Bool)
    case leer(String)
    case ganztag(KalenderTermin)
    case termin(KalenderTermin)
}

extension KalenderDaten {
    /// Plant eine Terminliste für die nächsten Tage, die in die Höhe passt: je Tag eine Überschrift, ganztägige Termine als Band,
    /// dann die Termine, die noch nicht vorbei sind. Tage ohne Termine entfallen, nur „Heute“ steht immer da.
    func zeilen(ab jetzt: Date, hoehe: CGFloat, stil: KalStil, tage: Int = 7, maxProTag: Int = 99, maxGanztag: Int = 2) -> [KalZeile] {
        let kal = KalRechnung.kal
        var aus: [KalZeile] = []
        var rest = hoehe
        var hatTermine = false
        for offset in 0..<tage {
            guard let tag = kal.date(byAdding: .day, value: offset, to: kal.startOfDay(for: jetzt)) else { continue }
            let alle = tagesTermine(tag)
            let ganz = Array(alle.filter { $0.ganztaegig }.prefix(maxGanztag))
            var zeit = alle.filter { !$0.ganztaegig }
            if offset == 0 { zeit = zeit.filter { $0.ende > jetzt } }
            if offset > 0 && ganz.isEmpty && zeit.isEmpty { continue }
            if !ganz.isEmpty || !zeit.isEmpty { hatTermine = true }

            let erster = aus.isEmpty
            let kopfH = KalMasse.kopf + KalMasse.abstand + (erster ? 0 : KalMasse.kopfAbstand)
            var block: [KalZeile] = []
            var h = kopfH
            if ganz.isEmpty && zeit.isEmpty {
                block.append(.leer("Keine weiteren Termine"))
                h += KalMasse.leer + KalMasse.abstand
            }
            var belegt = 0
            for g in ganz {
                let z = KalMasse.ganztag + KalMasse.abstand
                if h + z > rest { break }
                block.append(.ganztag(g)); h += z; belegt += 1
            }
            for t in zeit {
                let z = stil.hoehe + KalMasse.abstand
                if belegt >= maxProTag || h + z > rest { break }
                block.append(.termin(t)); h += z; belegt += 1
            }
            // Eine Überschrift ohne Zeile darunter lohnt nicht (außer „Heute“ mit Hinweis)
            if block.isEmpty { continue }
            let label: String
            switch offset {
            case 0: label = "Heute"
            case 1: label = "Morgen"
            default: label = "\(Zeit.wochentagLang(tag)), \(Zeit.tagMonat(tag))"
            }
            aus.append(.kopf(label, erster: erster))
            aus.append(contentsOf: block)
            rest -= h
            if rest < kopfH + stil.hoehe { break }
        }
        if !hatTermine, case .leer? = aus.dropFirst().first {
            aus[1] = .leer("Keine Termine in den nächsten Tagen")
        }
        return aus
    }
}

struct KalListe: View {
    @Environment(\.colorScheme) private var schema
    let zeilen: [KalZeile]
    let jetzt: Date
    let stil: KalStil

    var body: some View {
        VStack(alignment: .leading, spacing: KalMasse.abstand) {
            ForEach(Array(zeilen.enumerated()), id: \.offset) { _, z in
                zeile(z)
            }
        }
    }

    @ViewBuilder
    private func zeile(_ z: KalZeile) -> some View {
        let t = Thema.fuer(schema)
        switch z {
        case .kopf(let text, let erster):
            Text(text.uppercased())
                .font(.system(size: 9.5, weight: .semibold)).tracking(1)
                .foregroundStyle(t.text3)
                .lineLimit(1)
                .frame(height: KalMasse.kopf)
                .padding(.top, erster ? 0 : KalMasse.kopfAbstand)
        case .leer(let text):
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(t.ok)
                Text(text).font(.system(size: 12)).foregroundStyle(t.text3).lineLimit(1)
            }
            .frame(height: KalMasse.leer)
        case .ganztag(let g):
            KalGanztagBand(termin: g)
        case .termin(let termin):
            KalTerminZeile(termin: termin, jetzt: jetzt, stil: stil)
        }
    }
}

/// Ganztägiger Termin als dezentes Band in der Kalenderfarbe
struct KalGanztagBand: View {
    @Environment(\.colorScheme) private var schema
    let termin: KalenderTermin

    var body: some View {
        let t = Thema.fuer(schema)
        let farbe = KalFarbe.von(termin.farbe)
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "sun.max.fill").font(.system(size: 9)).foregroundStyle(farbe)
                Text(termin.titel).font(.system(size: 11.5, weight: .medium)).foregroundStyle(t.text).lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(height: KalMasse.ganztag)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(farbe.opacity(t.dunkel ? 0.20 : 0.16)))
            Spacer(minLength: 0)
        }
    }
}

struct KalTerminZeile: View {
    @Environment(\.colorScheme) private var schema
    let termin: KalenderTermin
    let jetzt: Date
    let stil: KalStil

    var body: some View {
        let t = Thema.fuer(schema)
        let farbe = KalFarbe.von(termin.farbe)
        let laeuft = KalText.laeuft(termin, jetzt: jetzt)
        HStack(spacing: stil == .kompakt ? 7 : 9) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(farbe)
                .frame(width: 3, height: stil == .kompakt ? 14 : 27)
            if stil == .kompakt {
                Text(laeuft ? "jetzt" : Zeit.uhr(termin.beginn))
                    .font(.system(size: 11.5, weight: laeuft ? .semibold : .medium)).monospacedDigit()
                    .foregroundStyle(laeuft ? t.ok : t.text2)
                    .frame(width: 36, alignment: .leading)
                Text(termin.titel)
                    .font(.system(size: 12.5, weight: .medium)).foregroundStyle(t.text)
                    .lineLimit(1).minimumScaleFactor(0.88)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(termin.titel)
                        .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(t.text)
                        .lineLimit(1)
                    Text(KalText.untertitel(termin, jetzt: jetzt))
                        .font(.system(size: 11)).foregroundStyle(laeuft ? t.ok : t.text2)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(height: stil.hoehe)
    }
}

// MARK: - Monatsraster

struct KalMonatsraster: View {
    @Environment(\.colorScheme) private var schema
    let daten: KalenderDaten?
    let jetzt: Date
    var zeilenHoehe: CGFloat = 22
    var schrift: CGFloat = 11.5
    var punkt: CGFloat = 3.5

    private static let kuerzel = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]

    /// Tage des Rasters: von dem Montag der ersten Woche des Monats, volle Wochen bis zum Monatsende
    static func rasterTage(_ jetzt: Date) -> [Date] {
        let kal = KalRechnung.kal
        guard let monat = kal.dateInterval(of: .month, for: jetzt),
              let start = kal.dateInterval(of: .weekOfYear, for: monat.start)?.start else { return [] }
        let letzter = kal.date(byAdding: .day, value: -1, to: monat.end) ?? monat.end
        let wochen = (kal.dateComponents([.day], from: start, to: letzter).day ?? 34) / 7 + 1
        return (0..<(wochen * 7)).compactMap { kal.date(byAdding: .day, value: $0, to: start) }
    }

    /// Anzahl der Wochenzeilen des Monats (5 oder 6, selten 4)
    static func wochen(_ jetzt: Date) -> Int { max(4, rasterTage(jetzt).count / 7) }

    /// Höhe des Rasters für die Platzplanung: Kopfzeile mit Wochentagen plus die Zeilen samt Abstand
    static func hoehe(_ jetzt: Date, zeilenHoehe: CGFloat) -> CGFloat { 13 + CGFloat(wochen(jetzt)) * (zeilenHoehe + 2) }

    /// Größte Zeilenhöhe, mit der das Raster in die Höhe passt
    static func zeilenHoehe(_ jetzt: Date, fuerHoehe h: CGFloat) -> CGFloat { floor((h - 13) / CGFloat(wochen(jetzt))) - 2 }

    var body: some View {
        let t = Thema.fuer(schema)
        let alle = KalMonatsraster.rasterTage(jetzt)
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(KalMonatsraster.kuerzel[i].uppercased())
                        .font(.system(size: 8.5, weight: .semibold)).tracking(0.6)
                        .foregroundStyle(i >= 5 ? t.text3.opacity(0.8) : t.text3)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(0..<(alle.count / 7), id: \.self) { zeile in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { spalte in
                        zelle(alle[zeile * 7 + spalte], t)
                    }
                }
            }
        }
    }

    private func punktFarben(_ tag: Date) -> [Color] {
        guard let daten else { return [] }
        let hexe = Set(daten.tagesTermine(tag).map { $0.farbe }).sorted()
        return hexe.prefix(3).map { KalFarbe.von($0) }
    }

    private func zelle(_ tag: Date, _ t: Thema) -> some View {
        let kal = KalRechnung.kal
        let imMonat = kal.isDate(tag, equalTo: jetzt, toGranularity: .month)
        let heute = kal.isDate(tag, inSameDayAs: jetzt)
        let kreis = min(zeilenHoehe - punkt - 3, schrift + 9)
        let zahlFarbe: Color
        if heute { zahlFarbe = t.dunkel ? Color(hex: 0x0e1321) : .white }
        else if !imMonat { zahlFarbe = t.text3.opacity(0.5) }
        else if kal.isDateInWeekend(tag) { zahlFarbe = t.text2 }
        else { zahlFarbe = t.text }
        let farben = imMonat ? punktFarben(tag) : []
        return VStack(spacing: 2) {
            ZStack {
                if heute { Circle().fill(t.akzent).frame(width: kreis, height: kreis) }
                Text("\(KalRechnung.tag(tag))")
                    .font(.system(size: schrift, weight: heute ? .bold : .medium)).monospacedDigit()
                    .foregroundStyle(zahlFarbe)
            }
            .frame(height: kreis)
            HStack(spacing: 2) {
                ForEach(Array(farben.enumerated()), id: \.offset) { _, f in
                    Circle().fill(f).frame(width: punkt, height: punkt)
                }
            }
            .frame(height: punkt)
        }
        .frame(maxWidth: .infinity)
        .frame(height: zeilenHoehe)
    }
}

/// Großes Datum: Wochentag, Tageszahl, Monat
struct KalDatumBlock: View {
    @Environment(\.colorScheme) private var schema
    let jetzt: Date
    var zahlGroesse: CGFloat = 46
    var mitWoche = false
    var mitWochentag = true

    var body: some View {
        let t = Thema.fuer(schema)
        VStack(alignment: .leading, spacing: 0) {
            if mitWochentag {
                Text(Zeit.wochentagLang(jetzt).uppercased())
                    .font(.system(size: 10.5, weight: .semibold)).tracking(1.1)
                    .foregroundStyle(t.akzent)
            }
            Text("\(KalRechnung.tag(jetzt))")
                .font(.system(size: zahlGroesse, weight: .semibold)).tracking(-zahlGroesse * 0.04)
                .foregroundStyle(t.text)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(mitWoche ? "\(KalRechnung.monatsname(jetzt)) · KW \(KalRechnung.kalenderwoche(jetzt))" : KalRechnung.monatsname(jetzt))
                .font(.system(size: 12.5, weight: .medium)).foregroundStyle(t.text2)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

struct KalenderOhneZugriff: View {
    @Environment(\.colorScheme) private var schema
    let status: String
    var kompakt = false

    var body: some View {
        let t = Thema.fuer(schema)
        VStack(spacing: 5) {
            Image(systemName: "calendar.badge.exclamationmark")
                .font(.system(size: kompakt ? 22 : 26, weight: .light)).foregroundStyle(t.warn)
            Text(kompakt ? "Zugriff fehlt" : "Kalender-Zugriff fehlt")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(t.text)
            if kompakt {
                Text("Tippen zum Freigeben").font(.system(size: 11)).foregroundStyle(t.text2)
            } else {
                Text("„Meine Widgets“ öffnen und den Zugriff erlauben.")
                    .font(.system(size: 11.5)).foregroundStyle(t.text2).multilineTextAlignment(.center)
                Text("Status: \(status)").font(.system(size: 10)).foregroundStyle(t.text3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Ansicht

struct KalenderAnsicht: View {
    @Environment(\.colorScheme) private var schema
    let daten: KalenderDaten?
    let jetzt: Date
    let groesse: Groesse

    private var kopfZusatz: String { "KW \(KalRechnung.kalenderwoche(jetzt))" }

    var body: some View {
        let t = Thema.fuer(schema)
        Group {
            if let d = daten, d.zugriff {
                inhalt(d, t)
            } else {
                VStack(spacing: 0) {
                    WidgetKopf(symbol: "calendar", titel: "Kalender", farbe: t.akzent)
                    KalenderOhneZugriff(status: daten?.status ?? "unbekannt", kompakt: groesse == .klein)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func inhalt(_ d: KalenderDaten, _ t: Thema) -> some View {
        switch groesse {
        case .klein: klein(d, t)
        case .mittel: mittel(d, t)
        case .gross: gross(d, t)
        case .extraGross: extraGross(d, t)
        }
    }

    private func klein(_ d: KalenderDaten, _ t: Thema) -> some View {
        let naechster = d.kommende(ab: jetzt).first
        return VStack(alignment: .leading, spacing: 0) {
            WidgetKopf(symbol: "calendar", titel: Zeit.wochentagLang(jetzt), farbe: t.akzent)
            Spacer(minLength: 2)
            KalDatumBlock(jetzt: jetzt, zahlGroesse: 48, mitWoche: true, mitWochentag: false)
            Spacer(minLength: 5)
            if let n = naechster {
                KalNaechster(termin: n, jetzt: jetzt)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(t.ok)
                    Text("Keine Termine").font(.system(size: 12)).foregroundStyle(t.text3)
                }
                .frame(height: 31)
            }
        }
    }

    private func mittel(_ d: KalenderDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetKopf(symbol: "calendar", titel: "Kalender", zusatz: kopfZusatz, farbe: t.akzent)
            HStack(alignment: .top, spacing: 12) {
                KalDatumBlock(jetzt: jetzt, zahlGroesse: 44)
                    .frame(width: 86, alignment: .leading)
                Rectangle().fill(t.linie).frame(width: 1)
                KalListe(zeilen: d.zeilen(ab: jetzt, hoehe: 106, stil: .kompakt, tage: 3, maxProTag: 2, maxGanztag: 1),
                         jetzt: jetzt, stil: .kompakt)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    /// Platz für die Terminliste unter dem Monatsraster: 317 pt Inhaltshöhe minus Kopf, Monatsname, Raster, Trenner und Abstände
    private var listenHoehe: CGFloat {
        317 - (12 + 8 + 18 + 8 + KalMonatsraster.hoehe(jetzt, zeilenHoehe: 21) + 8 + 1 + 8) - 4
    }

    private func gross(_ d: KalenderDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetKopf(symbol: "calendar", titel: "Kalender", zusatz: kopfZusatz, farbe: t.akzent)
            Text(Zeit.monatJahr(jetzt)).font(.system(size: 15, weight: .semibold)).foregroundStyle(t.text)
            KalMonatsraster(daten: d, jetzt: jetzt, zeilenHoehe: 21, schrift: 11.5, punkt: 3.5)
            Trenner()
            KalListe(zeilen: d.zeilen(ab: jetzt, hoehe: listenHoehe, stil: .kompakt, tage: 7, maxProTag: 3), jetzt: jetzt, stil: .kompakt)
            Spacer(minLength: 0)
        }
    }

    private func extraGross(_ d: KalenderDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetKopf(symbol: "calendar", titel: "Kalender", zusatz: kopfZusatz, farbe: t.akzent)
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(Zeit.monatJahr(jetzt)).font(.system(size: 17, weight: .semibold)).foregroundStyle(t.text)
                    KalMonatsraster(daten: d, jetzt: jetzt, zeilenHoehe: KalMonatsraster.zeilenHoehe(jetzt, fuerHoehe: 262),
                                    schrift: 14.5, punkt: 4.5)
                }
                .frame(width: 300, alignment: .topLeading)
                Rectangle().fill(t.linie).frame(width: 1)
                KalListe(zeilen: d.zeilen(ab: jetzt, hoehe: 292, stil: .zweizeilig, tage: 7, maxProTag: 4), jetzt: jetzt, stil: .zweizeilig)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }
}

/// Der nächste Termin als Zeile mit Tag und Zeit (Kleinformat)
struct KalNaechster: View {
    @Environment(\.colorScheme) private var schema
    let termin: KalenderTermin
    let jetzt: Date

    var body: some View {
        let t = Thema.fuer(schema)
        let farbe = KalFarbe.von(termin.farbe)
        let laeuft = KalText.laeuft(termin, jetzt: jetzt)
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(farbe).frame(width: 3, height: 27)
            VStack(alignment: .leading, spacing: 1) {
                Text(termin.titel).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(t.text)
                    .lineLimit(1).minimumScaleFactor(0.85)
                Text(KalText.untertitel(termin, jetzt: jetzt, mitTag: true, mitOrt: false))
                    .font(.system(size: 11)).foregroundStyle(laeuft ? t.ok : t.text2).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 31)
    }
}

// MARK: - Widget

struct KalenderInhalt: View {
    let eintrag: Eintrag<KalenderDaten>
    @Environment(\.widgetFamily) private var familie

    var body: some View {
        let zugriff = eintrag.daten?.zugriff ?? false
        KalenderAnsicht(daten: eintrag.daten, jetzt: eintrag.date, groesse: familie.groesse)
            .widgetURL(URL(string: zugriff ? "meine-widgets://kalender" : "meine-widgets://kalender-zugriff")!)
    }
}

struct KalenderWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: "MeineWidgets.Kalender",
            provider: DatenProvider<KalenderDaten>(
                schluessel: "kalender", minuten: 15,
                beispiel: KalenderBeispiel.daten(jetzt: KalenderBeispiel.jetzt),
                laden: { try await KalenderQuelle.laden() },
                zeitpunkte: { daten, abruf in daten.zeitpunkte(ab: abruf) })
        ) { eintrag in
            KalenderInhalt(eintrag: eintrag)
                .containerBackground(for: .widget) { WidgetFlaeche() }
        }
        .configurationDisplayName("Kalender")
        .description("Datum, nächste Termine und Monatsübersicht aus Ihrem Kalender.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
        .contentMarginsDisabled()
    }
}

// MARK: - Beispieldaten und Vorschau

enum KalenderBeispiel {
    /// Fester Zeitpunkt für stabile Vorschaubilder: heute 09:41
    static var jetzt: Date {
        KalRechnung.kal.date(bySettingHour: 9, minute: 41, second: 0, of: Date()) ?? Date()
    }

    /// Erfundene Termine relativ zu heute (die Namen sind frei erfunden)
    static func daten(jetzt: Date) -> KalenderDaten {
        let kal = KalRechnung.kal
        let heute = kal.startOfDay(for: jetzt)
        let arbeit = "#5B8DEF", privat = "#34D399", familie = "#F472B6", feiertag = "#FBBF24", geburtstag = "#C084FC"

        func tag(_ n: Int) -> Date { kal.date(byAdding: .day, value: n, to: heute)! }
        func zeit(_ n: Int, _ h: Int, _ m: Int, _ dauer: Int, _ titel: String, _ ort: String? = nil, _ farbe: String, _ k: String) -> KalenderTermin {
            let b = kal.date(bySettingHour: h, minute: m, second: 0, of: tag(n))!
            return KalenderTermin(id: "\(n)-\(h)-\(m)", titel: titel, ort: ort, beginn: b, ende: b.addingTimeInterval(Double(dauer) * 60),
                                  ganztaegig: false, farbe: farbe, kalender: k)
        }
        func ganz(_ n: Int, _ titel: String, _ farbe: String, _ k: String) -> KalenderTermin {
            KalenderTermin(id: "g\(n)-\(titel)", titel: titel, ort: nil, beginn: tag(n), ende: tag(n + 1).addingTimeInterval(-1),
                           ganztaegig: true, farbe: farbe, kalender: k)
        }
        let liste: [KalenderTermin] = [
            zeit(-2, 10, 0, 240, "Teamtag", nil, arbeit, "Arbeit"),
            zeit(0, 10, 30, 30, "Abstimmung Lagebild", "Videokonferenz", arbeit, "Arbeit"),
            zeit(0, 13, 0, 60, "Mittagessen mit Anna", "Café Rosengarten", privat, "Privat"),
            zeit(0, 15, 30, 60, "Review Infrastruktur", nil, arbeit, "Arbeit"),
            zeit(1, 9, 0, 60, "Wochenmarkt", nil, privat, "Privat"),
            ganz(1, "Geburtstag Jonas", geburtstag, "Geburtstage"),
            ganz(2, "Nikolaustag", feiertag, "Feiertage"),
            zeit(2, 18, 0, 120, "Essen bei Familie Berg", "Bockenheim", familie, "Familie"),
            zeit(3, 9, 30, 30, "Wochenstart-Runde", nil, arbeit, "Arbeit"),
            zeit(3, 14, 0, 60, "Zahnarzt", nil, privat, "Privat"),
            zeit(4, 11, 0, 90, "Sprint-Planung", "Raum 2.14", arbeit, "Arbeit"),
            zeit(5, 17, 30, 60, "Sport", nil, privat, "Privat"),
            zeit(8, 10, 0, 60, "Quartalsgespräch", nil, arbeit, "Arbeit"),
            ganz(10, "Betriebsausflug", arbeit, "Arbeit"),
            zeit(12, 19, 30, 150, "Konzert", "Alte Oper", familie, "Familie"),
            zeit(15, 8, 30, 45, "Impftermin", nil, privat, "Privat"),
        ]
        return KalenderDaten(zugriff: true, status: "voller Zugriff", termine: liste.sorted { $0.beginn < $1.beginn })
    }
}

enum KalenderVorschau {
    /// Immer erfundene Beispieltermine, auch bei `live`: die Vorschau fragt EventKit nie
    @MainActor
    static func bilder(live: Bool) async -> [VorschauBild] {
        let jetzt = KalenderBeispiel.jetzt
        let daten = KalenderBeispiel.daten(jetzt: jetzt)
        var liste = Groesse.allCases.map { g in
            VorschauBild(g.rawValue, g, KalenderAnsicht(daten: daten, jetzt: jetzt, groesse: g))
        }
        let ohne = KalenderDaten(zugriff: false, status: "noch nicht entschieden", termine: [])
        liste.append(VorschauBild("ohne-zugriff-mittel", .mittel, KalenderAnsicht(daten: ohne, jetzt: jetzt, groesse: .mittel)))
        liste.append(VorschauBild("ohne-zugriff-klein", .klein, KalenderAnsicht(daten: ohne, jetzt: jetzt, groesse: .klein)))
        return liste
    }
}
