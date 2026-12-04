import WidgetKit
import SwiftUI

// Widget „Morgenbriefing“: die Briefings, die ein Agent jeden Morgen erstellt, als Kurztext.
//
// Quelle: GET http://<NAS>:7071/briefings.json  →  { lastUpdated, briefings: { <id>: { id, title, icon, date, updatedAt, headline, content } } }
// `content` ist Markdown (6 bis 9 KB). Gespeichert wird nur das Aufbereitete: Titel, Datum, Aktualisierung, Überschrift und ein Kurztext.
// Der Kurztext ist der einleitende Absatz nach der ersten Überschrift, von Markdown-Zeichen befreit und an einer Satzgrenze auf etwa
// 220 Zeichen gekürzt. Das Aktuellste (`updatedAt`) steht in der Anzeige zuerst. Klick: meine-widgets://briefing (die App zeigt den vollen Text).

// MARK: - Daten

struct BriefingEintrag: Codable {
    var id: String
    var titel: String
    /// Datum des Briefings als „JJJJ-MM-TT“
    var datum: String
    /// Zeitpunkt der letzten Aktualisierung
    var aktualisiert: Date?
    var ueberschrift: String
    var kurztext: String
}

struct MorgenbriefingDaten: Codable {
    /// Neueste zuerst
    var briefings: [BriefingEintrag]
}

// MARK: - Aufbereitung des Markdown-Textes

enum BriefingText {
    /// Entfernt Markdown-Auszeichnungen und Zeichen am Rand (Aufzählungszeichen, Emojis), vereinheitlicht Leerraum
    static func bereinigen(_ roh: String) -> String {
        var s = roh
        s = s.replacingOccurrences(of: "\\[([^\\]]+)\\]\\([^)]*\\)", with: "$1", options: .regularExpression)   // [Text](Adresse) → Text
        s = s.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
        s = s.replacingOccurrences(of: "`", with: "").replacingOccurrences(of: "*", with: "")
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        // Am Anfang nur Buchstaben, Ziffern und öffnende Anführungszeichen behalten (Aufzählung, Emoji, Pfeile fallen weg)
        let erlaubt = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "„“\"'(»"))
        while let z = s.unicodeScalars.first, !erlaubt.contains(z) { s.unicodeScalars.removeFirst() }
        return s.trimmingCharacters(in: .whitespaces)
    }

    /// Erster zusammenhängender Absatz, der keine Überschrift ist
    static func ersterAbsatz(_ markdown: String) -> String {
        var zeilen: [String] = []
        for z in markdown.components(separatedBy: "\n") {
            let t = z.trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix("#") {
                if !zeilen.isEmpty { break }
                continue
            }
            if t.hasPrefix("---") { if !zeilen.isEmpty { break } else { continue } }
            zeilen.append(t)
        }
        return zeilen.joined(separator: " ")
    }

    /// Kürzt an einer Satzgrenze (Punkt, Ausrufe- oder Fragezeichen vor Leerraum, mindestens ab 90 Zeichen), sonst an einer Wortgrenze mit „…“
    static func kuerzen(_ text: String, maximal: Int = 220) -> String {
        guard text.count > maximal else { return text }
        let kopf = String(text.prefix(maximal))
        if let r = kopf.range(of: "[.!?](?=\\s)", options: [.regularExpression, .backwards]),
           kopf.distance(from: kopf.startIndex, to: r.upperBound) >= 90 {
            return String(kopf[..<r.upperBound])
        }
        let wort = kopf.lastIndex(of: " ").map { String(kopf[..<$0]) } ?? kopf
        return wort.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:–-")) + "…"
    }

    static func kurztext(_ markdown: String, maximal: Int = 220) -> String {
        kuerzen(bereinigen(ersterAbsatz(markdown)), maximal: maximal)
    }
}

// MARK: - Quelle

enum MorgenbriefingQuelle {
    private struct Antwort: Decodable {
        struct Roh: Decodable {
            let id: String?
            let title: String?
            let date: String?
            let updatedAt: String?
            let headline: String?
            let content: String?
        }
        let briefings: [String: Roh]
    }

