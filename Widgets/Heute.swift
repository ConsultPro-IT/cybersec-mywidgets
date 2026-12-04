import WidgetKit
import SwiftUI

// Widget „Heute“: Datum, Wetter und nächste Termine in einem. Nutzt WetterQuelle und KalenderQuelle samt deren
// Bausteinen (Wetter.swift, Kalender.swift). Fehlt eines von beiden, bleibt der andere Teil sichtbar.

// MARK: - Daten

struct HeuteDaten: Codable {
    var wetter: WetterDaten?
    /// `true`, wenn der Wetterabruf scheiterte und der zuletzt gemerkte Stand gezeigt wird
    var wetterAlt: Bool
    var kalender: KalenderDaten
}

enum HeuteQuelle {
    /// Holt Wetter und Kalender gleichzeitig; schlägt der Wetterabruf fehl, bleibt der letzte Wetterstand erhalten
    static func laden() async throws -> HeuteDaten {
        async let abruf: WetterDaten? = try? await WetterQuelle.laden()
        let kalender = KalenderQuelle.lesen()
        let wetter = await abruf
        if let wetter { return HeuteDaten(wetter: wetter, wetterAlt: false, kalender: kalender) }
        let alt = Zwischenspeicher.gemerkt(HeuteDaten.self, schluessel: "heute")?.wert.wetter
        return HeuteDaten(wetter: alt, wetterAlt: alt != nil, kalender: kalender)
    }

    static func zeitpunkte(_ d: HeuteDaten, _ abruf: Date) -> [Date] {
        var z = Set(d.kalender.zeitpunkte(ab: abruf))
        if let w = d.wetter { z.formUnion(w.stundenZeitpunkte(ab: abruf)) }
        return z.sorted()
    }
}

// MARK: - Bausteine

/// Drei-Tage-Vorschau: Wochentag, Symbol, Höchst- und Tiefstwert
struct HeuteDreiTage: View {
    @Environment(\.colorScheme) private var schema
    let tage: [WetterTag]

    var body: some View {
        let t = Thema.fuer(schema)
        HStack(spacing: 6) {
            ForEach(Array(tage.enumerated()), id: \.offset) { _, tag in
                VStack(spacing: 3) {
                    Text(Zeit.wochentag(tag.datum)).font(.system(size: 10.5, weight: .medium)).foregroundStyle(t.text3)
                    WetterSymbol(code: tag.code, tag: true, groesse: 17).frame(height: 20)
                    HStack(spacing: 4) {
                        Text(Zahl.grad(tag.maximal)).foregroundStyle(t.text)
                        Text(Zahl.grad(tag.minimal)).foregroundStyle(t.text3)
                    }
                    .font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.flaeche))
            }
        }
    }
}

// MARK: - Ansicht

