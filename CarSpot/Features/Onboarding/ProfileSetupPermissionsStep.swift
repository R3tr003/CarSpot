import SwiftUI

/// Una domanda per pagina: fotocamera, posizione, Community, statistiche. I pulsanti stanno
/// nella barra di `ProfileSetupFlow`.
struct ProfileSetupPermissionsStep: View {
    var step: SetupStep

    var body: some View {
        switch step {
        case .camera:
            page("camera.fill", title: "Fotocamera",
                 subtitle: "Per fotografare le auto e trasformarle in carte. Volti e targhe vengono sfocati sul telefono, prima di qualsiasi invio.")
        case .location:
            page("location.fill", title: "Posizione",
                 subtitle: "Per assegnare l'avvistamento al quartiere giusto. La posizione esatta non viene mai mostrata.")
        case .community:
            page("person.2.fill", title: "Mostri i tuoi spot nella Community?",
                 subtitle: "Gli altri vedono le auto che catturi da ora in poi, in un punto approssimato a circa \(Int(CommunityCell.sizeMeters)) m. Il punto esatto resta sul tuo iPhone. Spegnendo, togliamo quelli già condivisi.")
        default:
            page("chart.bar.fill", title: "Ci aiuti a migliorare CarSpot?",
                 subtitle: "Raccogliamo statistiche anonime d'uso: quali schermate usi e quante carte raccogli per rarità. Puoi cambiare idea quando vuoi in Profilo.")
        }
    }

    private func page(_ icon: String, title: LocalizedStringKey, subtitle: LocalizedStringKey) -> some View {
        ProfileSetupPage(title: title, subtitle: subtitle) {
            Image(systemName: icon)
                .font(CSFont.display(64))
                .foregroundStyle(CSColor.accent)
                .accessibilityHidden(true)
        }
    }
}
