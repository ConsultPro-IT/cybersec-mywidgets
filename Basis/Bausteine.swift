import SwiftUI

// Gemeinsame Bausteine der Widgets und der App: Größen, Hintergrund, Kopfzeile, Chip, Punkt, Balken, Ring, Verlaufslinie.
// Ohne WidgetKit, damit die Kommandozeilen-Vorschau dieselben Views zeichnet wie das Widget.

/// Größe eines Widgets, wie die Ansichten sie unterscheiden
enum Groesse: String, CaseIterable {
    case klein, mittel, gross, extraGross

    /// Maße in Punkten, wie macOS Sonoma sie auf einem üblichen Bildschirm vergibt (für die Vorschau)
    var punkte: CGSize {
        switch self {
        case .klein: return CGSize(width: 155, height: 155)
        case .mittel: return CGSize(width: 329, height: 155)
        case .gross: return CGSize(width: 329, height: 345)
        case .extraGross: return CGSize(width: 690, height: 345)
        }
    }
}

/// Ein ruhiger Ein/Aus-Zustand für eine einzelne Ansicht (Aufklappen, Hover). Die Command Line Tools haben das
/// SwiftUI-Makro-Plugin für `@State` nicht, deshalb ein kleines Beobachtungsobjekt mit `@StateObject`.
final class Schalter: ObservableObject {
    @Published var an: Bool
    init(_ anfang: Bool = false) { an = anfang }
}

// MARK: - Hintergrund und Kopfzeile

/// Grundfläche eines Widgets: Farbe der Reihe, zarter Schein oben links und (optional) in Stufenfarbe unten rechts
struct WidgetFlaeche: View {
    @Environment(\.colorScheme) private var schema
    var toenung: Color? = nil

    var body: some View {
        let t = Thema.fuer(schema)
        ZStack {
            t.widgetFlaeche
            RadialGradient(colors: [t.glow1, .clear], center: .topLeading, startRadius: 0, endRadius: 280)
            RadialGradient(colors: [(toenung ?? t.akzent2).opacity(t.dunkel ? 0.13 : 0.10), .clear],
                           center: .bottomTrailing, startRadius: 0, endRadius: 240)
        }
    }
}

/// Kopfzeile eines Widgets: Symbol, Titel in Versalien, rechts ein Zusatz (Ort, Stand …)
struct WidgetKopf: View {
    @Environment(\.colorScheme) private var schema
    let symbol: String
    let titel: String
    var zusatz: String? = nil
    var farbe: Color? = nil

    var body: some View {
        let t = Thema.fuer(schema)
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(farbe ?? t.akzent)
            Text(titel.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.0)
                .foregroundStyle(t.text3)
                .lineLimit(1)
            Spacer(minLength: 6)
            if let zusatz {
                Text(zusatz).font(.system(size: 10.5)).foregroundStyle(t.text3).lineLimit(1)
            }
        }
    }
}

/// Kleine Marke „Offline · vor 12 Min.“, wenn nur der letzte gemerkte Stand gezeigt wird
struct OfflineMarke: View {
    @Environment(\.colorScheme) private var schema
    let stand: Date?

    var body: some View {
        let t = Thema.fuer(schema)
        HStack(spacing: 3) {
            Image(systemName: "wifi.slash").font(.system(size: 9, weight: .semibold))
            Text(stand.map { "Offline · \(Zeit.vor($0))" } ?? "Offline").lineLimit(1)
        }
        .font(.system(size: 9.5, weight: .medium))
        .foregroundStyle(t.warn)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Capsule().fill(t.warn.opacity(0.15)))
    }
}

/// Anzeige, wenn es noch keine Daten gibt (erster Start ohne Netz)
struct KeineDaten: View {
    @Environment(\.colorScheme) private var schema
    var symbol = "wifi.slash"
    var text = "Keine Daten"

    var body: some View {
        let t = Thema.fuer(schema)
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 22, weight: .light)).foregroundStyle(t.text3)
            Text(text).font(.system(size: 12)).foregroundStyle(t.text2).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Chip, Punkt, Trenner

