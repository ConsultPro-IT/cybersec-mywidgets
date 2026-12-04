import SwiftUI
import AppKit

// Fenster der Host-App. Drei Reiter: Start (Kalender-Freigabe, Hinweise zum Hinzufügen), Datenquellen (Prüfung aller Quellen
// der Widgets) und Briefings (voller Text, dorthin führt ein Klick auf das Morgenbriefing-Widget).

enum Reiter: String, CaseIterable, Identifiable {
    case start, quellen, briefing
    var id: String { rawValue }

    var titel: String {
        switch self {
        case .start: return "Start"
        case .quellen: return "Datenquellen"
        case .briefing: return "Briefings"
        }
    }

    var symbol: String {
        switch self {
        case .start: return "square.grid.2x2"
        case .quellen: return "antenna.radiowaves.left.and.right"
        case .briefing: return "newspaper"
        }
    }
}

final class Navigation: ObservableObject {
    @Published var reiter: Reiter = .start
}

/// Stand der Quellenprüfung
@MainActor
final class QuellenStand: ObservableObject {
    @Published var ergebnisse: [String: Ergebnis] = [:]
    @Published var messreihen: Ergebnis? = nil
    @Published var laeuft = false
    @Published var geprueft: Date? = nil

    func pruefen() async {
        guard !laeuft else { return }
        laeuft = true
        defer { laeuft = false; geprueft = Date() }
        messreihen = Quellen.messreihen()
        await withTaskGroup(of: (String, Ergebnis).self) { gruppe in
            for q in Quellen.alle { gruppe.addTask { (q.id, await Quellen.pruefen(q)) } }
            for await (id, e) in gruppe { ergebnisse[id] = e }
        }
    }
}

@MainActor
final class BriefingStand: ObservableObject {
    @Published var liste: [Briefing] = []
    @Published var auswahl: String? = nil
    @Published var fehler: String? = nil
    @Published var geladen = false

    var aktuell: Briefing? { liste.first { $0.id == auswahl } ?? liste.first }

    func laden() async {
        do {
            liste = try await BriefingQuelle.holen()
            fehler = nil
            if auswahl == nil || !liste.contains(where: { $0.id == auswahl }) { auswahl = liste.first?.id }
        } catch {
            fehler = "Briefings nicht erreichbar"
        }
        geladen = true
    }
}

// MARK: - Fenster

struct Hauptfenster: View {
    @Environment(\.colorScheme) private var schema
    @ObservedObject var nav: Navigation
    @ObservedObject var recht: KalenderRecht
    @ObservedObject var quellen: QuellenStand
    @ObservedObject var briefings: BriefingStand
    /// `false` für das Einzelbild des Selbsttests (ImageRenderer zeichnet keine ScrollView)
    var scrollen = true

    var body: some View {
        let t = Thema.fuer(schema)
        VStack(spacing: 0) {
            kopf(t)
            if scrollen {
                ScrollView { inhalt.padding(.horizontal, 28).padding(.bottom, 28) }
            } else {
                inhalt.padding(.horizontal, 28).padding(.bottom, 28)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            ZStack {
                t.hintergrund
                RadialGradient(colors: [t.glow1, .clear], center: .topLeading, startRadius: 0, endRadius: 520)
                RadialGradient(colors: [t.glow2, .clear], center: .bottomTrailing, startRadius: 0, endRadius: 480)
            }.ignoresSafeArea()
        )
    }

    private func kopf(_ t: Thema) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "square.grid.2x2.fill").font(.system(size: 20, weight: .semibold)).foregroundStyle(t.akzent)
                Text("Meine Widgets").font(.system(size: 22, weight: .semibold)).tracking(-0.4).foregroundStyle(t.text)
                Spacer()
            }
            HStack(spacing: 6) {
                ForEach(Reiter.allCases) { r in
                    Button { nav.reiter = r } label: {
                        HStack(spacing: 6) {
                            Image(systemName: r.symbol).font(.system(size: 12, weight: .medium))
                            Text(r.titel).font(.system(size: 13, weight: .medium))
                        }
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .foregroundStyle(nav.reiter == r ? t.text : t.text2)
                        .background(Capsule().fill(nav.reiter == r ? t.flaeche2 : Color.clear))
                        .overlay(Capsule().strokeBorder(nav.reiter == r ? t.linieStark : t.linie, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
        }
        .padding(.top, 44).padding(.horizontal, 28).padding(.bottom, 18)
    }

    @ViewBuilder
    private var inhalt: some View {
        switch nav.reiter {
        case .start: StartAnsicht(recht: recht)
        case .quellen: QuellenAnsicht(stand: quellen)
        case .briefing: BriefingAnsicht(stand: briefings)
        }
    }
}

// MARK: - Bausteine des Fensters

private struct FensterKarte<Inhalt: View>: View {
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
            .shadow(color: t.schatten, radius: 12, y: 6)
    }
}

private struct Knopf: View {
    @Environment(\.colorScheme) private var schema
    let titel: String
    var symbol: String? = nil
    let aktion: () -> Void

    var body: some View {
        let t = Thema.fuer(schema)
        Button(action: aktion) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)) }
                Text(titel).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(t.dunkel ? Color(hex: 0x0e1321) : Color.white)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(Capsule().fill(t.akzent))
        }
        .buttonStyle(.plain)
    }
}

