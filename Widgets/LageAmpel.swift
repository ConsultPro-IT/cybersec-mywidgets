import WidgetKit
import SwiftUI

// Widget „Lage-Ampel“: Gesamtstufe der Lage aus dem Board (GET :7076/api/lage, rund 1,6 KB) mit Ring aus den Zählern
// (in Ordnung / Hinweise / Warnungen / kritisch), den drei dringendsten Punkten und dem Kurztext.
// Größen: klein, mittel, groß, extraGroß. Klick öffnet die Übersicht des Fensters „CyberSec-Lagebild“.

// MARK: - Daten

struct LagePunkt: Codable {
    var titel: String
    var warum: String
    var stufe: Stufe
}

struct LageAmpelDaten: Codable {
    var stufe: Stufe
    var titel: String
    var text: String
    var ok: Int
    var hinweis: Int
    var warnung: Int
    var kritisch: Int
    var gesamt: Int
    var okProzent: Int
    /// die dringendsten Punkte, nach Stufe sortiert (höchstens drei)
    var punkte: [LagePunkt]
    /// Zeitpunkt der Auswertung
    var zeit: Date
    /// Quelle meldet „stale“ oder die Auswertung ist älter als drei Stunden
    var veraltet: Bool
}

extension LageAmpelDaten {
    /// Erfundene Beispieldaten für Galerie, Platzhalter und Vorschau
    static var beispiel: LageAmpelDaten {
        LageAmpelDaten(
            stufe: .warnung,
            titel: "Updates und eine Sicherung brauchen Aufmerksamkeit",
            text: "Zwei Server haben ausstehende Sicherheitsupdates. Die nächtliche Datenbanksicherung ist seit sechs Tagen nicht gelaufen. Alles andere ist unauffällig.",
            ok: 212, hinweis: 9, warnung: 4, kritisch: 0, gesamt: 225, okProzent: 94,
            punkte: [
                LagePunkt(titel: "Veraltete Pakete auf Server A und B", warum: "41 Updates ausstehend, davon 38 sicherheitsrelevant. Ohne Updates bleiben bekannte Lücken offen.", stufe: .warnung),
                LagePunkt(titel: "Datenbanksicherung seit 6 Tagen überfällig", warum: "Die tägliche Vollsicherung fehlt oder ist zu alt. Datenverlust bei Ausfall möglich.", stufe: .warnung),
                LagePunkt(titel: "Zertifikat läuft in 12 Tagen ab", warum: "Die Verlängerung ist nicht automatisiert und sollte rechtzeitig angestoßen werden.", stufe: .hinweis),
            ],
            zeit: Date().addingTimeInterval(-8 * 60), veraltet: false)
    }
}

// MARK: - Quelle

enum LageAmpelQuelle {
    private struct Roh: Decodable {
        struct Zaehler: Decodable { let ok: Int?; let hint: Int?; let warn: Int?; let crit: Int? }
        struct Punkt: Decodable { let titel: String?; let warum: String?; let stufe: String? }
        let ts: Double?
        let stale: Bool?
        let stufe: String?
        let titel: String?
        let text: String?
        let counts: Zaehler?
        let total: Int?
        let ok_pct: Int?
        let attention: [Punkt]?
    }

