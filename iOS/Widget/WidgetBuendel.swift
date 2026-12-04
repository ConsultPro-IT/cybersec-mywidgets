import WidgetKit
import SwiftUI

// Einstiegspunkt der Widget-Erweiterung auf iPhone und iPad. Die Liste der Widgets steht in tools/xcodeprojekt.py (WIDGETS)
// und wird von dort in diese Datei geschrieben, damit Projekt und Bündel nicht auseinanderlaufen.

@main
struct MeineWidgetsIOSBuendel: WidgetBundle {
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