private struct Ueberschrift: View {
    @Environment(\.colorScheme) private var schema
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(1.1)
            .foregroundStyle(Thema.fuer(schema).text3).padding(.horizontal, 2)
    }
}

// MARK: - Start

private struct StartAnsicht: View {
    @Environment(\.colorScheme) private var schema
    @ObservedObject var recht: KalenderRecht

    private static let widgets: [(String, String, String)] = [
        ("Heute", "calendar.day.timeline.left", "Datum, Wetter und die nächsten Termine auf einen Blick"),
        ("Kalender", "calendar", "Termine heute und morgen, in der großen Fassung der ganze Monat"),
        ("Wetter", "cloud.sun.fill", "Aktuell, Stundenverlauf, Vorhersage und Warnungen des DWD"),
        ("Lage-Ampel", "shield.lefthalf.filled", "Gesamtlage des Netzes mit den dringendsten Punkten"),
        ("Infrastruktur-Puls", "waveform.path.ecg", "Rechner erreichbar, Alarme, Spark-GPU und Abstand zur Drosselgrenze"),
        ("Netz und Internet", "network", "Download, Upload, Ping, Geräte und unbekannte Geräte"),
        ("KI-Werkstatt", "cpu", "Geladene Modelle, Spark-vLLM und die letzte Messreihe"),
        ("Morgenbriefing", "newspaper.fill", "Die Briefings von 07:00 als Kurztext"),
    ]