    static func laden() async throws -> MorgenbriefingDaten {
        let a = try await Abruf.json(Konfiguration.nas(7071, "/briefings.json"), als: Antwort.self, timeout: 10)
        return aufbereiten(a.briefings.map { schluessel, r in
            BriefingEintrag(id: r.id ?? schluessel,
                            titel: r.title ?? schluessel,
                            datum: r.date ?? "",
                            aktualisiert: r.updatedAt.flatMap(zeitpunkt),
                            ueberschrift: BriefingText.bereinigen(r.headline ?? ""),
                            kurztext: BriefingText.kurztext(r.content ?? ""))
        })
    }

    /// Sortiert: zuletzt aktualisiert zuerst, bei fehlender Angabe nach Titel
    static func aufbereiten(_ liste: [BriefingEintrag]) -> MorgenbriefingDaten {
        MorgenbriefingDaten(briefings: liste.sorted {
            switch ($0.aktualisiert, $1.aktualisiert) {
            case let (a?, b?) where a != b: return a > b
            case (_?, nil): return true
            case (nil, _?): return false
            default: return $0.titel < $1.titel
            }
        })
    }

    private static func zeitpunkt(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }

    /// Erfundene Beispiele (keine echten Briefing-Texte)
    static func beispiel(jetzt: Date = Date()) -> MorgenbriefingDaten {
        let heute = Calendar.current.startOfDay(for: jetzt)
        let tag = tagFormat.string(from: heute)
        func um(_ stunde: Int, _ minute: Int) -> Date { heute.addingTimeInterval(Double(stunde * 3600 + minute * 60)) }
        return MorgenbriefingDaten(briefings: [
            BriefingEintrag(id: "nahost", titel: "Nahost-Briefing", datum: tag, aktualisiert: um(5, 52),
                            ueberschrift: "Verhandlungen in der Region kommen voran, Lage an den Grenzen bleibt angespannt",
                            kurztext: "Die Gespräche über eine Waffenruhe gehen in die nächste Runde. Vermittler berichten von Annäherung bei den Kernfragen, vor Ort bleibt die Lage unübersichtlich."),
            BriefingEintrag(id: "huggingface", titel: "HuggingFace Daily", datum: tag, aktualisiert: um(5, 37),
                            ueberschrift: "Kompaktes Coding-Modell führt die Trends an, drei neue Datensätze für Agenten",
                            kurztext: "Ein kleines offenes Modell erreicht in Programmieraufgaben das Niveau deutlich größerer Systeme. Dazu erscheinen Datensätze für Werkzeugaufrufe und lange Dialoge."),
            BriefingEintrag(id: "llm", titel: "LLM Releases", datum: tag, aktualisiert: um(5, 20),
                            ueberschrift: "Zwei offene Modellfamilien mit langem Kontext, neue Bibliotheksversion erschienen",
                            kurztext: "Die Woche bringt zwei offene Modellfamilien mit bis zu 256 k Kontext. Die Transformers-Bibliothek unterstützt sie ab der neuen Version."),
            BriefingEintrag(id: "ki-tech", titel: "KI & Tech News", datum: tag, aktualisiert: um(5, 5),
                            ueberschrift: "Sicherheitsbehörden mahnen zur Umstellung auf neue Verschlüsselung, Chiphersteller zeigt Beschleuniger",
                            kurztext: "Mehrere Behörden raten, die Umstellung auf quantensichere Verfahren nicht länger aufzuschieben. Ein Hersteller kündigt Beschleuniger für lokale KI-Arbeitsplätze an."),
        ])
    }

    private static let tagFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Datum „JJJJ-MM-TT“ als Tagesbeginn
    static func tag(_ s: String) -> Date? { tagFormat.date(from: s) }
}

// MARK: - Darstellung der Briefings

/// Frische eines Briefings gegenüber dem heutigen Tag
private enum BriefingFrische {
    case heute, gestern, aelter(Int), unbekannt

    init(datum: String, jetzt: Date) {
        guard let d = MorgenbriefingQuelle.tag(datum) else { self = .unbekannt; return }
        let kal = Calendar.current
        let tage = kal.dateComponents([.day], from: kal.startOfDay(for: d), to: kal.startOfDay(for: jetzt)).day ?? 0
        self = tage <= 0 ? .heute : (tage == 1 ? .gestern : .aelter(tage))
    }

