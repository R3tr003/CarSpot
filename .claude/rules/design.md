---
paths:
  - "CarSpot/Features/**"
  - "CarSpot/DesignSystem/**"
---
# UI e design system

Regole complete e motion in `DESIGN.md`. Schermata nuova o rifatta, o revisione visiva:
prima la skill `impeccable` (Platform `ios`; `shape` per progettare, `critique`/`audit`/`polish`
per rivedere), poi il codice. Il brief di CarSpot vince sulle skill generiche: le
carte collezionabili SONO il prodotto, il vetro è quello nativo. Si cambia solo la UI richiesta.

- **Guscio:** mappa unica alla radice (`MapHost`) + pannello `.sheet` sempre presentato con
  dentro la `TabView` nativa (Liquid Glass autentico, resta quella). Tab Oggi, Garage, Mappa +
  Cattura (`role: .search`, apre `CaptureView` in `fullScreenCover`). Profilo dall'avatar
  dello `SheetHeader`.
- **Foto dell'utente vs immagini del catalogo** (decisione utente 2026-11-11, già ripetuta più
  volte): le foto scattate stanno in Cattura (cronologia), nella sezione "Il tuo scatto" del
  dettaglio carta e sulla mappa (segnaposto, "spot più raro"). Carte del Garage, album e reveal
  mostrano l'immagine scontornata del catalogo del modello.
- **Token, sempre:** colori `CSColor` (adattivi chiaro/scuro), font `CSFont` (Dynamic Type) +
  `.eyebrow()`, spaziature `CSSpace` / `CSRadius` / `CSSize.minTap` (44).
- **Superfici:** blocchi di contenuto in `Surface(.hero | .group)`, `SurfaceDivider`,
  `KPIStrip`. Liquid Glass nativo solo su controlli e sopra foto/mappa (`GlassPanel`,
  `.glassEffect`).
- **Rarità:** `Rarity.color` + `Rarity.finish` + fondo carta `Rarity.cardSurface` (pastello
  anche in scuro: la carta forza `.environment(\.colorScheme, .light)`, quindi i token dentro
  usano i valori chiari); testo/icone in colore di rarità con `Rarity.inkColor`, testo sopra
  colori di rarità con `CSColor.inkOnBright`. Il colore di rarità sta solo su carte, badge e
  dati di rarità. Accento unico `CSColor.accent` (a scelta in Impostazioni: 4 preset o qualsiasi colore dal `ColorPicker`, decisione utente 2026-11-12, reso leggibile da `AccentChoice.readable`; default rosa; `@MainActor`, osservabile); errori e avvisi `CSColor.danger`.
- **Componenti:** `SpotCardView`, `RarityBadge`, `StatBar`, `PrimaryButton`/`GhostButton`,
  `CardRevealView`; pulsanti custom con `.buttonStyle(CSPressStyle())`.
- **Motion:** tre momenti celebrativi (reveal della carta, livello superato con `LevelUpCelebration`,
  missione riscattata in `MissionRow`, quest'ultima più contenuta), altrove solo feedback;
  Reduce Motion sempre.
- **Gusto dell'utente:** fondi neutri caldi (mai blu-nero), carte colorate e dati veri. Boccia l'"AI slop": aloni colorati,
  arcobaleni, bordi neon, numeri che rotolano, card identiche in fila.