    var body: some View {
        let t = Thema.fuer(schema)
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Ueberschrift(text: "Kalender-Freigabe")
                FensterKarte {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            Punkt(farbe: recht.erlaubt ? t.ok : (recht.status == .notDetermined ? t.hinweis : t.warn), groesse: 9)
                            Text("Zugriff auf den Kalender: \(recht.text)").font(.system(size: 14, weight: .medium)).foregroundStyle(t.text)
                            Spacer()
                        }
                        if recht.erlaubt {
                            Text(recht.termine.map { "Gelesen: \($0) Termine in den nächsten 7 Tagen." } ?? "Termine werden gelesen …")
                                .font(.system(size: 13)).foregroundStyle(t.text2)
                        } else if recht.status == .denied || recht.status == .restricted {
                            Text("Der Zugriff wurde abgelehnt. In den Systemeinstellungen unter „Datenschutz & Sicherheit“ → „Kalender“ lässt er sich für „Meine Widgets“ einschalten.")
                                .font(.system(size: 13)).foregroundStyle(t.text2).fixedSize(horizontal: false, vertical: true)
                            Knopf(titel: "Systemeinstellungen öffnen", symbol: "gearshape") {
                                if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(u) }
                            }
                        } else {
                            Text("Damit das Kalender-Widget Termine zeigt, braucht die App einmal die Erlaubnis. Das Widget selbst kann nicht fragen.")
                                .font(.system(size: 13)).foregroundStyle(t.text2).fixedSize(horizontal: false, vertical: true)
                            Knopf(titel: "Kalender-Zugriff erlauben", symbol: "calendar.badge.checkmark") { Task { await recht.anfragen() } }
                        }
                        if let f = recht.fehler { Text(f).font(.system(size: 12)).foregroundStyle(t.warn) }
                        Trenner()
                        Text("Hinweis: Diese Freigabe gilt für die App. Ob das Widget die Termine auch sieht, zeigt das Kalender-Widget selbst (ohne Termine steht dort „Kalender-Zugriff fehlt“). Nach jedem neuen Bau der App kann macOS die Freigabe neu verlangen, weil die App nur ad hoc signiert ist.")
                            .font(.system(size: 12)).foregroundStyle(t.text3).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if recht.erlaubt && !recht.kalender.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Ueberschrift(text: "Kalender im Widget")
                    FensterKarte {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(recht.kalender.enumerated()), id: \.element.id) { i, k in
                                if i > 0 { Trenner() }
                                HStack(spacing: 10) {
                                    Punkt(farbe: k.ausgeblendet ? t.text3 : t.ok, groesse: 8)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(k.name).font(.system(size: 13.5, weight: .medium))
                                            .foregroundStyle(k.ausgeblendet ? t.text3 : t.text)
                                            .strikethrough(k.ausgeblendet, color: t.text3)
                                        Text(k.konto).font(.system(size: 11.5)).foregroundStyle(t.text3)
                                    }
                                    Spacer()
                                    Chip(text: k.typ, farbe: t.text2)
                                    Text(k.ausgeblendet ? "ausgeblendet" : "angezeigt")
                                        .font(.system(size: 12)).foregroundStyle(k.ausgeblendet ? t.text3 : t.ok)
                                        .frame(width: 84, alignment: .trailing)
                                }
                            }
                            Trenner()
                            Text("Ausblenden: KALENDER_AUSSCHLUSS in konfiguration.local (Name, Konto/Name oder typ:abo), danach neu bauen und installieren. Identische Termine aus mehreren Kalendern erscheinen nur einmal.")
                                .font(.system(size: 12)).foregroundStyle(t.text3).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Ueberschrift(text: "Widgets hinzufügen")
                FensterKarte {
                    Text("Rechtsklick auf den Schreibtisch → „Widgets bearbeiten …“ → links „Meine Widgets“ wählen → Widget auf den Schreibtisch ziehen. Jedes Widget gibt es in mehreren Größen.")
                        .font(.system(size: 13)).foregroundStyle(t.text2).fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Ueberschrift(text: "Die acht Widgets")
                FensterKarte {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(Self.widgets.enumerated()), id: \.offset) { i, w in
                            if i > 0 { Trenner() }
                            HStack(spacing: 12) {
                                Image(systemName: w.1).font(.system(size: 15, weight: .medium)).foregroundStyle(t.akzent).frame(width: 24)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(w.0).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(t.text)
                                    Text(w.2).font(.system(size: 12)).foregroundStyle(t.text2)
                                }
                                Spacer()
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Datenquellen

private struct QuellenAnsicht: View {
    @Environment(\.colorScheme) private var schema
    @ObservedObject var stand: QuellenStand

    var body: some View {
        let t = Thema.fuer(schema)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Ueberschrift(text: "Erreichbarkeit der Quellen")
                Spacer()
                if let g = stand.geprueft { Text("geprüft \(Zeit.uhr(g))").font(.system(size: 12)).foregroundStyle(t.text3) }
                Knopf(titel: stand.laeuft ? "Prüfe …" : "Erneut prüfen", symbol: "arrow.clockwise") { Task { await stand.pruefen() } }
            }
            FensterKarte {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Array(Quellen.alle.enumerated()), id: \.element.id) { i, q in
                        if i > 0 { Trenner() }
                        zeile(t, name: q.name, fuer: q.fuer, ergebnis: stand.ergebnisse[q.id])
                    }
                    Trenner()
                    zeile(t, name: "Messreihen des Harness", fuer: "KI-Werkstatt", ergebnis: stand.messreihen)
                }
            }
            Text("Die App prüft ohne Sandbox. Dass eine Quelle hier antwortet, heißt nicht zwingend, dass auch die Widget-Erweiterung sie erreicht: Sie läuft in einer Sandbox und braucht die Freigabe „Lokales Netzwerk“ (macOS fragt beim ersten Abruf). Zeigt ein Widget „Offline“, obwohl hier alles grün ist, liegt es daran.")
                .font(.system(size: 12)).foregroundStyle(t.text3).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func zeile(_ t: Thema, name: String, fuer: String, ergebnis: Ergebnis?) -> some View {
        HStack(spacing: 10) {
            Punkt(farbe: ergebnis.map { $0.ok ? t.ok : t.schlecht } ?? t.text3, groesse: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 13.5, weight: .medium)).foregroundStyle(t.text)
                Text(fuer).font(.system(size: 11.5)).foregroundStyle(t.text3)
            }
            Spacer()
            if let e = ergebnis {
                Text([e.ms.map { "\($0) ms" }, e.detail].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 12.5)).monospacedDigit().foregroundStyle(e.ok ? t.text2 : t.schlecht)
            } else {
                Text("…").font(.system(size: 12.5)).foregroundStyle(t.text3)
            }
        }
    }
}

// MARK: - Briefings

private struct BriefingAnsicht: View {
    @Environment(\.colorScheme) private var schema
    @ObservedObject var stand: BriefingStand