    var text: String {
        switch self {
        case .heute: return "Heute"
        case .gestern: return "Gestern"
        case .aelter(let n): return "vor \(n) Tagen"
        case .unbekannt: return ""
        }
    }

    func farbe(_ t: Thema) -> Color {
        switch self {
        case .heute: return t.ok
        case .gestern: return t.warn
        case .aelter: return t.schlecht
        case .unbekannt: return t.text3
        }
    }
}

private extension BriefingEintrag {
    /// Symbol je Briefing (Kennung zuerst, dann Emoji der Quelle ist nicht nötig)
    var symbol: String {
        switch id {
        case "ki-tech": return "cpu"
        case "llm": return "brain"
        case "huggingface": return "face.smiling"
        case "nahost": return "globe.europe.africa.fill"
        default: return "newspaper"
        }
    }

    /// Kurzer Name für schmale Stellen
    var kurzname: String {
        switch id {
        case "ki-tech": return "KI & Tech"
        case "llm": return "LLM"
        case "huggingface": return "HuggingFace"
        case "nahost": return "Nahost"
        default: return titel
        }
    }

    func farbe(_ schema: ColorScheme) -> Color {
        let dunkel = schema == .dark
        switch id {
        case "ki-tech": return Color(hex: dunkel ? 0x8b9cff : 0x4a56d0)
        case "llm": return Color(hex: dunkel ? 0xc084fc : 0x7e22ce)
        case "huggingface": return Color(hex: dunkel ? 0xfbbf24 : 0xb45309)
        case "nahost": return Color(hex: dunkel ? 0x5eead4 : 0x0d8a7e)
        default: return Color(hex: dunkel ? 0x94a3b8 : 0x64748b)
        }
    }
}

/// Abgerundetes Quadrat mit dem Symbol des Briefings in dessen Farbe
private struct BriefingAbzeichen: View {
    @Environment(\.colorScheme) private var schema
    let eintrag: BriefingEintrag
    var groesse: CGFloat = 20

    var body: some View {
        let f = eintrag.farbe(schema)
        RoundedRectangle(cornerRadius: groesse * 0.3, style: .continuous)
            .fill(f.opacity(0.18))
            .frame(width: groesse, height: groesse)
            .overlay(Image(systemName: eintrag.symbol).font(.system(size: groesse * 0.5, weight: .semibold)).foregroundStyle(f))
    }
}

/// Zeile über einem Briefing: Abzeichen, Name, rechts „Heute 05:52“
private struct BriefingKopfzeile: View {
    @Environment(\.colorScheme) private var schema
    let eintrag: BriefingEintrag
    let jetzt: Date
    var langerName = false
    var abzeichen: CGFloat = 20

    var body: some View {
        let t = Thema.fuer(schema)
        let frische = BriefingFrische(datum: eintrag.datum, jetzt: jetzt)
        HStack(spacing: 7) {
            BriefingAbzeichen(eintrag: eintrag, groesse: abzeichen)
            Text((langerName ? eintrag.titel : eintrag.kurzname).uppercased())
                .font(.system(size: 10, weight: .semibold)).tracking(0.7)
                .foregroundStyle(eintrag.farbe(schema))
                .lineLimit(1)
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                Circle().fill(frische.farbe(t)).frame(width: 5, height: 5)
                Text(frisch(frische)).font(.system(size: 10)).foregroundStyle(t.text3).lineLimit(1)
            }
            .fixedSize()
        }
    }

    private func frisch(_ f: BriefingFrische) -> String {
        var s = f.text
        if let a = eintrag.aktualisiert { s += (s.isEmpty ? "" : " ") + Zeit.uhr(a) }
        return s
    }
}

// MARK: - Ansicht

struct MorgenbriefingAnsicht: View {
    @Environment(\.colorScheme) private var schema
    let daten: MorgenbriefingDaten?
    let offline: Bool
    let stand: Date?
    let groesse: Groesse
    var jetzt = Date()

