import SwiftUI
import AppKit

// Erzeugt das App-Icon (1024 × 1024 PNG): dunkle Kachel mit drei Widget-Kacheln (Sonne, Messring, Verlaufslinie).
// Das Icon steht in der Widget-Galerie links neben dem Namen der App.
// Aufruf: build/symbol <Ausgabe.png>

private struct Kachel<Inhalt: View>: View {
    let breite: CGFloat
    let hoehe: CGFloat
    let inhalt: Inhalt
    init(_ breite: CGFloat, _ hoehe: CGFloat, @ViewBuilder _ inhalt: () -> Inhalt) {
        self.breite = breite; self.hoehe = hoehe; self.inhalt = inhalt()
    }

    var body: some View {
        let form = RoundedRectangle(cornerRadius: 58, style: .continuous)
        ZStack {
            form.fill(LinearGradient(colors: [Color.white.opacity(0.13), Color.white.opacity(0.05)], startPoint: .top, endPoint: .bottom))
            form.strokeBorder(Color.white.opacity(0.18), lineWidth: 3)
            inhalt
        }
        .frame(width: breite, height: hoehe)
        .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
    }
}

/// Die drei Widget-Kacheln (Sonne, Messring, Verlaufslinie) als eigene Ansicht, für das Mac-Icon und das iOS-Icon
private struct SymbolKacheln: View {
    var body: some View {
        let akzent = Color(hex: 0x8b9cff), tuerkis = Color(hex: 0x5eead4), gelb = Color(hex: 0xfbbf24), gruen = Color(hex: 0x34d399)
        VStack(spacing: 28) {
            HStack(spacing: 28) {
                // Wetter: Sonne mit Strahlen hinter einer Wolke
                Kachel(296, 296) {
                    ZStack {
                        ForEach(0..<8, id: \.self) { i in
                            Capsule().fill(gelb).frame(width: 12, height: 34).offset(y: -70).rotationEffect(.degrees(Double(i) * 45))
                        }
                        .offset(x: -22, y: -18)
                        Circle().fill(gelb).frame(width: 82, height: 82).offset(x: -22, y: -18)
                        Capsule().fill(Color.white.opacity(0.92)).frame(width: 150, height: 66).offset(x: 20, y: 44)
                        Circle().fill(Color.white.opacity(0.92)).frame(width: 78, height: 78).offset(x: 6, y: 22)
                    }
                }
                // Lage: Ring wie eine Anzeige
                Kachel(296, 296) {
                    ZStack {
                        Ring(anteil: 0.86, farbe: gruen, linie: 26).frame(width: 188, height: 188)
                        Image(systemName: "checkmark").font(.system(size: 78, weight: .bold)).foregroundStyle(gruen)
                    }
                }
            }
            // Messwerte: Verlaufslinie mit Punkt
            Kachel(620, 236) {
                ZStack(alignment: .topLeading) {
                    Verlauf(werte: [3, 5, 4, 6, 5, 8, 7, 9, 8, 11, 10, 13], farbe: tuerkis, markiereLetzten: true)
                        .frame(width: 520, height: 130)
                        .scaleEffect(1.0)
                        .offset(x: 50, y: 70)
                    HStack(spacing: 10) {
                        Capsule().fill(akzent).frame(width: 46, height: 14)
                        Capsule().fill(Color.white.opacity(0.28)).frame(width: 90, height: 14)
                    }
                    .offset(x: 50, y: 34)
                }
                .frame(width: 620, height: 236, alignment: .topLeading)
            }
        }
    }
}

struct SymbolBild: View {
    var body: some View {
        let akzent = Color(hex: 0x8b9cff), tuerkis = Color(hex: 0x5eead4), gelb = Color(hex: 0xfbbf24), gruen = Color(hex: 0x34d399)
        ZStack {
            // Kachel im macOS-Stil: 824 pt in einem 1024-pt-Feld, Rand für den Schatten
            RoundedRectangle(cornerRadius: 186, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x1b2347), Color(hex: 0x080b17)], startPoint: .top, endPoint: .bottom))
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.45), radius: 18, y: 12)
            RadialGradient(colors: [akzent.opacity(0.24), .clear], center: .topLeading, startRadius: 0, endRadius: 620)
                .frame(width: 824, height: 824)
                .clipShape(RoundedRectangle(cornerRadius: 186, style: .continuous))

            SymbolKacheln()
        }
        .frame(width: 1024, height: 1024)
        .environment(\.colorScheme, .dark)
    }
}


/// iOS-Icon: volles Quadrat ohne Rundung, Rand und Schatten (iOS rundet selbst), ohne Transparenz
struct SymbolBildIOS: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x1b2347), Color(hex: 0x080b17)], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Color(hex: 0x8b9cff).opacity(0.24), .clear], center: .topLeading, startRadius: 0, endRadius: 760)
            SymbolKacheln().scaleEffect(1.2)
        }
        .frame(width: 1024, height: 1024)
        .environment(\.colorScheme, .dark)
    }
}

@main
struct SymbolTool {
    @MainActor
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count >= 2 else { print("Aufruf: symbol <Ausgabe.png>"); exit(2) }
        let renderer = args.contains("--ios") ? ImageRenderer(content: AnyView(SymbolBildIOS())) : ImageRenderer(content: AnyView(SymbolBild()))
        renderer.scale = 1
        renderer.isOpaque = args.contains("--ios")   // iOS-Icons dürfen keine Transparenz haben
        guard let bild = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: bild).representation(using: .png, properties: [:]) else {
            print("Rendern fehlgeschlagen"); exit(1)
        }
        try png.write(to: URL(fileURLWithPath: args[1]))
        print("geschrieben: \(args[1]) (\(bild.width) × \(bild.height))")
    }
}
