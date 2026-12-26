---
name: stebe
description: Build, format, and visually verify native iOS 27 SwiftUI apps written in Stebe (.stebe + .proto + pure Foundation Swift stores). Use when starting a greenfield iOS app, editing Stebe UI modules, auditing WCAG contrast / Apple HIG / layout redlines, or inspecting whole-app spatial storyboards.
---

# Stebe

Stebe is a compiled UI language for native iOS 27 SwiftUI apps, paired with a compiler-derived spatial visualisation environment. It compiles `.stebe` UI modules and `.proto` contracts directly into idiomatic native SwiftUI (`@Observable`, `NavigationStack`, iOS 27 Liquid Glass toolbars, `@FocusState`, `.task(id:)`, `LocalizedStringResource`) with zero proprietary runtime dependency.

Every compiler check derives from the same typed representation: SDK-derived SwiftUI modifier/role tables, `< 5 ms` exhaustive `FlowIR` model checking, compositional control-to-action verification, **142** `E_*` diagnostic codes with concrete `fix:` hints, native iOS 27 rendering, and hard-gating optical redlining.

## Core workflow for `.stebe` projects

1. **Discover structure without an LSP:** Run `stebe sig <dir>` (flat greppable symbol index) and `stebe map <dir>` (every screen, state, route, sheet, alert, wired control, and transition).
2. **Check blast radius before editing:** Run `stebe impact <dir> <Symbol>` before modifying any component, sheet, action, or Protobuf type.
3. **Keep the three-way split clean:**
   - **UI & state machines (`.stebe`):** Views, tokens, WCAG-checked palettes, semantic roles, copy decks, motion curves, required `slot` contracts, `focus` locals, `session` lifetimes, `store` contracts, and `flow` machines (`<= 180` lines per UI module, `<= 300` per data module). Every non-block statement ends with `;`; blocks close cleanly at `}`.
   - **Typed contracts (`.proto` + `.textproto`):** Domain records and canonical sample worlds checked for primary/foreign-key integrity and exhaustive palette coverage.
   - **Business logic & OS adapters (`.swift`):** Pure Foundation/Observation stores behind `export service` protocols (`provide live` / `provide preview` / `provide test`). Live OS code (`ContinuousClock`, `FilePersistence`, `Speech`, `AVFAudio`, etc.) lives in `Adapters/`. Never `import SwiftUI` or `UIKit` in hand-written Swift (`E_SWIFTUI_ESCAPE`, `E_UIKIT_ESCAPE`).
4. **Format canonically:** Run `stebe fmt <dir>` (4-space indent, explicit `;`, idempotent).
5. **Run the unified build pipeline:**
   - `stebe build <dir> --out .stebe-out` runs the complete gate in one command: Swift boundary allowlist, Blood static & `< 5 ms` `FlowIR` model checker (all 142 `E_*` diagnostics), `swiftc -typecheck` (`#sourceLocation` mapped back to `.stebe`), compiled `.stebe` journeys + 500-step `FlowIR` differential bisimulation + store contract tests, clean runnable `<Product>.app`, native Light & Dark iOS 27 rendering (`STEBE_RENDERER=simulator` for real iOS 27 Simulator captures), hard-gating optical redlining (`E_OPTICAL_REDLINE`, `layout.txt` + `layout.png`), and `app_graph.pb` + `app.sig`.
   - Use `stebe check <dir>` or `stebe build <dir> --no-render` for the fast non-rendering prefix during rapid edits.
6. **Gate against regressions:** Run `stebe compare <baseDir> <candidateDir>` to catch weakened visual roles or broken/rewired controls (exits `3` on regression).
7. **Inspect the spatial storyboard:** Run `stebe serve <dir> --listen 0.0.0.0:7890` to explore the App Tree, Redline overlays, Components gallery, and compiled journeys derived directly from the build.

## Reference files in the repo

- `README.md`: language overview, verified metrics, and CLI reference
- `lang/LANGUAGE.md`: full `.stebe` grammar, tokens, palettes, controls, `focus`, `session`, `flow`, and `service` syntax
- `lang/ARCHITECTURE.md`: three-way boundary, `FlowIR`, and unified build pipeline
- `docs/WHY_STEBE.md`: shift-left architecture, Armin Ronacher & Anomaly Blood influences, and verification proof table
- `docs/ERROR_CODES.md`: complete catalogue of all 142 `E_*` diagnostic codes and optical redline checks
- `docs/SYNCUPS_PARITY.md`: structural SwiftUI and live-capability parity audit of the Point-Free SyncUps port
- `docs/BACKLOG.md`: deliberately parked roadmap items (Accessibility Golden Path, safe UIKit boundary, HTML vs Simulator evaluation, incremental builds)
- `lang/examples/syncups/SyncUpsApp.stebe`: complete unstubbed Point-Free SyncUps reference app