struct HeuteAnsicht: View {
    @Environment(\.colorScheme) private var schema
    let daten: HeuteDaten?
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
                KeineDaten(text: "Keine Daten")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(schein(t))
    }

    private func schein(_ t: Thema) -> some View {
        let farbe = daten?.wetter.map { WetterCode.stimmung($0.jetzt.code, tag: $0.jetzt.tag) } ?? t.akzent
        return RadialGradient(colors: [farbe.opacity(t.dunkel ? 0.20 : 0.16), .clear],
                              center: UnitPoint(x: 0.95, y: 0.02), startRadius: 0, endRadius: 230)
    }

    @ViewBuilder
    private func inhalt(_ d: HeuteDaten, _ t: Thema) -> some View {
        switch groesse {
        case .gross: gross(d, t)
        case .extraGross: extraGross(d, t)
        default: mittel(d, t)
        }
    }

    // MARK: Teile

    private func kopf(_ d: HeuteDaten, _ t: Thema) -> some View {
        HStack(spacing: 6) {
            WidgetKopf(symbol: "sun.horizon.fill", titel: "Heute", zusatz: d.wetter?.ort, farbe: t.akzent)
            if offline { OfflineMarke(stand: stand) }
        }
    }

    private func datum(_ t: Thema, wochentag: CGFloat, tag: CGFloat, mitWoche: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(Zeit.wochentagLang(jetzt))
                .font(.system(size: wochentag, weight: .semibold)).tracking(-wochentag * 0.015)
                .foregroundStyle(t.text)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text("\(KalRechnung.tag(jetzt)). \(KalRechnung.monatsname(jetzt))" + (mitWoche ? " · KW \(KalRechnung.kalenderwoche(jetzt))" : ""))
                .font(.system(size: tag, weight: .medium)).foregroundStyle(t.text2)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    /// Wetter jetzt: Symbol, Temperatur, Höchst- und Tiefstwert (schmal: untereinander) und Beschreibung; ohne Wetter ein Hinweis
    private func wetterZeile(_ d: HeuteDaten, _ t: Thema, zahl: CGFloat, symbol: CGFloat, schmal: Bool = false) -> some View {
        Group {
            if let w = d.wetter {
                let tag = w.heute(jetzt)
                let beschreibung = d.wetterAlt ? "Stand veraltet" : WetterCode.text(w.jetzt.code)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: schmal ? 6 : 8) {
                        WetterSymbol(code: w.jetzt.code, tag: w.jetzt.tag, groesse: symbol)
                        Text(Zahl.grad(w.jetzt.temperatur))
                            .font(.system(size: zahl, weight: .semibold)).tracking(-zahl * 0.03).foregroundStyle(t.text)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        if let tag {
                            if schmal {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text("↑ \(Zahl.grad(tag.maximal))")
                                    Text("↓ \(Zahl.grad(tag.minimal))")
                                }
                                .font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(t.text2)
                            } else {
                                Text("↑ \(Zahl.grad(tag.maximal))  ↓ \(Zahl.grad(tag.minimal))")
                                    .font(.system(size: 11.5, weight: .medium)).monospacedDigit().foregroundStyle(t.text2)
                                    .lineLimit(1)
                            }
                        }
                    }
                    Text(beschreibung)
                        .font(.system(size: 11)).foregroundStyle(d.wetterAlt ? t.warn : t.text3)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "wifi.slash").font(.system(size: 13)).foregroundStyle(t.text3)
                    Text("Wetter nicht abrufbar").font(.system(size: 11.5)).foregroundStyle(t.text3)
                }
            }
        }
    }

    /// Wind, Gefühlt, Sonnenauf- und -untergang in einer Zeile
    private func faktenZeile(_ w: WetterDaten, _ t: Thema) -> some View {
        HStack(spacing: 12) {
            WetterFakt(symbol: "wind", text: "\(Int(w.jetzt.wind.rounded())) km/h")
            WetterFakt(symbol: "thermometer.medium", text: "Gefühlt \(Zahl.grad(w.jetzt.gefuehlt))")
            if let tag = w.heute(jetzt) {
                WetterFakt(symbol: "sunrise.fill", text: Zeit.uhr(tag.aufgang), farbe: Color(hex: 0xfbbf24))
                WetterFakt(symbol: "sunset.fill", text: Zeit.uhr(tag.untergang), farbe: Color(hex: 0xfb923c))
            }
            Spacer(minLength: 0)
        }
    }

    private func termine(_ d: HeuteDaten, hoehe: CGFloat, stil: KalStil, tage: Int, proTag: Int, ganztag: Int, _ t: Thema) -> some View {
        Group {
            if d.kalender.zugriff {
                KalListe(zeilen: d.kalender.zeilen(ab: jetzt, hoehe: hoehe, stil: stil, tage: tage, maxProTag: proTag, maxGanztag: ganztag),
                         jetzt: jetzt, stil: stil)
            } else {
                KalenderOhneZugriff(status: d.kalender.status, kompakt: true)
                    .frame(height: hoehe)
            }
        }
    }

    // MARK: Größen

    private func mittel(_ d: HeuteDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            kopf(d, t)
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    datum(t, wochentag: 21, tag: 11.5, mitWoche: false)
                    Spacer(minLength: 4)
                    wetterZeile(d, t, zahl: 27, symbol: 22, schmal: true)
                }
                .frame(width: 112, alignment: .topLeading)
                Rectangle().fill(t.linie).frame(width: 1)
                termine(d, hoehe: 106, stil: .kompakt, tage: 2, proTag: 3, ganztag: 1, t)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private func gross(_ d: HeuteDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            kopf(d, t)
            datum(t, wochentag: 24, tag: 12.5)
            wetterZeile(d, t, zahl: 32, symbol: 28)
            if let w = d.wetter {
                WetterStundenLeiste(stunden: w.ab(jetzt, anzahl: 6), symbolGroesse: 17, zeigeRegen: false)
            }
            Trenner()
            termine(d, hoehe: d.wetter == nil ? 215 : 130, stil: .kompakt, tage: 3, proTag: d.wetter == nil ? 5 : 3, ganztag: 1, t)
            Spacer(minLength: 0)
        }
    }

    private func extraGross(_ d: HeuteDaten, _ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            kopf(d, t)
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    datum(t, wochentag: 30, tag: 13.5)
                    wetterZeile(d, t, zahl: 38, symbol: 34)
                    if let w = d.wetter { faktenZeile(w, t) }
                    Spacer(minLength: 0)
                    if let w = d.wetter {
                        WetterStundenLeiste(stunden: w.ab(jetzt, anzahl: 6), symbolGroesse: 17, zeigeRegen: false)
                        HeuteDreiTage(tage: Array(w.tage.dropFirst().prefix(3)))
                    }
                }
                .frame(width: 310, alignment: .topLeading)
                Rectangle().fill(t.linie).frame(width: 1)
                termine(d, hoehe: 290, stil: .zweizeilig, tage: 7, proTag: 4, ganztag: 2, t)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }
}