    var body: some View {
        let t = Thema.fuer(schema)
        VStack(alignment: .leading, spacing: 14) {
            if let f = stand.fehler, stand.liste.isEmpty {
                FensterKarte {
                    HStack(spacing: 10) {
                        Punkt(farbe: t.schlecht, groesse: 9)
                        Text(f).font(.system(size: 14)).foregroundStyle(t.text)
                        Spacer()
                        Knopf(titel: "Erneut laden", symbol: "arrow.clockwise") { Task { await stand.laden() } }
                    }
                }
            } else if stand.liste.isEmpty {
                Text(stand.geladen ? "Keine Briefings vorhanden." : "Briefings werden geladen …")
                    .font(.system(size: 13)).foregroundStyle(t.text2)
            } else {
                HStack(spacing: 6) {
                    ForEach(stand.liste) { b in
                        Button { stand.auswahl = b.id } label: {
                            Text(b.title).font(.system(size: 12.5, weight: .medium))
                                .padding(.horizontal, 11).padding(.vertical, 5)
                                .foregroundStyle(stand.aktuell?.id == b.id ? t.text : t.text2)
                                .background(Capsule().fill(stand.aktuell?.id == b.id ? t.flaeche2 : Color.clear))
                                .overlay(Capsule().strokeBorder(stand.aktuell?.id == b.id ? t.linieStark : t.linie, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    Knopf(titel: "Aktualisieren", symbol: "arrow.clockwise") { Task { await stand.laden() } }
                }
                if let b = stand.aktuell {
                    FensterKarte {
                        VStack(alignment: .leading, spacing: 10) {
                            if let h = b.headline {
                                Text(h).font(.system(size: 17, weight: .semibold)).tracking(-0.2).foregroundStyle(t.text)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            HStack(spacing: 8) {
                                if let d = b.date { Chip(text: d, farbe: t.akzent, symbol: "calendar") }
                                if let a = b.aktualisiert { Chip(text: "aktualisiert \(Zeit.uhr(a)) Uhr", farbe: t.text2, symbol: "clock") }
                            }
                            Trenner()
                            MarkdownText(text: b.content)
                        }
                    }
                }
            }
        }
    }
}

/// Kleiner Markdown-Leser für die Briefings: Überschriften, Aufzählungen, Absätze, Fett und Links im Fließtext
struct MarkdownText: View {
    @Environment(\.colorScheme) private var schema
    let text: String

    enum Block {
        case h1(String), h2(String), h3(String), punkt(String), absatz(String), linie
    }

    static func zerlegen(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var absatz: [String] = []
        func abschliessen() {
            if !absatz.isEmpty { blocks.append(.absatz(absatz.joined(separator: " "))); absatz = [] }
        }
        for roh in text.components(separatedBy: "\n") {
            let z = roh.trimmingCharacters(in: .whitespaces)
            if z.isEmpty { abschliessen(); continue }
            if z.hasPrefix("### ") { abschliessen(); blocks.append(.h3(String(z.dropFirst(4)))) }
            else if z.hasPrefix("## ") { abschliessen(); blocks.append(.h2(String(z.dropFirst(3)))) }
            else if z.hasPrefix("# ") { abschliessen(); blocks.append(.h1(String(z.dropFirst(2)))) }
            else if z == "---" || z == "***" { abschliessen(); blocks.append(.linie) }
            else if z.hasPrefix("- ") || z.hasPrefix("* ") || z.hasPrefix("• ") { abschliessen(); blocks.append(.punkt(String(z.dropFirst(2)))) }
            else { absatz.append(z) }
        }
        abschliessen()
        return blocks
    }

    private func inline(_ s: String) -> Text {
        let opt = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        if let a = try? AttributedString(markdown: s, options: opt) { return Text(a) }
        return Text(s)
    }

    var body: some View {
        let t = Thema.fuer(schema)
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(Self.zerlegen(text).enumerated()), id: \.offset) { _, b in
                switch b {
                case .h1(let s): inline(s).font(.system(size: 18, weight: .semibold)).foregroundStyle(t.text).padding(.top, 4)
                case .h2(let s): inline(s).font(.system(size: 16, weight: .semibold)).foregroundStyle(t.text).padding(.top, 4)
                case .h3(let s): inline(s).font(.system(size: 14, weight: .semibold)).foregroundStyle(t.akzent2).padding(.top, 6)
                case .absatz(let s): inline(s).font(.system(size: 13.5)).foregroundStyle(t.text2).lineSpacing(3)
                case .punkt(let s):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(t.text3)
                        inline(s).foregroundStyle(t.text2).lineSpacing(3)
                    }
                    .font(.system(size: 13.5))
                case .linie: Trenner()
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }
}
