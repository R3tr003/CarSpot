import SwiftUI

/// Aspetto scelto in Impostazioni, applicato alla radice (`CarSpotApp`).
/// Default `.dark`: l'app nasce scura, il chiaro è un'alternativa da scegliere.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    /// Chiave di `@AppStorage`.
    static let storageKey = "appearance"

    var id: Self { self }

    /// `nil` = segue iPhone.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    /// Schema e tinta su tutte le finestre e su ogni controller presentato (pannello, Impostazioni):
    /// uno sheet che ha già uno schema suo non segue quello della finestra, e senza questo restava
    /// chiaro dopo il passaggio a Scuro. Arriva anche ai controlli UIKit (avvisi, tab bar).
    @MainActor func applyToWindows() {
        let style: UIUserInterfaceStyle = switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
        let tint = UIColor(CSColor.accent)
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                window.overrideUserInterfaceStyle = style
                window.tintColor = tint
                var presented = window.rootViewController?.presentedViewController
                while let controller = presented {
                    controller.overrideUserInterfaceStyle = style
                    presented = controller.presentedViewController
                }
            }
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .system: "Sistema"
        case .light: "Chiaro"
        case .dark: "Scuro"
        }
    }
}
