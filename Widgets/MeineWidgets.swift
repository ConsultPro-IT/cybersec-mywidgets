import WidgetKit
import SwiftUI

// Einstiegspunkt der Widget-Erweiterung: alle Widgets in einem Bündel. Nur diese Datei enthält @main der Erweiterung,
// App und Vorschau übersetzen sie deshalb nicht mit.

@main
struct MeineWidgetsBuendel: WidgetBundle {
    var body: some Widget {
        HeuteWidget()
        KalenderWidget()
        WetterWidget()
        LageAmpelWidget()
        InfrastrukturPulsWidget()
        NetzInternetWidget()
        KiWerkstattWidget()
        MorgenbriefingWidget()
    }
}
