import SwiftUI

/// Fonti dei confini dei quartieri: l'attribuzione che CC BY 4.0 e ODbL chiedono
/// (`tools/neighborhoods/SOURCES.md`). Si apre dalla "i" sulla mappa e dalle Impostazioni.
struct DataSourcesView: View {
    var body: some View {
        List {
            Section {
                Text("Elaborazione CarSpot su dati ISTAT (Basi territoriali 2021) e © OpenStreetMap contributors. Alcuni confini sono stimati.")
                    .foregroundStyle(CSColor.ink)
                Link("Licenza ISTAT: CC BY 4.0",
                     destination: URL(string: "https://creativecommons.org/licenses/by/4.0/deed.it")!)
                Link("© OpenStreetMap contributors (ODbL)",
                     destination: URL(string: "https://www.openstreetmap.org/copyright")!)
            } header: {
                Text("Confini dei quartieri")
            }
        }
        .scrollContentBackground(.hidden)
        .background(CSColor.base)
        .navigationTitle("Fonti dei dati")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack { DataSourcesView() }
}