    var body: some View {
        let t = Thema.fuer(schema)
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .trailing) {
                WidgetKopf(symbol: "sunrise.fill", titel: groesse == .klein ? "Briefing" : "Morgenbriefing",
                           zusatz: (offline || groesse == .klein) ? nil : "\(Zeit.wochentag(jetzt)) \(Zeit.tagMonat(jetzt))", farbe: t.warn)
                if offline && groesse != .klein { OfflineMarke(stand: stand) }
                if offline && groesse == .klein { Image(systemName: "wifi.slash").font(.system(size: 10)).foregroundStyle(t.warn) }
            }
            if let liste = daten?.briefings, !liste.isEmpty {
                inhalt(liste)
            } else {
                KeineDaten(symbol: "newspaper", text: daten == nil ? "Noch keine Briefings geladen" : "Heute noch kein Briefing")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func inhalt(_ liste: [BriefingEintrag]) -> some View {
        switch groesse {
        case .klein: klein(liste)
        case .mittel: mittel(liste)
        case .gross: gross(liste)
        case .extraGross: extraGross(liste)
        }
    }

    // Klein: das neueste Briefing, darunter ein Punkt je Briefing
    private func klein(_ liste: [BriefingEintrag]) -> some View {
        let t = Thema.fuer(schema)
        let b = liste[0]
        let frische = BriefingFrische(datum: b.datum, jetzt: jetzt)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                BriefingAbzeichen(eintrag: b, groesse: 18)
                Text(b.kurzname.uppercased()).font(.system(size: 9.5, weight: .semibold)).tracking(0.6)
                    .foregroundStyle(b.farbe(schema)).lineLimit(1)
            }
            Text(b.ueberschrift)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(t.text)
                .lineLimit(5)
                .minimumScaleFactor(0.9)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack(spacing: 5) {
                ForEach(Array(liste.prefix(5).enumerated()), id: \.offset) { i, e in
                    Circle().fill(e.farbe(schema).opacity(i == 0 ? 1 : 0.55)).frame(width: 6, height: 6)
                }
                Spacer(minLength: 2)
                Text("\(frische.text)\(b.aktualisiert.map { " " + Zeit.uhr($0) } ?? "")")
                    .font(.system(size: 10)).foregroundStyle(frische.farbe(t)).lineLimit(1)
            }
        }
    }

    // Mittel: das neueste Briefing mit Überschrift und Kurztext, darunter die übrigen als Streifen
    private func mittel(_ liste: [BriefingEintrag]) -> some View {
        let t = Thema.fuer(schema)
        let b = liste[0]
        return VStack(alignment: .leading, spacing: 5) {
            BriefingKopfzeile(eintrag: b, jetzt: jetzt, langerName: true, abzeichen: 18)
            Text(b.ueberschrift)
                .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(t.text)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Text(b.kurztext)
                .font(.system(size: 10.5)).foregroundStyle(t.text2)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                ForEach(Array(liste.dropFirst().prefix(4).enumerated()), id: \.offset) { _, e in
                    HStack(spacing: 4) {
                        Circle().fill(e.farbe(schema)).frame(width: 5, height: 5)
                        Text(e.kurzname).font(.system(size: 10)).foregroundStyle(t.text3).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    // Groß: alle Briefings untereinander, Überschrift und Kurztext
    private func gross(_ liste: [BriefingEintrag]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(liste.prefix(4).enumerated()), id: \.offset) { i, e in
                if i > 0 { Trenner().padding(.vertical, 2) }
                karte(e, ueberschriftGroesse: 11.5, textGroesse: 10, textZeilen: 2, abzeichen: 14)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }

    // Extragroß: zwei mal zwei Karten gleicher Größe
    private func extraGross(_ liste: [BriefingEintrag]) -> some View {
        let t = Thema.fuer(schema)
        let form = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let sichtbar = Array(liste.prefix(4))
        return VStack(spacing: 10) {
            ForEach(0..<2, id: \.self) { zeile in
                HStack(spacing: 10) {
                    ForEach(0..<2, id: \.self) { spalte in
                        let i = zeile * 2 + spalte
                        Group {
                            if i < sichtbar.count {
                                karte(sichtbar[i], ueberschriftGroesse: 13, textGroesse: 11, textZeilen: 4, langerName: true)
                                    .padding(11)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                    .background(form.fill(t.flaeche))
                                    .overlay(form.strokeBorder(t.linie, lineWidth: 1))
                            } else {
                                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    private func karte(_ e: BriefingEintrag, ueberschriftGroesse: CGFloat, textGroesse: CGFloat, textZeilen: Int,
                       abzeichen: CGFloat = 17, langerName: Bool = false) -> some View {
        let t = Thema.fuer(schema)
        return VStack(alignment: .leading, spacing: 2) {
            BriefingKopfzeile(eintrag: e, jetzt: jetzt, langerName: langerName, abzeichen: abzeichen)
            Text(e.ueberschrift)
                .font(.system(size: ueberschriftGroesse, weight: .semibold)).foregroundStyle(t.text)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Text(e.kurztext)
                .font(.system(size: textGroesse)).foregroundStyle(t.text2)
                .lineLimit(textZeilen).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Widget

struct MorgenbriefingInhalt: View {
    @Environment(\.widgetFamily) private var familie
    let eintrag: Eintrag<MorgenbriefingDaten>

    var body: some View {
        MorgenbriefingAnsicht(daten: eintrag.daten, offline: eintrag.offline, stand: eintrag.stand, groesse: familie.groesse, jetzt: eintrag.date)
            .widgetURL(URL(string: "meine-widgets://briefing")!)
    }
}

struct MorgenbriefingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: "MeineWidgets.Morgenbriefing",
            provider: DatenProvider<MorgenbriefingDaten>(
                schluessel: "morgenbriefing", minuten: 30, beispiel: MorgenbriefingQuelle.beispiel(),
                laden: { try await MorgenbriefingQuelle.laden() },
                // Kurz nach Mitternacht neu zeichnen, damit aus „Heute“ ein „Gestern“ wird
                zeitpunkte: { _, abruf in
                    let kal = Calendar.current
                    guard let mitternacht = kal.date(byAdding: .day, value: 1, to: kal.startOfDay(for: abruf)) else { return [] }
                    return [mitternacht.addingTimeInterval(60)]
                })
        ) { eintrag in
            MorgenbriefingInhalt(eintrag: eintrag)
                .containerBackground(for: .widget) { WidgetFlaeche() }
        }
        .configurationDisplayName("Morgenbriefing")
        .description("Die Briefings vom Morgen als Kurztext: Überschrift und Zusammenfassung, das Aktuellste zuerst.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
        .contentMarginsDisabled()
    }
}

// MARK: - Vorschau

enum MorgenbriefingVorschau {
    @MainActor
    static func bilder(live: Bool) async -> [VorschauBild] {
        let jetzt = Date()
        var daten = MorgenbriefingQuelle.beispiel(jetzt: jetzt)
        if live {
            if let d = try? await MorgenbriefingQuelle.laden() { daten = d } else { print("Morgenbriefing: keine Live-Daten, Beispiel") }
        }
        var bilder = Groesse.allCases.map { g in
            VorschauBild(g.rawValue, g, MorgenbriefingAnsicht(daten: daten, offline: false, stand: jetzt, groesse: g, jetzt: jetzt))
        }
        // Grenzfälle nur mit Beispieldaten: Briefings von gestern, offline, leer
        if !live {
            let gestern = jetzt.addingTimeInterval(-86400)
            var alt = MorgenbriefingQuelle.beispiel(jetzt: gestern)
            alt.briefings = Array(alt.briefings.prefix(3))
            bilder.append(VorschauBild("gross-gestern", .gross,
                MorgenbriefingAnsicht(daten: alt, offline: true, stand: jetzt.addingTimeInterval(-40 * 60), groesse: .gross, jetzt: jetzt)))
            bilder.append(VorschauBild("klein-gestern", .klein,
                MorgenbriefingAnsicht(daten: alt, offline: false, stand: jetzt, groesse: .klein, jetzt: jetzt)))
            bilder.append(VorschauBild("mittel-leer", .mittel,
                MorgenbriefingAnsicht(daten: MorgenbriefingDaten(briefings: []), offline: false, stand: jetzt, groesse: .mittel, jetzt: jetzt)))
        }
        return bilder
    }
}
