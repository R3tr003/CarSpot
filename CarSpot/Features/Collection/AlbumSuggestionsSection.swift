import SwiftUI

/// In testa all'album: due file orizzontali di auto da cercare, ognuna col suo motivo
/// ("+130 PE", "Tra le più diffuse"). Immagine del catalogo a colori: così sai cosa cercare.
struct AlbumSuggestionsSection: View {
    let suggestions: CarSuggestions

    var body: some View {
        if !suggestions.isEmpty {
            VStack(alignment: .leading, spacing: CSSpace.lg) {
                row("Valgono di più", items: suggestions.valuable, easy: false)
                row("Facili da trovare", items: suggestions.easy, easy: true)
            }
            .padding(.bottom, CSSpace.sm)
        }
    }

    @ViewBuilder
    private func row(_ title: LocalizedStringKey, items: [CarSuggestion], easy: Bool) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: CSSpace.sm) {
                Text(title)
                    .font(CSFont.title(17)).foregroundStyle(CSColor.ink)
                    .accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: CSSpace.sm) {
                        ForEach(items) { item in
                            NavigationLink {
                                ModelDetailView(modelId: item.id)
                            } label: {
                                SuggestionCard(item: item, easy: easy)
                            }
                            .buttonStyle(CSPressStyle())
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            }
        }
    }
}

/// Carta piccola di un'auto consigliata: immagine, marca, nome su due righe, motivo.
private struct SuggestionCard: View {
    let item: CarSuggestion
    let easy: Bool

    private enum Metrics {
        static let width: CGFloat = 140
        static let imageHeight: CGFloat = 64
    }

    private var reason: String {
        easy ? String(localized: "Tra le più diffuse") : String(localized: "+\(item.xp) PE")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CSSpace.xxs) {
            CatalogImageView(image: item.image, bodyType: item.bodyType, tint: albumSilhouette)
                .frame(maxWidth: .infinity)
                .frame(height: Metrics.imageHeight)
                .padding(.bottom, CSSpace.xs)
            Text(item.makeName)
                .font(CSFont.caption(12).weight(.semibold).smallCaps())
                .foregroundStyle(CSColor.inkSecondary)
                .lineLimit(1)
            Text(item.name)
                .font(CSFont.caption(14).weight(.semibold))
                .foregroundStyle(CSColor.ink)
                .lineLimit(2, reservesSpace: true)
            HStack(spacing: CSSpace.xxs) {
                Circle().fill(item.rarity.color)
                    .frame(width: CSSize.statusDot, height: CSSize.statusDot)
                Text(reason)
                    .font(CSFont.micro).monospacedDigit()
                    .foregroundStyle(easy ? CSColor.inkSecondary : item.rarity.inkColor)
                    .lineLimit(1)
            }
            .padding(.top, CSSpace.xxs)
        }
        .padding(CSSpace.sm)
        .frame(width: Metrics.width, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: CSRadius.sm, style: .continuous).fill(CSColor.hero))
        .contentShape(RoundedRectangle(cornerRadius: CSRadius.sm, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.makeName + " " + item.name)
        .accessibilityValue(item.rarity.localizedName + ", " + reason)
        .accessibilityHint(Text("Apre la scheda del modello"))
    }
}