// MARK: - Widget

struct HeuteInhalt: View {
    let eintrag: Eintrag<HeuteDaten>
    @Environment(\.widgetFamily) private var familie

    var body: some View {
        let zugriff = eintrag.daten?.kalender.zugriff ?? true
        HeuteAnsicht(daten: eintrag.daten, offline: eintrag.offline, stand: eintrag.stand, jetzt: eintrag.date, groesse: familie.groesse)
            .widgetURL(URL(string: zugriff ? "meine-widgets://kalender" : "meine-widgets://kalender-zugriff")!)
    }
}

struct HeuteWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: "MeineWidgets.Heute",
            provider: DatenProvider<HeuteDaten>(
                schluessel: "heute", minuten: 15,
                beispiel: HeuteBeispiel.daten(jetzt: HeuteBeispiel.jetzt),
                laden: { try await HeuteQuelle.laden() },
                zeitpunkte: { daten, abruf in HeuteQuelle.zeitpunkte(daten, abruf) })
        ) { eintrag in
            HeuteInhalt(eintrag: eintrag)
                .containerBackground(for: .widget) { WidgetFlaeche() }
        }
        .configurationDisplayName("Heute")
        .description("Datum, Wetter und die nächsten Termine auf einen Blick.")
        .supportedFamilies([.systemMedium, .systemLarge, .systemExtraLarge])
        .contentMarginsDisabled()
    }
}

// MARK: - Beispieldaten und Vorschau

enum HeuteBeispiel {
    static var jetzt: Date { KalenderBeispiel.jetzt }

    static func daten(jetzt: Date) -> HeuteDaten {
        HeuteDaten(wetter: WetterBeispiel.daten(jetzt: jetzt), wetterAlt: false, kalender: KalenderBeispiel.daten(jetzt: jetzt))
    }
}

enum HeuteVorschau {
    /// Das Wetter kommt bei `live` echt, die Termine sind immer erfunden (die Vorschau fragt EventKit nie)
    @MainActor
    static func bilder(live: Bool) async -> [VorschauBild] {
        var jetzt = HeuteBeispiel.jetzt
        var daten = HeuteBeispiel.daten(jetzt: jetzt)
        if live, let w = try? await WetterQuelle.laden() {
            jetzt = Date()
            daten = HeuteDaten(wetter: w, wetterAlt: false, kalender: KalenderBeispiel.daten(jetzt: jetzt))
        }
        var liste: [VorschauBild] = [.mittel, .gross, .extraGross].map { g in
            VorschauBild(g.rawValue, g, HeuteAnsicht(daten: daten, offline: false, stand: nil, jetzt: jetzt, groesse: g))
        }
        var ohne = daten
        ohne.kalender = KalenderDaten(zugriff: false, status: "noch nicht entschieden", termine: [])
        liste.append(VorschauBild("mittel-ohne-zugriff", .mittel, HeuteAnsicht(daten: ohne, offline: false, stand: nil, jetzt: jetzt, groesse: .mittel)))
        var keinWetter = daten
        keinWetter.wetter = nil
        liste.append(VorschauBild("gross-ohne-wetter", .gross, HeuteAnsicht(daten: keinWetter, offline: false, stand: nil, jetzt: jetzt, groesse: .gross)))
        return liste
    }
}
