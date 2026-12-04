import SwiftUI
import UIKit

// Ansichten der iOS-App: drei Reiter (Start, Datenquellen, Briefings), dieselbe Farbwelt wie die Widgets und die Mac-App.

struct IOSHaupt: View {
    @Environment(\.colorScheme) private var schema
    @ObservedObject var zustand: IOSZustand

    var body: some View {
        let t = Thema.fuer(schema)
        TabView(selection: $zustand.reiter) {
            IOSStart(recht: zustand.recht)
                .tabItem { Label("Start", systemImage: "square.grid.2x2") }
                .tag(IOSZustand.Reiter.start)
            IOSQuellen(stand: zustand.quellen)
                .tabItem { Label("Datenquellen", systemImage: "antenna.radiowaves.left.and.right") }
                .tag(IOSZustand.Reiter.quellen)
            IOSBriefings(stand: zustand.briefings)
                .tabItem { Label("Briefings", systemImage: "newspaper") }
                .tag(IOSZustand.Reiter.briefing)
        }
        .tint(t.akzent)
    }
}

// MARK: - Bausteine

private struct IOSSeite<Inhalt: View>: View {
    @Environment(\.colorScheme) private var schema
    let titel: String
    let inhalt: Inhalt
    init(_ titel: String, @ViewBuilder _ inhalt: () -> Inhalt) { self.titel = titel; self.inhalt = inhalt() }

    var body: some View {
        let t = Thema.fuer(schema)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(titel).font(.system(size: 28, weight: .semibold)).tracking(-0.5).foregroundStyle(t.text)
                    .padding(.top, 8)
                inhalt
            }
            .padding(.horizontal, 18).padding(.bottom, 24)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(
            ZStack {
                t.hintergrund
                RadialGradient(colors: [t.glow1, .clear], center: .topLeading, startRadius: 0, endRadius: 480)
                RadialGradient(colors: [t.glow2, .clear], center: .bottomTrailing, startRadius: 0, endRadius: 440)
            }.ignoresSafeArea()
        )
    }
}

private struct IOSKarte<Inhalt: View>: View {
    @Environment(\.colorScheme) private var schema
    let inhalt: Inhalt
    init(@ViewBuilder _ inhalt: () -> Inhalt) { self.inhalt = inhalt() }

    var body: some View {
        let t = Thema.fuer(schema)
        let form = RoundedRectangle(cornerRadius: 14, style: .continuous)
        inhalt
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(form.fill(t.flaeche))
            .overlay(form.strokeBorder(t.linie, lineWidth: 1))
    }
}

private struct IOSKnopf: View {
    @Environment(\.colorScheme) private var schema
    let titel: String
    var symbol: String? = nil
    let aktion: () -> Void

    var body: some View {
        let t = Thema.fuer(schema)
        Button(action: aktion) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 13, weight: .semibold)) }
                Text(titel).font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(t.dunkel ? Color(hex: 0x0e1321) : Color.white)
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(Capsule().fill(t.akzent))
        }
        .buttonStyle(.plain)
    }
}

private struct IOSUeberschrift: View {
    @Environment(\.colorScheme) private var schema
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(1.1)
            .foregroundStyle(Thema.fuer(schema).text3).padding(.horizontal, 2)
    }
}

// MARK: - Start

private struct IOSStart: View {
    @Environment(\.colorScheme) private var schema
    @ObservedObject var recht: KalenderRecht

