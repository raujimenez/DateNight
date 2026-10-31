import SwiftUI
import MapKit
import UIKit
import DateNightCore

enum StopFocus: String, CaseIterable, Identifiable {
    case dinner = "Dinner Pin"
    case event = "Event Pin"

    var id: String { rawValue }
}

enum MapVisualStyle: String, CaseIterable, Identifiable {
    case satellite = "Satellite"
    case standard = "Map"

    var id: String { rawValue }
}

/// Identifiable wrapper so we can present `MKLookAroundViewController` reliably in `.fullScreenCover`.
private struct PresentedLookAround: Identifiable {
    let id = UUID()
    let scene: MKLookAroundScene
}

/// Native UIKit wrapper for `MKLookAroundViewController` (avoids SwiftUI `.lookAroundViewer`
/// silent-failure quirks when presented from inside a sheet).
private struct LookAroundSheetController: UIViewControllerRepresentable {
    let scene: MKLookAroundScene
    let onDismiss: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onDismiss: onDismiss)
    }