struct Chip: View {
    let text: String
    let farbe: Color
    var symbol: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold)) }
            Text(text).lineLimit(1)
        }
        .font(.system(size: 10.5, weight: .medium))
        .foregroundStyle(farbe)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(Capsule().fill(farbe.opacity(0.15)))
    }
}

struct Punkt: View {
    let farbe: Color
    var groesse: CGFloat = 7

    var body: some View {
        Circle()
            .fill(farbe)
            .frame(width: groesse, height: groesse)
            .shadow(color: farbe.opacity(0.55), radius: 3)
    }
}

/// Trennlinie
struct Trenner: View {
    @Environment(\.colorScheme) private var schema
    var body: some View { Rectangle().fill(Thema.fuer(schema).linie).frame(height: 1) }
}

// MARK: - Balken, Segmente, Ring, Verlauf

struct Balken: View {
    @Environment(\.colorScheme) private var schema
    let anteil: Double
    let farbe: Color
    var hoehe: CGFloat = 5

    var body: some View {
        let t = Thema.fuer(schema)
        Capsule()
            .fill(t.linie)
            .frame(height: hoehe)
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    Capsule().fill(farbe).frame(width: max(hoehe, g.size.width * min(1, max(0, anteil))))
                }
            }
    }
}

struct Segmentleiste: View {
    let segmente: [(wert: Double, farbe: Color)]
    var hoehe: CGFloat = 7

    var body: some View {
        GeometryReader { g in
            let aktiv = segmente.filter { $0.wert > 0 }
            let summe = max(1, aktiv.reduce(0) { $0 + $1.wert })
            let luecke: CGFloat = 2.5
            let nutz = max(0, g.size.width - luecke * CGFloat(max(0, aktiv.count - 1)))
            HStack(spacing: luecke) {
                ForEach(Array(aktiv.enumerated()), id: \.offset) { _, s in
                    Capsule().fill(s.farbe).frame(width: max(4, nutz * s.wert / summe))
                }
            }
        }
        .frame(height: hoehe)
    }
}

struct Ring: View {
    @Environment(\.colorScheme) private var schema
    let anteil: Double
    let farbe: Color
    var linie: CGFloat = 8

    var body: some View {
        let t = Thema.fuer(schema)
        ZStack {
            Circle().stroke(t.linie, lineWidth: linie)
            Circle()
                .trim(from: 0, to: min(1, max(0.001, anteil)))
                .stroke(farbe, style: StrokeStyle(lineWidth: linie, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

/// Verlaufslinie mit zarter Fläche darunter; `markiereLetzten` setzt einen Punkt auf den letzten Wert
struct Verlauf: View {
    let werte: [Double]
    let farbe: Color
    var mitFlaeche = true
    var markiereLetzten = false
    var untergrenze: Double? = nil
    var obergrenze: Double? = nil

    var body: some View {
        Canvas { ctx, size in
            guard werte.count > 1 else { return }
            let lo = untergrenze ?? (werte.min() ?? 0)
            let hi = max(obergrenze ?? (werte.max() ?? 1), lo + 0.0001)
            let n = Double(werte.count - 1)
            var punkte: [CGPoint] = []
            for (i, w) in werte.enumerated() {
                let anteil = (min(max(w, lo), hi) - lo) / (hi - lo)
                punkte.append(CGPoint(x: size.width * Double(i) / n, y: size.height - 3 - anteil * (size.height - 6)))
            }
            var linie = Path()
            linie.addLines(punkte)
            if mitFlaeche {
                var flaeche = linie
                flaeche.addLine(to: CGPoint(x: size.width, y: size.height))
                flaeche.addLine(to: CGPoint(x: 0, y: size.height))
                flaeche.closeSubpath()
                ctx.fill(flaeche, with: .linearGradient(Gradient(colors: [farbe.opacity(0.28), farbe.opacity(0)]),
                                                        startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }
            ctx.stroke(linie, with: .color(farbe), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            if markiereLetzten, let l = punkte.last {
                ctx.fill(Path(ellipseIn: CGRect(x: l.x - 6, y: l.y - 6, width: 12, height: 12)), with: .color(farbe.opacity(0.22)))
                ctx.fill(Path(ellipseIn: CGRect(x: l.x - 2.8, y: l.y - 2.8, width: 5.6, height: 5.6)), with: .color(farbe))
            }
        }
    }
}
