---
paths:
  - "CarSpot/**/*.swift"
  - "CarSpotTests/**/*.swift"
---
# Swift in CarSpot

- **Concurrency:** Swift 6 strict con i `@MainActor` scritti a mano (Default Actor Isolation
  = MainActor resta spento; cambiarlo va chiesto). Tipi che attraversano isolation `Sendable`,
  servizi `async`, UI `@MainActor` + `@Observable`, lavoro CPU pesante `@concurrent`.
- **Persistenza:** SwiftData (`@Model`), le view leggono con `@Query`; sync Supabase in
  `SyncService`; campi nuovi con un default (migrazione leggera).
- **Regole di gioco gemelle:** XP dei doppioni e "stessa auto" vivono in `CardCopies` e nei
  trigger `private.award_card` / `private.mark_repeat`: si cambiano in coppia.
- **Test:** Swift Testing (`@Test`, `#expect`, `try #require`); XCTest solo per UI test.
  **Log:** `Logger` di `os`.
- **Nomi:** i tipi propri evitano `Tab` (collide con `SwiftUI.Tab`).
- **`@State x = Classe()`** rivaluta l'init a ogni init della view: nelle view ricreate spesso
  (`RootShellView`) l'init costa poco (`MapHost.mapView` è lazy per questo).
- Prima di toccare `RootGate`, `RootShellView`, `AppServices` o l'onboarding leggi
  `docs/agents/app-structure.md` (auth Clerk, servizi esterni, guscio a tab).
