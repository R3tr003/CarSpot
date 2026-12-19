---
name: CarSpot
description: Car spotting come gioco di carte collezionabili — fondi neutri caldi, vetro nativo, carte pastello colorate per rarità e un accento ciano (il colore dell'icona).
colors:
  base: "#100F0E / #F3EFE7"
  panel: "#161412 / #F3EFE7"
  group: "#2A2622 / #FFFFFF"
  hero: "#37322C / #FFFFFF"
  nested: "#433D37 / #ECE6DB"
  ink: "#F6F3EF / #151311"
  ink-secondary: "#C2BCB4 / #55504A"
  ink-tertiary: "#B1AAA2 / #655F58"
  ink-inverse: "#0D0C0B / #FFFFFF"
  accent: "#12C3E8 / #0A6B80 (default Ciano; a scelta)"
  danger: "#FF8A70 / #B42318"
  success: "#3FD07F / #16773F"
  rarity-comune: "#A7B0BE"
  rarity-rara: "#3D8EFF"
  rarity-epica: "#A259FF"
  rarity-leggendaria: "#F6B91F"
  card-comune: "#E4E7EC"
  card-rara: "#CFE2FF"
  card-epica: "#E7D8FF"
  card-leggendaria: "#FFE6A1"
typography:
  display:
    fontFamily: "SF Pro"
    fontSize: "34pt (largeTitle, Dynamic Type)"
    fontWeight: 700
  title:
    fontFamily: "SF Pro"
    fontSize: "22pt (title2, Dynamic Type)"
    fontWeight: 600
  numeric:
    fontFamily: "SF Pro Rounded"
    fontSize: "variabile, stile di testo più vicino"
    fontWeight: 700
  body:
    fontFamily: "SF Pro"
    fontSize: "16pt (callout, Dynamic Type)"
    fontWeight: 400
  caption:
    fontFamily: "SF Pro"
    fontSize: "13pt (footnote, Dynamic Type)"
    fontWeight: 500
  eyebrow:
    fontFamily: "SF Pro"
    fontSize: "13pt (footnote, Dynamic Type)"
    fontWeight: 600
rounded:
  sm: "14pt"
  md: "22pt"
  card: "28pt"
  lg: "30pt"
  pill: "999pt"
spacing:
  xxs: "4pt"
  xs: "6pt"
  sm: "10pt"
  md: "16pt"
  lg: "24pt"
  xl: "36pt"
  xxl: "56pt"
components:
  button-primary:
    backgroundColor: "{colors.accent}"
    textColor: "{colors.ink-inverse}"
    typography: "{typography.title}"
    rounded: "{rounded.pill}"
    height: "52pt min"
  button-ghost:
    textColor: "{colors.ink}"
    typography: "{typography.body}"
    rounded: "{rounded.pill}"
    height: "50pt min"
  filter-chip-selected:
    textColor: "{colors.ink-inverse}"
    typography: "{typography.caption}"
    rounded: "{rounded.pill}"
    height: "44pt min"
  glass-panel:
    rounded: "{rounded.card}"
    padding: "{spacing.lg}"
  spot-card:
    backgroundColor: "{colors.card-<rarità>}"
    textColor: "#111111"
    rounded: "{rounded.card}"
    padding: "{spacing.md}"
  avatar:
    backgroundColor: "{colors.accent}"
    textColor: "{colors.ink-inverse}"
    rounded: "{rounded.pill}"
---

# Design System: CarSpot

Sorgente di verità: `CarSpot/DesignSystem/` (SwiftUI, iOS 26). Questo file la descrive;
se codice e documento divergono, vince il codice e questo file va aggiornato.

## Overview

**Creative North Star: "Carte chiare"** — carte collezionabili vere posate su un tavolo:
fondi neutri e caldi (nero caldo o avorio), le carte pastello colorate per rarità che
risaltano in entrambi i temi, un accento ciano (default, a scelta) per le azioni.

L'interfaccia è un'app da usare per strada, con una mano, spesso in fretta: gerarchie
corte, un'azione primaria per schermata, numeri grandi e arrotondati che danno il tono
"gioco". La struttura è quella di Flighty: una mappa persistente sotto, contenuti in
pannelli ancorati in basso, tab bar nativa in Liquid Glass. Il prodotto sono le carte:
tutto il resto si tiene sobrio perché le carte possano brillare.

**Key Characteristics:**
- Mai nero puro né blu-nero: in scuro il fondo è nero caldo `#100F0E`, in chiaro avorio `#F3EFE7`.
- La rarità è la spina dorsale visiva: un colore (`Rarity.color`), un fondo carta pastello (`Rarity.cardSurface`) e un materiale (`Rarity.finish`) per ogni rarità. Niente arcobaleno, niente aloni.
- Vetro solo nativo (`.glassEffect`), mai blur fatto a mano.
- Tipografia SF Pro (Rounded solo sui numeri di gioco), che scala con Dynamic Type.
- Motion fisica e breve, senza rimbalzi sulle interazioni frequenti; tre soli momenti celebrativi: il reveal di una carta (il "momento wow"), il livello superato e, più contenuta, la missione riscattata.

## Colors

Palette "Carte chiare" (scelta il 2026-11-11 al posto di "Nocturne"): fondi neutri caldi, mai
blu-nero; il colore lo portano le carte, pastello e colorate per rarità anche in scuro, e un solo
accento ciano (default). Valori scuro / chiaro. Confronto delle alternative: `design/palette/opzioni.html`.

### Primary
- **Accento** (`CSColor.accent`, default Ciano `#12C3E8` / `#0A6B80`, il ciano dell'icona reso leggibile, decisione utente 2026-12-19; in Impostazioni 4 preset o qualsiasi colore, che `AccentChoice.readable` scurisce/schiarisce fino a ≥ 4,5:1): azioni, stato attivo, progresso e premi (PE, serie, zoom attivo), avatar. È il colore del giocatore, non delle carte. Testo sopra: `inkInverse`.
- **A scelta in Impostazioni** (`AccentChoice`, 2026-11-12, Ciano dal 2026-12-19): Ciano, Rosa `#FF84AE`/`#B8125A`, Lime `#D4FF3A`/`#456B00`, Grafite `#F6F3EF`/`#151311`; Acqua `#3DD8D0`/`#006A66` non si offre più (troppo vicino a Ciano) ma resta per chi l'aveva scelto. Ognuno ≥ 4,5:1 come testo e sotto l'etichetta. Esclusi blu/viola/oro (sembrano rarità; il Ciano dell'icona è l'eccezione voluta dall'utente), rosso/corallo (errori), verde (completato). `AccentStore` è `@Observable`: leggere `CSColor.accent` in un `body` basta perché il cambio si veda subito; `AppAppearance.applyToWindows()` aggiorna anche la tinta delle finestre (avvisi, controlli UIKit). I colori UIKit già creati (segnaposto della mappa) si aggiornano solo quando si ridisegnano.
- **Velo d'accento** (`Surface(.hero, tint: CSColor.accent)`): parte da `group` + 10% (scuro) / 8% (chiaro) dell'accento; usato sul blocco livello di Oggi. Le icone delle missioni stanno su un cerchio al 16% dell'accento (o della rarità, per le missioni di rarità).
- `accentWarm` (ambra) non c'è più: i premi usano `accent`, gli errori e gli avvisi `danger`.

### Rarità (`Rarity.color`, `Rarity.cardSurface`, `Rarity.inkColor`, `Rarity.finish`) — 2026-11-11
| | `color` (riempimenti) | `cardSurface` (fondo carta) | `inkColor` scuro / chiaro | Finitura |
|---|---|---|---|---|
| Comune | `#A7B0BE` | `#E4E7EC` | `#B8C0CC` / `#4F5866` | opaca, bordo 1 pt all'80% |
| Rara | `#3D8EFF` | `#CFE2FF` | `#6FAEFF` / `#1453B8` | bordo metallico 2 pt |
| Epica | `#A259FF` | `#E7D8FF` | `#C391FF` / `#6A2BC4` | bordo foil 2 pt monocromo |
| Leggendaria | `#F6B91F` | `#FFE6A1` | `#F7C445` / `#7A4F00` | foil oro su tutta la carta + bordo |

Il riflesso speculare segue l'inclinazione ed è tinto del colore della rarità. `Rarity.gradient` esiste solo per compatibilità e vale `[color]`.

### Neutral (scuro / chiaro)
- **Fondo** (`#100F0E` / `#F3EFE7`, `CSColor.base`): nero caldo / avorio.
- **Gradini** (2026-11-12, ≥ 0,04 di luminosità OKLCH fra vicini): **pannello** (`#161412` / `#F3EFE7`, `panel`), **gruppi** (`#2A2622` / bianco, `group` = `surface`), **eroe** (`#37322C` / bianco, `hero` = `elevated`), **annidati** (`#433D37` / `#ECE6DB`, `nested`); divisori bianco 11% / nero 8%.
- **Inchiostro** (`#F6F3EF` / `#151311`, `ink`); **secondario** (`#C2BCB4` / `#55504A`); **terziario** (`#B1AAA2` / `#655F58`, ≥ 4,5:1 anche su `nested`).
- **Inchiostro inverso** (`#0D0C0B` / bianco, `inkInverse`): testo sopra `accent`. **`inkOnBright`** (`#0B0C0F`, fisso): testo sopra i colori di rarità.
- **Errori** `danger` (`#FF8A70` / `#B42318`), sempre con icona o testo (in chiaro è vicino al rosa). **Completato** `success` (`#3FD07F` / `#16773F`).
- **Hairline / specular** (bianco 11% / 35% in scuro, nero 10% / bianco 80% in chiaro).

### Named Rules
**The Rarity Owns Color Rule.** Il colore di rarità compare solo su carte, badge, pallini e testi legati a una rarità. Avatar, header e UI generica usano l'accent o i neutri: se tutto brilla, la Leggendaria non vale niente.

**The No Pure Black Rule.** Nessun `#000` né `.black` come superficie: il fondo scuro è nero caldo `#100F0E`, mai blu-nero. Ombre e scrim scuri sono ammessi.

**The Light Card Rule.** Le carte trovate sono pastello (`Rarity.cardSurface`) in entrambi i temi e forzano lo schema chiaro (`.environment(\.colorScheme, .light)`), così testo, `nested` e `inkColor` dentro la carta usano i valori chiari. Le carte ancora da trovare restano nel tema.

## Typography

**Font:** SF Pro per titoli e testo; SF Pro Rounded (`design: .rounded`, bold, cifre a larghezza fissa) solo per i numeri di gioco.

**Character:** sobrio come Flighty. Il tono da gioco lo danno i numeri e le carte, non la tipografia. Niente maiuscolo spaziato: era il segnale più evidente di interfaccia "generata" (restyle 2026-10-21).

### Hierarchy
`CSFont` mappa la size richiesta sullo stile di testo di sistema più vicino, quindi tutto scala con Dynamic Type.
- **Display** (bold, 34 → largeTitle): titoli di schermata (`SheetHeader`), hero dell'onboarding.
- **Title** (semibold, 17–22 → body/title2): titoli di card, nomi auto, pulsanti.
- **Numeric** (Rounded bold, cifre fisse): contatori, livello, PE, statistiche.
- **Body** (regular, 15–16 → subheadline/callout): testo corrente.
- **Caption** (medium, 12–13 → caption/footnote): metadati, hint, errori inline.
- **Eyebrow** (`.eyebrow()`, semibold footnote, `inkSecondary`, maiuscola solo iniziale): etichette di sezione. Il colore passato si ignora.
- **Micro** (`CSFont.micro`, medium 11 → caption2): etichette sotto i numeri. È la dimensione minima: niente testo sotto gli 11 pt.

### Named Rules
**The Eleven Point Floor Rule.** Nessun testo sotto `caption2`. Le micro-etichette usano `CSFont.micro`.

**The Fixed Frame Exception.** Solo i layout a proporzione fissa (la carta collezionabile) limitano il Dynamic Type, con `.dynamicTypeSize(...DynamicTypeSize.xLarge)`. Tutto il resto deve scorrere o andare a capo.

## Layout

Scala di spaziatura `CSSpace`: 4 · 6 · 10 · 16 · 24 · 36 · 56. Il margine standard di schermata è `lg` (24), quello interno ai pannelli `lg`, e le righe compatte `md` (16). L'album della Collezione è una sola griglia lazy a 3 colonne con gap `sm` (le foto fuori catalogo a 2 colonne, gap `md`). Le schermate dei tab sono contenuto incorporabile dentro il pannello di sistema (`.sheet` con la `TabView`): niente sfondo né NavigationStack proprio (eccetto Collezione), con padding inferiore `CSSize.tabBarClearance` (130) che lascia libera la tab bar (alta `CSSize.tabBarHeight`, 100). Ogni target tattile è ≥ 44 pt (`CSSize.minTap`).

**Testate agganciate senza fascia (2026-11-01).** Nel pannello niente bande di colore dietro una testata che resta in alto: il pannello di sistema non ha un colore ripetibile e la banda si vede. La testata agganciata è una copia senza fondo in overlay; il contenuto sotto sparisce e sfuma con `.topEdgeFade(hidden:fade:active:)`. Esempio: le marche della Collezione. Le liste lazy lunghe non animano inserimenti e rimozioni (filtri): cambiano di colpo, solo il controllo dà feedback.

## Elevation & Depth

**Superfici a gradini (2026-10-25).** I blocchi di contenuto delle tab sono `Surface` opache: fondo pannello `panel`, gruppi `group`, blocco eroe `hero`, elementi annidati `nested` (valori nella sezione Colors). In scuro più chiaro = più in alto, in chiaro bianco con ombra leggera; un filo di luce sul bordo superiore (bianco 9% eroe, 6% gruppi); ombra (nero 35%, r 24, y 10) solo sull'eroe e sulle carte. Un solo eroe per schermata; il resto in gruppi con righe e `SurfaceDivider`, statistiche in `KPIStrip` (niente riquadro per numero; etichette in alto, numeri allineati in basso anche quando un'etichetta va su due righe). Il Liquid Glass nativo resta sui controlli (tab bar, pulsanti flottanti, X, pillole dell'header) e su foto/mappa (`GlassPanel` in onboarding): è il livello di navigazione, non il contenuto. Niente aloni colorati da nessuna parte.

### Shadow Vocabulary
- **Carta** (nero neutro, nessun glow colorato): dettaglio e reveal.
- **Carta compatta** (nero 30%, r 10, y 6, nessun glow): griglia della collezione.

## Shapes

Forme continue (`style: .continuous`) ovunque. Raggi: 12 per foto e prezzo dentro la carta (concentrici: 28 − 16), 8 per riquadri dentro una `Surface`, 14 per elementi interni (mini-statistiche, banner), 22 per righe e tile, 28 per carte e pannelli, capsula per pulsanti, chip e badge.

## Components

### Buttons
- **Primary** (`PrimaryButton`): capsula a colore pieno (default accent; mai colorata per rarità prima del reveal), senza alone, testo `inkInverse`, altezza minima 52, haptic medium (disattivabile con `haptic: false` quando l'azione ha già il suo feedback).
- **Ghost** (`GhostButton`): capsula in vetro interattivo, testo `ink`. Le scelte di pari peso (es. il consenso statistiche) usano due Ghost.
- **Pressione** (`CSPressStyle`): scala 0,97 con `.spring(duration: 0.2, bounce: 0)`; con Reduce Motion solo attenuazione. Ogni pulsante custom lo usa: mai `DragGesture` per il press.

### Chips
`FilterChip`: capsula; selezionato = riempimento col colore della rarità e testo `inkInverse`, altrimenti bianco 6% e `inkSecondary`. Altezza minima 44, trait `.isSelected`, haptic `.selection`.

### Cards / Containers
`Surface(.hero | .group, padding:)`: superfici opache a gradini, raggio 20 (vedi Elevation). `GlassPanel` (vetro nativo, raggio 28) solo sopra foto/mappa.

### Status dot
`StatusDot` / `.statusDot(color)`: puntino di 7 pt (`CSSize.statusDot`) affiancato in alto a destra di un'etichetta, mai sopra il testo. Rosso `danger` = da fare/riscattare, verde `success` = novità. Niente numero dentro: il conteggio lo legge VoiceOver.

### Skeleton di caricamento (2026-11-01)
`SkeletonBlock` / `SkeletonLine` / `KPIStripSkeleton` in `Skeleton.swift`: blocchi `nested` con la forma esatta del contenuto che arriva (stesse superfici, raggi e spaziature), mai uno spinner dove il contenuto ha una forma. Pulsazione lenta legata all'orologio (opacità 0,55 ↔ 1, ciclo 2,4 s, 30 fps): tutti gli skeleton respirano insieme; ferma con Riduci movimento. Gruppo = `.skeletonLoading()` (una pulsazione, un solo "Caricamento" per VoiceOver); blocco isolato dentro un contenuto vero = `.skeletonPulse()`. Dove: album della Collezione in costruzione, immagini del catalogo in download, primo ripristino dal cloud senza dati locali (`SyncService.isRestoring`: livello, missioni, KPI, cronologia, missioni comuni), foto delle carte in download. Se il download fallisce si torna al ripiego (icona o sagoma): mai una pulsazione infinita.

### Navigation
`TabView` nativa di iOS 26 (Liquid Glass autentico, mai sostituita): Oggi, Collezione, Mappa + Cattura come `role: .search`. `SheetHeader`: titolo display + avatar (apre il Profilo) + Condividi solo se c'è un'azione.

### Spot Card (signature)
`SpotCardView`: proporzione 0,7; fondo pieno `Rarity.cardSurface` (pastello anche in scuro, schema chiaro forzato dentro la carta; ombra nera piena in scuro, leggera in chiaro); marca come eyebrow nel colore della rarità, modello su massimo 2 righe; foto come miniatura decodificata una volta (ImageIO, ~600 px); materiale per rarità (tabella Rarità), reattivo a dito/giroscopio, fermo con Reduce Motion; "×N" in alto a destra quando il modello ha più copie. In griglia (`RarityFrame` `compact`) il bordo delle rarità non opache è 1,5 pt acceso in alto che si spegne verso il basso (70% → 15%): un bordo pieno ripetuto in fila sembra neon. VoiceOver la legge come un solo elemento: "Marca Modello, anno, rarità, colore".

### Reveal della carta (Cattura)
Il momento più "rumoroso" dell'app (`CardRevealView`). La foto scattata (già anonimizzata) vola nella finestra della carta con molla senza rimbalzo; una sola vibrazione all'atterraggio, intensità per rarità; da Rara in su la carta si inclina da sola una volta per mostrare il materiale; testi con sfasamento 70 ms; nota nuova / doppione (pila di 2 carte dietro) / "Già vista qui" (stessa auto: 0 punti); "+N PE" statico e barra del livello che avanza una volta. Carta inclinabile col dito e col giroscopio. Tap = stato finale. Con Reduce Motion solo dissolvenze, vibrazione presente. Mai: retro che si gira, aloni, arcobaleno, numeri che rotolano.

### Livello superato
`LevelUpCelebration` (agganciata al pannello in `RootShellView`, presentata a tutto schermo con sfondo trasparente). Scatta quando il livello osservato sale (lo decide il server, arriva col sync o col premio locale) e una sola volta per livello: `CelebratedLevels` salva per utente il livello più alto già festeggiato, non festeggia durante il ripristino, più livelli insieme = una sola festa col livello finale. Aspetta ~1 s (prima la missione, poi il livello) e non compare sopra fotocamera, profilo o avvio. Velo `base` al 90%, una carta del livello (proporzione 0,7, bordo accent acceso in alto che si spegne in basso, numero finale grande, "Cacciatore") che entra con molla bounce 0,15; vibrazione `.success` quando si posa; un riflesso diagonale la attraversa una volta (la finitura); testi sfasati; "N PE al livello N+1" se noto; "Continua" e tocco ovunque chiudono, in ogni momento. Reduce Motion o VoiceOver: solo dissolvenza; annuncio "Livello N raggiunto". Niente sblocchi inventati: oggi il livello non sblocca niente. Prova: launch argument `-celebrateLevel N`.

### Missione riscattata
Feedback contenuto sulla riga (`MissionRow`, solo dopo un tocco su Riscatta, mai per i riscatti arrivati dal cloud): il cerchio si riempie di `success` al 16% e si gonfia appena (1,1, bounce 0,1), la spunta si disegna in 0,35 s, "+N PE" statico in ambra compare sopra "Fatto", sale di 26 pt e svanisce (~1 s), la barra del livello in alto si riempie. Una vibrazione `.success`. Un avanzo riscattato resta visibile 1,6 s, poi sfuma. Reduce Motion: niente salita né gonfiamento, la spunta compare già piena, "+N PE" solo in dissolvenza. VoiceOver: "Missione completata, più N punti esperienza".

### Motion
Molle `.spring(duration:bounce:)` con bounce 0 per tutto ciò che è frequente (pagine, filtri, stati, barre: 0,2–0,6 s). Il rimbalzo (bounce ≤ 0,15) è riservato ai tre momenti celebrativi (reveal, livello superato, missione riscattata). Ogni animazione legge `accessibilityReduceMotion`. Le animazioni continue (sfondo a puntini) girano a 30 fps e si fermano in background o con Reduce Motion.

## Do's and Don'ts

### Do:
- **Do** usare i token (`CSColor`, `CSFont`, `CSSpace`, `CSRadius`, `CSSize`) per ogni valore; un nuovo valore ricorrente diventa un token.
- **Do** dare a ogni stato vuoto un messaggio e una via d'uscita ("Nessuna carta ancora — tocca la fotocamera").
- **Do** comunicare la rarità anche a parole (badge, label VoiceOver), non solo col colore.
- **Do** usare `.sensoryFeedback` e un solo haptic per azione.
- **Do** scrivere il copy in italiano, dando del tu, senza gergo tecnico negli errori ("Sei offline. Riprova quando torni in rete.").

### Don't:
- **Don't** mostrare dati finti come reali: se una funzione non esiste ancora, va nascosta o etichettata "Anteprima".
- **Don't** usare il colore di rarità fuori da carte, badge e dati di rarità (avatar, header, decorazioni).
- **Don't** glow/aloni colorati, gradienti arcobaleno, bordi al neon, numeri che rotolano, coriandoli, rimbalzi su UI fuori dai tre momenti celebrativi, fade-in di intere schermate, card identiche in fila (usa un gruppo con divisori).
- **Don't** usare `.system(size:)` per il testo: rompe Dynamic Type.
- **Don't** sostituire la tab bar nativa o imitare il vetro con blur e opacità.
- **Don't** mettere testo sotto gli 11 pt, né `inkTertiary` su testo che serve leggere per agire.
- **Don't** far rimbalzare le transizioni frequenti né superare ~0,4 s su azioni ripetute.
