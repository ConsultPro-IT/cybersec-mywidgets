import SwiftUI
import AppKit

// Kommandozeilen-Vorschau: rendert die Widget-Ansichten in allen Größen, die ein Widget liefert, und zwei Farbschemata als PNG.
// Aufruf: build/vorschau <Ausgabeordner> [beispiel|live] [Widget …]
//   beispiel (Standard): erfundene Beispieldaten der Widgets
//   live:                echte Daten aus dem Heimnetz (die Bilder enthalten dann Persönliches, nie weitergeben)
//   Widget:              Kurzname zum Eingrenzen, zum Beispiel  wetter  oder  kalender heute

typealias BilderQuelle = (Bool) async -> [VorschauBild]

@main
struct Vorschau {
    static let widgets: [(name: String, bilder: BilderQuelle)] = [
        ("heute", { await HeuteVorschau.bilder(live: $0) }),
        ("kalender", { await KalenderVorschau.bilder(live: $0) }),
        ("wetter", { await WetterVorschau.bilder(live: $0) }),
        ("lage", { await LageAmpelVorschau.bilder(live: $0) }),
        ("puls", { await InfrastrukturPulsVorschau.bilder(live: $0) }),
        ("netz", { await NetzInternetVorschau.bilder(live: $0) }),
        ("werkstatt", { await KiWerkstattVorschau.bilder(live: $0) }),
        ("briefing", { await MorgenbriefingVorschau.bilder(live: $0) }),
    ]

    @MainActor
    static func main() async throws {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let ersteres = args.first else {
            print("Aufruf: vorschau <Ausgabeordner> [beispiel|live] [heute kalender wetter lage puls netz werkstatt briefing]")
            exit(2)
        }
        let ordner = URL(fileURLWithPath: ersteres, isDirectory: true)
        var rest = Array(args.dropFirst())
        var live = false
        if let m = rest.first, m == "beispiel" || m == "live" { live = (m == "live"); rest.removeFirst() }
        let auswahl = rest
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)

        var anzahl = 0
        for (name, bilder) in widgets where auswahl.isEmpty || auswahl.contains(name) {
            let liste = await bilder(live)
            for bild in liste {
                for (schemaName, schema) in [("dunkel", ColorScheme.dark), ("hell", ColorScheme.light)] {
                    let masse = bild.groesse.punkte
                    let ansicht = bild.ansicht
                        .environment(\.colorScheme, schema)
                        .frame(width: masse.width, height: masse.height)
                        .background(WidgetFlaeche().environment(\.colorScheme, schema))
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    let renderer = ImageRenderer(content: ansicht)
                    renderer.scale = 2
                    guard let cg = renderer.cgImage,
                          let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else {
                        print("Rendern fehlgeschlagen: \(name)-\(bild.name)-\(schemaName)")
                        continue
                    }
                    let datei = ordner.appendingPathComponent("\(name)-\(bild.name)-\(schemaName).png")
                    try png.write(to: datei)
                    anzahl += 1
                    print("geschrieben: \(datei.lastPathComponent)")
                }
            }
        }
        print("\(anzahl) Bilder in \(ordner.path)")
    }
}