    static func laden() async throws -> LageAmpelDaten {
        let r: Roh = try await Abruf.json(Konfiguration.nas(7076, "/api/lage"), als: Roh.self)
        let ok = r.counts?.ok ?? 0, hinweis = r.counts?.hint ?? 0, warnung = r.counts?.warn ?? 0, kritisch = r.counts?.crit ?? 0
        let summe = ok + hinweis + warnung + kritisch
        let gesamt = r.total ?? summe
        let zeit = r.ts.map { Date(timeIntervalSince1970: $0) } ?? Date()
        // Stabil nach Stufe sortieren: kritisch zuerst, bei gleicher Stufe bleibt die Reihenfolge der Quelle
        let punkte = (r.attention ?? []).enumerated()
            .map { (i: $0.offset, p: LagePunkt(titel: ($0.element.titel ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                                               warum: ($0.element.warum ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                                               stufe: Stufe($0.element.stufe))) }
            .sorted { ($0.p.stufe, $0.i) < ($1.p.stufe, $1.i) }
            .prefix(3).map { $0.p }
        return LageAmpelDaten(
            stufe: Stufe(r.stufe),
            titel: r.titel ?? "",
            text: r.text ?? "",
            ok: ok, hinweis: hinweis, warnung: warnung, kritisch: kritisch,
            gesamt: gesamt,
            okProzent: r.ok_pct ?? (gesamt > 0 ? Int((Double(ok) * 100 / Double(gesamt)).rounded()) : 0),
            punkte: Array(punkte),
            zeit: zeit,
            veraltet: (r.stale ?? false) || Date().timeIntervalSince(zeit) > 3 * 3600)
    }
}

// MARK: - Bausteine

/// Ring aus den Zählern (kritisch, Warnung, Hinweis zuerst, der Rest in Grün) mit dem Stufensymbol in der Mitte
private struct LageRing: View {
    let daten: LageAmpelDaten
    let t: Thema
    let durchmesser: CGFloat

    var body: some View {
        let farbe = t.farbe(daten.stufe)
        ZStack {
            Canvas { ctx, size in
                let linie = size.width * 0.09
                let radius = (min(size.width, size.height) - linie) / 2
                let mitte = CGPoint(x: size.width / 2, y: size.height / 2)
                var segmente: [(Int, Color)] = [(daten.kritisch, t.schlecht), (daten.warnung, t.warn), (daten.hinweis, t.hinweis), (daten.ok, t.ok)]
                segmente = segmente.filter { $0.0 > 0 }
                let summe = Double(segmente.reduce(0) { $0 + $1.0 })
                // Spur unter dem Ring
                ctx.stroke(Path { $0.addArc(center: mitte, radius: radius, startAngle: .degrees(0), endAngle: .degrees(360), clockwise: false) },
                           with: .color(t.linie), lineWidth: linie)
                guard summe > 0 else { return }
                let luecke = segmente.count > 1 ? 4.5 : 0.0
                // Kleine Anteile bekommen eine Mindestbreite, damit auch ein einzelner Befund im Ring sichtbar bleibt
                let mindest = 10.0 + luecke
                var spannen = segmente.map { 360 * Double($0.0) / summe }
                let zuwenig = spannen.filter { $0 < mindest }
                if !zuwenig.isEmpty, let grosser = spannen.indices.max(by: { spannen[$0] < spannen[$1] }) {
                    let fehlt = zuwenig.reduce(0) { $0 + (mindest - $1) }
                    for i in spannen.indices where spannen[i] < mindest { spannen[i] = mindest }
                    spannen[grosser] = max(mindest, spannen[grosser] - fehlt)
                }
                var winkel = -90.0
                for (i, s) in segmente.enumerated() {
                    let von = winkel + luecke / 2
                    let bis = winkel + spannen[i] - luecke / 2
                    ctx.stroke(Path { $0.addArc(center: mitte, radius: radius, startAngle: .degrees(von), endAngle: .degrees(max(bis, von + 1)), clockwise: false) },
                               with: .color(s.1), style: StrokeStyle(lineWidth: linie, lineCap: .butt))
                    winkel += spannen[i]
                }
            }
            Image(systemName: daten.stufe.symbol)
                .font(.system(size: durchmesser * 0.40, weight: .semibold))
                .foregroundStyle(farbe)
                .shadow(color: farbe.opacity(0.55), radius: durchmesser * 0.09)
        }
        .frame(width: durchmesser, height: durchmesser)
    }
}

/// Ein dringender Punkt: Stufenpunkt, Titel, auf Wunsch darunter die Begründung
private struct LageZeile: View {
    let punkt: LagePunkt
    let t: Thema
    var mitWarum = false
    var titelZeilen = 1
    var schrift: CGFloat = 11.5

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Punkt(farbe: t.farbe(punkt.stufe), groesse: 6).padding(.top, 4.5)
            VStack(alignment: .leading, spacing: 1.5) {
                Text(punkt.titel)
                    .font(.system(size: schrift, weight: .medium))
                    .foregroundStyle(t.text)
                    .lineLimit(titelZeilen)
                    .fixedSize(horizontal: false, vertical: titelZeilen > 1)
                if mitWarum && !punkt.warum.isEmpty {
                    Text(punkt.warum)
                        .font(.system(size: 10.5))
                        .foregroundStyle(t.text3)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// Zähler in einer Zeile: Punkt, Zahl fett, Beschriftung gedämpft
private struct LageZaehler: View {
    let zahl: Int
    let name: String
    let farbe: Color
    let t: Thema

    var body: some View {
        HStack(spacing: 4) {
            Punkt(farbe: farbe, groesse: 6)
            Text("\(Zahl.ganz(zahl))").font(.system(size: 11.5, weight: .semibold)).monospacedDigit().foregroundStyle(t.text)
            Text(name).font(.system(size: 11)).foregroundStyle(t.text3).lineLimit(1)
        }
    }
}

/// Fläche des Widgets, getönt in der Stufenfarbe
struct LageFlaeche: View {
    @Environment(\.colorScheme) private var schema
    let stufe: Stufe?

    var body: some View {
        let t = Thema.fuer(schema)
        WidgetFlaeche(toenung: stufe.map { t.farbe($0) })
    }
}

// MARK: - Ansicht

struct LageAnsicht: View {
    @Environment(\.colorScheme) private var schema
    let daten: LageAmpelDaten?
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
                    KeineDaten(text: "Keine Daten vom Lagebild")
                }
            }
        }
        .padding(groesse == .klein ? 13 : 14)
    }

    // Kopfzeile: Titel, rechts Stand; bei Netzausfall die Offline-Marke, bei alter Auswertung ein Warn-Chip
    private func kopf(_ d: LageAmpelDaten?, _ t: Thema) -> some View {
        HStack(spacing: 6) {
            WidgetKopf(symbol: "shield.lefthalf.filled", titel: "Lage",
                       zusatz: (offline || d == nil || d?.veraltet == true || groesse == .klein) ? nil : "Stand \(Zeit.vor(d!.zeit, jetzt: jetzt))",
                       farbe: d.map { t.farbe($0.stufe) })
            if offline {
                if groesse == .klein { Chip(text: "Offline", farbe: t.warn, symbol: "wifi.slash").fixedSize() } else { OfflineMarke(stand: stand) }
            } else if let d, d.veraltet {
                if groesse == .klein { Chip(text: "Veraltet", farbe: t.warn, symbol: "clock.badge.exclamationmark").fixedSize() } else {
                Chip(text: "Veraltet · \(Zeit.vor(d.zeit, jetzt: jetzt))", farbe: t.warn, symbol: "clock.badge.exclamationmark").fixedSize() }
            }
        }
    }

    private func stufenName(_ d: LageAmpelDaten, _ t: Thema, _ groesse: CGFloat) -> some View {
        Text(d.stufe.name)
            .font(.system(size: groesse, weight: .semibold))
            .tracking(-0.4)
            .foregroundStyle(t.farbe(d.stufe))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    /// Kurzsatz zu den Zählern: „6 Warnungen · 14 Hinweise“
    private func zaehlerSatz(_ d: LageAmpelDaten, hoechstens: Int = 3) -> String {
        var teile: [String] = []
        if d.kritisch > 0 { teile.append("\(d.kritisch) kritisch") }
        if d.warnung > 0 { teile.append(d.warnung == 1 ? "1 Warnung" : "\(d.warnung) Warnungen") }
        if d.hinweis > 0 { teile.append(d.hinweis == 1 ? "1 Hinweis" : "\(d.hinweis) Hinweise") }
        return teile.isEmpty ? "Alles in Ordnung" : teile.prefix(hoechstens).joined(separator: " · ")
    }

    // MARK: klein

    private func klein(_ d: LageAmpelDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            kopf(d, t)
            Spacer(minLength: 0)
            HStack {
                Spacer(minLength: 0)
                LageRing(daten: d, t: t, durchmesser: 74)
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 1) {
                stufenName(d, t, 16)
                Text(zaehlerSatz(d, hoechstens: 2))
                    .font(.system(size: 10))
                    .foregroundStyle(t.text3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    // MARK: mittel

    private func mittel(_ d: LageAmpelDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            kopf(d, t)
            HStack(alignment: .center, spacing: 14) {
                VStack(spacing: 5) {
                    LageRing(daten: d, t: t, durchmesser: 80)
                    Text("\(d.okProzent) % in Ordnung")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(t.text3)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(width: 84)
                VStack(alignment: .leading, spacing: 4) {
                    VStack(alignment: .leading, spacing: 1) {
                        stufenName(d, t, 19)
                        if !d.titel.isEmpty {
                            Text(d.titel)
                                .font(.system(size: 10.5))
                                .foregroundStyle(t.text2)
                                .lineLimit(1)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4.5) {
                        ForEach(Array(d.punkte.enumerated()), id: \.offset) { _, p in
                            LageZeile(punkt: p, t: t, schrift: 11)
                        }
                    }
                    .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
        }
    }

    // MARK: groß

    private func gross(_ d: LageAmpelDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            kopf(d, t)
            HStack(alignment: .center, spacing: 14) {
                LageRing(daten: d, t: t, durchmesser: 82)
                VStack(alignment: .leading, spacing: 4) {
                    stufenName(d, t, 24)
                    if !d.titel.isEmpty {
                        Text(d.titel).font(.system(size: 11.5)).foregroundStyle(t.text2).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                    Text("\(d.okProzent) % von \(Zahl.ganz(d.gesamt)) Prüfungen ok")
                        .font(.system(size: 10.5)).foregroundStyle(t.text3).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            zaehlerReihe(d, t)
            if !d.text.isEmpty {
                Text(d.text).font(.system(size: 10.5)).foregroundStyle(t.text2).lineLimit(2)
            }
            Trenner()
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(d.punkte.enumerated()), id: \.offset) { _, p in
                    LageZeile(punkt: p, t: t, mitWarum: true)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func zaehlerReihe(_ d: LageAmpelDaten, _ t: Thema) -> some View {
        HStack(spacing: 12) {
            LageZaehler(zahl: d.ok, name: "in Ordnung", farbe: t.ok, t: t)
            LageZaehler(zahl: d.hinweis, name: "Hinweise", farbe: t.hinweis, t: t)
            LageZaehler(zahl: d.warnung, name: "Warnungen", farbe: t.warn, t: t)
            if d.kritisch > 0 { LageZaehler(zahl: d.kritisch, name: "kritisch", farbe: t.schlecht, t: t) }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
    }

    // MARK: extraGroß

    private func extraGross(_ d: LageAmpelDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            kopf(d, t)
            HStack(alignment: .top, spacing: 22) {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(alignment: .center, spacing: 14) {
                        LageRing(daten: d, t: t, durchmesser: 108)
                        VStack(alignment: .leading, spacing: 5) {
                            stufenName(d, t, 28)
                            if !d.titel.isEmpty {
                                Text(d.titel).font(.system(size: 12)).foregroundStyle(t.text2).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                            }
                            Text("\(d.okProzent) % von \(Zahl.ganz(d.gesamt)) Prüfungen ok")
                                .font(.system(size: 10.5)).foregroundStyle(t.text3).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    zaehlerReihe(d, t)
                    if !d.text.isEmpty {
                        Text(d.text).font(.system(size: 11.5)).foregroundStyle(t.text2).lineLimit(5).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Segmentleiste(segmente: [(Double(d.kritisch), t.schlecht), (Double(d.warnung), t.warn), (Double(d.hinweis), t.hinweis), (Double(d.ok), t.ok)], hoehe: 7)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                Rectangle().fill(t.linie).frame(width: 1)
                VStack(alignment: .leading, spacing: 11) {
                    Text("DRINGENDSTE PUNKTE")
                        .font(.system(size: 10, weight: .semibold)).tracking(1.0).foregroundStyle(t.text3)
                    ForEach(Array(d.punkte.enumerated()), id: \.offset) { _, p in
                        LageZeile(punkt: p, t: t, mitWarum: true, titelZeilen: 2)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }
}

// MARK: - Widget

private struct LageWidgetInhalt: View {
    @Environment(\.widgetFamily) private var familie
    let eintrag: Eintrag<LageAmpelDaten>

    var body: some View {
        LageAnsicht(daten: eintrag.daten, offline: eintrag.offline, stand: eintrag.stand, groesse: familie.groesse, jetzt: eintrag.date)
            .widgetURL(URL(string: "cybersec-lagebild://uebersicht")!)
    }
}

struct LageAmpelWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: "MeineWidgets.LageAmpel",
            provider: DatenProvider<LageAmpelDaten>(
                schluessel: "lage-ampel", minuten: 15, beispiel: .beispiel,
                laden: { try await LageAmpelQuelle.laden() })
        ) { eintrag in
            LageWidgetInhalt(eintrag: eintrag)
                .containerBackground(for: .widget) { LageFlaeche(stufe: eintrag.daten?.stufe) }
        }
        .configurationDisplayName("Lage-Ampel")
        .description("Gesamtstufe der Lage mit den dringendsten Punkten aus dem Board.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
        .contentMarginsDisabled()
    }
}

// MARK: - Vorschau

enum LageAmpelVorschau {
    @MainActor
    static func bilder(live: Bool) async -> [VorschauBild] {
        var daten = LageAmpelDaten.beispiel
        if live {
            do { daten = try await LageAmpelQuelle.laden() } catch { print("Lage-Ampel: Live-Abruf fehlgeschlagen (\(error)), nehme Beispieldaten") }
        }
        let d = daten
        func bild(_ name: String, _ g: Groesse) -> VorschauBild {
            VorschauBild(name, g, LageAnsicht(daten: d, offline: false, stand: nil, groesse: g).background(LageFlaeche(stufe: d.stufe)))
        }
        var liste = Groesse.allCases.map { bild($0.rawValue, $0) }
        // Zusatzbilder: andere Stufen und der Ausfall der Quelle
        var ok = d; ok.stufe = .ok; ok.kritisch = 0; ok.warnung = 0; ok.hinweis = 3; ok.punkte = []; ok.titel = "Alles ruhig"; ok.text = "Keine Auffälligkeiten."
        liste.append(VorschauBild("mittel-ok", .mittel, LageAnsicht(daten: ok, offline: false, stand: nil, groesse: .mittel).background(LageFlaeche(stufe: .ok))))
        var krit = d; krit.stufe = .kritisch; krit.kritisch = 2
        liste.append(VorschauBild("klein-kritisch", .klein, LageAnsicht(daten: krit, offline: true, stand: Date().addingTimeInterval(-3_000), groesse: .klein).background(LageFlaeche(stufe: .kritisch))))
        var alt = d; alt.veraltet = true; alt.zeit = Date().addingTimeInterval(-5 * 3600)
        liste.append(VorschauBild("mittel-veraltet", .mittel, LageAnsicht(daten: alt, offline: false, stand: nil, groesse: .mittel).background(LageFlaeche(stufe: alt.stufe))))
        return liste
    }
}
