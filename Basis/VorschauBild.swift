import SwiftUI

/// Eine Ansicht für die Kommandozeilen-Vorschau (Vorschau/Vorschau.swift): Name, Widget-Größe, fertig befüllte View.
/// Jedes Widget liefert seine Bilder über `<Name>Vorschau.bilder(live:)`.
struct VorschauBild {
    let name: String
    let groesse: Groesse
    let ansicht: AnyView

    init<V: View>(_ name: String, _ groesse: Groesse, _ ansicht: V) {
        self.name = name
        self.groesse = groesse
        self.ansicht = AnyView(ansicht)
    }
}