    var body: some View {
        let t = Thema.fuer(schema)
        IOSSeite("Meine Widgets") {
            VStack(alignment: .leading, spacing: 8) {
                IOSUeberschrift(text: "Kalender-Freigabe")
                IOSKarte {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            Punkt(farbe: recht.erlaubt ? t.ok : (recht.status == .notDetermined ? t.hinweis : t.warn), groesse: 9)
                            Text("Zugriff auf den Kalender: \(recht.text)").font(.system(size: 15, weight: .medium)).foregroundStyle(t.text)
                            Spacer(minLength: 0)
                        }
                        if recht.erlaubt {
                            Text(recht.termine.map { "Gelesen: \($0) Termine in den nächsten 7 Tagen." } ?? "Termine werden gelesen …")
                                .font(.system(size: 14)).foregroundStyle(t.text2)
                        } else if recht.status == .denied || recht.status == .restricted {
                            Text("Der Zugriff wurde abgelehnt. In den Einstellungen unter „Meine Widgets“ → „Kalender“ lässt er sich einschalten.")
                                .font(.system(size: 14)).foregroundStyle(t.text2).fixedSize(horizontal: false, vertical: true)
                            IOSKnopf(titel: "Einstellungen öffnen", symbol: "gearshape") {
                                if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                            }
                        } else {
                            Text("Damit das Kalender-Widget Termine zeigt, braucht die App einmal die Erlaubnis.")
                                .font(.system(size: 14)).foregroundStyle(t.text2).fixedSize(horizontal: false, vertical: true)
                            IOSKnopf(titel: "Kalender-Zugriff erlauben", symbol: "calendar.badge.checkmark") { Task { await recht.anfragen() } }
                        }
                        if let f = recht.fehler { Text(f).font(.system(size: 13)).foregroundStyle(t.warn) }
                        Trenner()
                        Text("Auf iPhone und iPad hat jedes Gerät eigene Kalender-Konten: iCloud und Google kommen von selbst, ein Exchange- oder Microsoft-365-Konto muss in den iOS-Einstellungen unter „Kalender“ → „Accounts“ noch einmal hinzugefügt werden.")
                            .font(.system(size: 12.5)).foregroundStyle(t.text3).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                IOSUeberschrift(text: "Widgets hinzufügen")
                IOSKarte {
                    Text("Auf dem Home-Bildschirm eine freie Stelle lange drücken → oben links auf „+“ tippen (je nach iOS-Version öffnet sich ein Menü: dort „Widget hinzufügen“) → „Meine Widgets“ wählen → Größe wählen und „Widget hinzufügen“. Auf dem iPad geht es genauso.")
                        .font(.system(size: 14)).foregroundStyle(t.text2).fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                IOSUeberschrift(text: "Zum Wissen")
                IOSKarte {
                    Text("Die Widgets lesen Adressen im Heimnetz. Sie zeigen Werte im Heim-WLAN; unterwegs nur, wenn das VPN zum Heimnetz aktiv ist. Ohne Verbindung zeigen sie den letzten Stand mit „Offline“. iOS aktualisiert Widgets nach eigenem Takt, etwa alle 15 bis 30 Minuten.")
                        .font(.system(size: 14)).foregroundStyle(t.text2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: - Datenquellen

private struct IOSQuellen: View {
    @Environment(\.colorScheme) private var schema
    @ObservedObject var stand: QuellenStand

    var body: some View {
        let t = Thema.fuer(schema)
        IOSSeite("Datenquellen") {
            HStack {
                IOSUeberschrift(text: "Erreichbarkeit")
                Spacer()
                if let g = stand.geprueft { Text("geprüft \(Zeit.uhr(g))").font(.system(size: 12)).foregroundStyle(t.text3) }
            }
            IOSKarte {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Array(Quellen.alle.enumerated()), id: \.element.id) { i, q in
                        if i > 0 { Trenner() }
                        zeile(t, name: q.name, fuer: q.fuer, ergebnis: stand.ergebnisse[q.id])
                    }
                }
            }
            IOSKnopf(titel: stand.laeuft ? "Prüfe …" : "Erneut prüfen", symbol: "arrow.clockwise") { Task { await stand.pruefen() } }
            Text("Die LM-Studio-Quelle zeigt den Mac, nicht dieses Gerät: Auf dem iPhone ist sie ohne Verbindung zum Mac nicht erreichbar, das ist normal.")
                .font(.system(size: 12.5)).foregroundStyle(t.text3).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func zeile(_ t: Thema, name: String, fuer: String, ergebnis: Ergebnis?) -> some View {
        HStack(spacing: 10) {
            Punkt(farbe: ergebnis.map { $0.ok ? t.ok : t.schlecht } ?? t.text3, groesse: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 14.5, weight: .medium)).foregroundStyle(t.text)
                Text(fuer).font(.system(size: 12)).foregroundStyle(t.text3)
            }
            Spacer(minLength: 8)
            if let e = ergebnis {
                Text([e.ms.map { "\($0) ms" }, e.detail].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 12.5)).monospacedDigit().foregroundStyle(e.ok ? t.text2 : t.schlecht)
                    .multilineTextAlignment(.trailing)
            } else {
                Text("…").font(.system(size: 12.5)).foregroundStyle(t.text3)
            }
        }
    }
}

// MARK: - Briefings

private struct IOSBriefings: View {
    @Environment(\.colorScheme) private var schema
    @ObservedObject var stand: BriefingStand

    var body: some View {
        let t = Thema.fuer(schema)
        IOSSeite("Briefings") {
            if let f = stand.fehler, stand.liste.isEmpty {
                IOSKarte {
                    HStack(spacing: 10) {
                        Punkt(farbe: t.schlecht, groesse: 9)
                        Text(f).font(.system(size: 15)).foregroundStyle(t.text)
                        Spacer(minLength: 0)
                    }
                }
                IOSKnopf(titel: "Erneut laden", symbol: "arrow.clockwise") { Task { await stand.laden() } }
            } else if stand.liste.isEmpty {
                Text(stand.geladen ? "Keine Briefings vorhanden." : "Briefings werden geladen …")
                    .font(.system(size: 14)).foregroundStyle(t.text2)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(stand.liste) { b in
                            Button { stand.auswahl = b.id } label: {
                                Text(b.title).font(.system(size: 13, weight: .medium))
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .foregroundStyle(stand.aktuell?.id == b.id ? t.text : t.text2)
                                    .background(Capsule().fill(stand.aktuell?.id == b.id ? t.flaeche2 : Color.clear))
                                    .overlay(Capsule().strokeBorder(stand.aktuell?.id == b.id ? t.linieStark : t.linie, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if let b = stand.aktuell {
                    IOSKarte {
                        VStack(alignment: .leading, spacing: 10) {
                            if let h = b.headline {
                                Text(h).font(.system(size: 18, weight: .semibold)).tracking(-0.2).foregroundStyle(t.text)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            HStack(spacing: 8) {
                                if let d = b.date { Chip(text: d, farbe: t.akzent, symbol: "calendar") }
                                if let a = b.aktualisiert { Chip(text: "\(Zeit.uhr(a)) Uhr", farbe: t.text2, symbol: "clock") }
                            }
                            Trenner()
                            MarkdownText(text: b.content)
                        }
                    }
                    IOSKnopf(titel: "Aktualisieren", symbol: "arrow.clockwise") { Task { await stand.laden() } }
                }
            }
        }
    }
}
