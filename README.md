# Stebe

**A compiled UI language for native iOS SwiftUI apps, built for AI coding agents and Swift engineers.**

Stebe compiles `.stebe` UI modules and `.proto` data contracts directly into idiomatic native iOS 27 SwiftUI (`@Observable`, `NavigationStack`, Liquid Glass toolbars, `LocalizedStringResource`) with zero proprietary runtime library.

macOS on Apple Silicon (`arm64`) · Xcode (iPhoneOS SDK / iOS 27) · MIT licence · Live demos: [stebe-demo.jjpcodes.com](https://stebe-demo.jjpcodes.com)

![Trailbook App Tree in Stebe](docs/trailbook-app-tree.png)

- **First-class UI architecture, live sessions, declarative motion, and formal flow checks.** Declare `tokens`, `motion` curves with mandatory Reduce Motion fallbacks, WCAG-checked `palette`s, semantic `role`s, `copy` decks, typed `component`s with required `slot` contracts, `focus` locals (`@FocusState`), screen-scoped `session` lifetimes (`.task(id:)`), `sheet`s, `store` contracts, and `flow` state machines (including auto-cancelling `after` timers) directly in `.stebe`. Every `flow` lowers into a single typed `FlowIR` verified by a bounded structural model checker proving modal exclusivity, dismissibility, deadlock freedom, acyclic push stacks, and non-reentrant requests.
- **SDK-derived SwiftUI truth and compositional control verification.** Valid modifiers, imperative-modifier exclusions, and `ButtonRole` cases derive directly from the installed Xcode iOS 27 SwiftUI SDK symbol graph rather than hand-maintained lists. Controls inside components, loops, sheets, and conditional branches compile to compositional executable collectors so the app, compiled journeys, storyboard captures, and Protobuf graph always share one source of truth.
- **Clean three-way split (UI, typed contracts, pure Swift business logic).** Define domain records once in `.proto` with validated `.textproto` sample worlds (`import proto`, `export sample`, `provide preview "empty"`), declare external capabilities as `service` protocols, and declare `store` contracts enforced via emitted `@MainActor protocol StebeStore_<Name>` and Swift 6 typed throws (`async throws(<Req>Error)`). A compiler-backed `swiftc -emit-imported-modules` guard keeps domain stores in pure Foundation/Observation Swift and isolates live OS/persistence/audio/speech adapters in `Adapters/` (`E_EMPTY_ADAPTER_BODY` rejects stubbed live methods).
- **Explicit, unambiguous syntax built for AI agents without an LSP.** Hard module caps (`<= 180` lines per UI module, `<= 300` per data or app composition module), private-by-default visibility, zero import cycles, explicit `;` statement termination (one unambiguous parse with zero line-continuation guessing), canonical `stebe fmt`, flat greppable `app.sig` (`stebe sig`), `stebe map`, `stebe impact`, `stebe compare`, and structured diagnostic `E_*` codes with concrete `fix:` hints.
- **Single unified build pipeline.** `stebe build` is the one obvious command: Swift boundary guards, Blood static + `FlowIR` model checking, `swiftc -typecheck` with `#sourceLocation` mapped back to `.stebe`, native SwiftUI emission, compiled `.stebe` journeys + 500-step `FlowIR` differential testing + store checks, clean runnable `<Product>.app`, multi-world native iOS 27 rendering (real iOS 27 Simulator via `STEBE_RENDERER=simulator`), hard-gating optical and capture-honesty redlining (`E_OPTICAL_REDLINE`, `E_CAPTURE_BLIND`, `E_MISSING_CAPTURE`, `E_MISSING_EXPECTED_TEXT`), and the spatial viewer (`stebe serve`). (`stebe check` / `stebe build --no-render` runs the fast non-rendering prefix.)
- **Written in Anomaly's Blood, zero runtime lock-in.** Stebe's compiler is written in [Anomaly's Blood](https://github.com/anomalyco/blood) ([blood-lang.org](https://blood-lang.org)) for fast native checks, compile-time ownership without lifetime churn or GC, and effect-isolated compiler passes. Every build outputs plain, readable native SwiftUI with zero Stebe runtime dependency, making Stebe a strong choice for greenfield iOS apps today.

## Checking a change

<!-- Written by AI on 2026.12.27 by GPT-6.3 Astra. -->

An action can require a visible route for every eligible record. The compiler follows callbacks through child views and checks the conditions at each entrance. A task can exercise each offered choice or interrupt a sequence on another tab, then resume it with its existing local state. A failed task reports the actions and records that led to the failure.

A rendered build includes a comparison against the previous publication. Use `--before <bundle>` to pin a baseline across iterations. In Compare, select a journey to see its native captures and final destinations together. Changes shows differences in controls, tasks and measurements. See the [language reference](lang/LANGUAGE.md) for executable tasks, shared selections, view switches, wrapping and gesture decisions.

## Language at a glance

Every non-block statement ends with `;`, blocks close cleanly at `}`, trailing commas are standard, and `stebe fmt` produces one canonical layout.

### Typed flows, routes, and exhaustive async failures

Flows declare every screen state, navigation route, sheet presentation, and async failure path in one checked module lowered to `FlowIR`:

```stebe
export flow RemindersMainFlow(store: RemindersStore) navigation: stack {
    local searchQuery: String = "";

    state overview;
    state loadingReminders;
    state loadError;
    route todayList;
    route customList(listId: String) sample: store.sampleListId;

    request reloadReminders from overview, loadError -> loadingReminders fails { failed } {
        on .loaded -> become overview;
        on fail .failed -> become loadError;
    }

    action openNewReminder(listId: String) from overview, todayList sample: store.sampleListId {
        present NewReminderSheet(
            draft: store.beginNewReminder(listId: listId),
            lists: store.lists,
            onSave: store.createReminder,
        );
    }
}
```

### Design systems checked at compile time

Tokens, Light/Dark palettes (checked exhaustively against `.proto` enums), contrast pairs, type ranks, and semantic roles live in checked `.stebe` declarations:

```stebe
export palette ReminderListPalette for ReminderListColor {
    default case unspecified fill #0066D6 #0A6CFF ink #FFFFFF label "Blue";
    case orange fill #FF9500 #FF9F0A ink #000000 label "Orange";
    case green fill #1F7A36 #30D158 ink #FFFFFF #000000 label "Green";
}

export role infoIconButton {
    type: rowTitle;
    color: accent;
    minHit: tap;
    buttonStyle: plain;
    align: center;
}
```

### Protobuf contracts, typed `store` protocols, services, and named preview worlds

Domain records and canonical fixtures come from `.proto` and `.textproto`. Stores declare their public `query`, `command`, and typed-throw `request` contract, and the app binds live and multiple named preview worlds explicitly:

```stebe
module SchemaAndWorld;
import proto "reminders.proto";

export sample defaultReminders: RemindersCatalog from "default_reminders.textproto";

export service Clock { nowIso() -> String; }
export service Persistence {
    loadCatalog() throws -> RemindersCatalog?;
    saveCatalog(catalog: RemindersCatalog) throws -> Void;
}

export store RemindersStore needs { Clock, Persistence } {
    query lists: [ReminderList];
    query list(id: String) -> ReminderList?;
    command toggleComplete(id: String);
    request reloadReminders() fails { failed };
}
```

```stebe
app AppleReminders {
    model RemindersStore needs { Clock, Persistence };
    root -> RemindersMainFlow(store: model, run_reloadReminders: model.reloadReminders);

    provide live { seed: defaultReminders; Clock.Live; Persistence.File; }
    provide preview { seed: defaultReminders; Clock.Fixed("2026-12-25T09:41:00Z"); Persistence.InMemory; }
    provide preview "empty" { Clock.Fixed("2026-12-25T09:41:00Z"); Persistence.InMemory; }
}
```

Full grammar and primitives reference: [lang/LANGUAGE.md](lang/LANGUAGE.md).

## Failure modes prevented automatically

Because layout architecture, design tokens, `FlowIR` state machines, store contracts, services, and preview worlds are first-class language constructs, entire classes of raw SwiftUI and coding-agent bugs become compile-time and build-time errors:

| Failure class prevented | Raw SwiftUI + iOS Simulator | Stebe |
|---|---|---|
| Modal collisions, trapped sheets, deadlocked states & nav cycles | Competing `.sheet`/`.alert` flags and infinite pushes compile cleanly | bounded structural `FlowIR` model checker proves modal exclusivity, dismissibility, deadlock freedom, acyclic push stacks, and non-reentrant requests (`E_MODAL_COLLISION`, `E_MODAL_TRAP`, `E_DEADLOCK_STATE`, `E_NAV_CYCLE`, `E_REQUEST_REENTRANT`, `E_STATE_SPACE_LIMIT`) |
| Dead buttons and silently unwired actions or requests | Empty closures and broken state wiring compile cleanly | Compiler proves every `action` and `request` is wired in every declared `from` state (`E_UNWIRED_ACTION`, `E_UNWIRED_REQUEST`, `E_DEAD_BUTTON`, `E_ILLEGAL_ACTION`); `stebe compare` exits `3` if an edit breaks or rewires a control |
| UI, UIKit, and ambient OS state leaking into business logic | Agents mix `import SwiftUI`/`UIKit`, `Date()`, `UUID()`, and singletons across files | Compiler-backed `swiftc -emit-imported-modules` allowlist + token scanner enforces pure Foundation/Observation stores and isolates OS/persistence code in `Adapters/` (`E_SWIFTUI_ESCAPE`, `E_UIKIT_ESCAPE`, `E_DISALLOWED_IMPORT`, `E_AMBIENT_SIDE_EFFECT`, `E_ADAPTER_EXTENSION`) |
| Imperative view callbacks and animation-coupled state races | `.onAppear`, `.task`, `.onChange`, and animation completion callbacks corrupt domain state | Imperative modifiers and `raw(...)` escape hatches fail at compile time (`E_IMPERATIVE_MODIFIER`, `E_UNKNOWN_MODIFIER`, `E_RAW_ESCAPE_REMOVED`); declarative `motion` tokens require Reduce Motion fallbacks (`E_MOTION_MISSING_REDUCED`) with zero completion callbacks, and state-owned `after` timers cancel automatically on exit (`E_AFTER_DURATION`, `E_AFTER_TARGET`) |
| Unhandled async failures and store contract drift | Optional flags drift; error states go unbuilt; store signatures silently diverge | Every `request` declares `fails { ... }` aligned with its `store` contract (`E_UNHANDLED_FAILURE`, `E_UNREACHABLE_FAILURE`, `E_STORE_REQUEST_MISMATCH`) and compiles to Swift 6 `async throws(<Req>Error)` enforced by `StebeStore_<Name>` |
| Incomplete palettes and broken fixture references | Enum cases miss colours; sample data carries dangling foreign keys | `protoc`-backed checks prove palette enum exhaustiveness (`E_PALETTE_INCOMPLETE`, `E_PALETTE_UNKNOWN_CASE`) and `.textproto` primary/foreign-key integrity (`E_DUP_ENTITY_ID`, `E_DANGLING_REF`) |
| Design drift, broken Dark Mode contrast, tiny tap targets & stale HIG APIs | Raw literals, failing contrast, `NavigationView`, `.foregroundColor`, fake back chevrons, duplicate sheet CTAs | Raw colour/font/spacing/copy literals, WCAG 2.1 Light/Dark contrast, `>= 44pt` hit targets, and 8 iOS 27 HIG rules fail before Swift compiles (`E_CONTRAST`, `E_HIT_TARGET`, `E_SOFT_DEPRECATED`, `E_TOOLBAR_ROLE`, `E_DUPLICATE_SHEET_CTA`, `E_CONTENT_BUILDER_OVERLOAD`) |
| Unverified codegen, empty test suites & clipped layouts | Simulator QA catches clipped text late; empty test suites pass | `stebe build` requires compiled `.stebe` journeys, tasks or store contract tests (`E_MISSING_VERIFICATION`), runs 500-step `FlowIR` differential tests per flow, renders every preview world natively, and hard-fails on any optical layout error (`E_OPTICAL_REDLINE`) |

For the full language-design rationale, shift-left ladder, Armin Ronacher and Anomaly Blood influences, and proof table, read [docs/WHY_STEBE.md](docs/WHY_STEBE.md), [lang/ARCHITECTURE.md](lang/ARCHITECTURE.md), and [docs/BACKLOG.md](docs/BACKLOG.md).

## Example apps

| Benchmark app | `.stebe` UI | `.proto`, Store & `Adapters/` | Flows, Worlds & Journeys | Storyboard & Optical Audit | Source |
|---|---|---|---|---|---|
| **Point-Free SyncUps (Flagship — example port)** | 13 modules, 1,073 lines (max 179 lines) | 60-line `.proto`, 623-line pure-Foundation store + 241-line live `Adapters/LiveAdapters.swift` (`ContinuousClock`, `FilePersistence`, `SFSpeechRecognizer` + `AVAudioEngine` + `AVAudioSession`, `AVFAudio` chime, `LiveSystemSettings`, capability-derived `Info.plist`, `@FocusState`) | 3 states, 3 routes, 2 sheet actions (shared form sheet), 6 alerts, live recording `session` · 5 worlds (`preview`, `loadError`, `speechDenied`, `speechRestricted`, `autoFinish`) · 10 compiled journeys (including live async `session` execution & consecutive speech-denied meetings) + 500-step trace check | **66** Light frames (**132** Light & Dark on iOS 27 Simulator) · `0 errors, 0 warnings` · parity audit in [docs/SYNCUPS_PARITY.md](docs/SYNCUPS_PARITY.md) | [SyncUpsApp.stebe](lang/examples/syncups/SyncUpsApp.stebe) |
| **Apple Reminders (in-repo example)** | 15 modules, 1,570 lines (max 173 UI / 261 tokens) | 72-line `.proto`, 605-line pure-Foundation store + 45-line `Adapters/LiveAdapters.swift` | 3 states, 6 routes, 3 sheets, 1 alert, 1 dialog · 2 preview worlds (`preview` + `empty`) · 6 compiled journeys + 500-step trace check | **32** multi-world & journey frames · `0 errors, 0 warnings` | [RemindersApp.stebe](lang/examples/apple_reminders/RemindersApp.stebe) |
| **Flighty-inspired demo (in-repo example)** | 15 modules, 1,986 lines (max 163 UI / 236 tokens) | 85-line `.proto`, 939-line pure-Foundation store + 45-line `Adapters/LiveAdapters.swift` | 3 tabs, 3 flows, 16 screens, 2 sheets, 1 alert · 5 compiled journeys + 3 x 500-step trace check | **22** OLED Dark & journey frames · `0 errors, 0 warnings` | [FlightyApp.stebe](lang/examples/flighty/FlightyApp.stebe) |

## Install

Build from this checkout on an Apple Silicon Mac with Blood 0.0.23, Protobuf and Xcode 27 installed.

```bash
scripts/build.sh
export PATH="$PWD/dist/stebe:$PATH"
```

Keep the package directory together when moving or installing it. Its executable locates the viewer, Swift capture host and layout tool relative to itself. Running a packaged build requires Xcode and protoc.

## CLI commands

### For `.stebe` language projects

```bash
# Format .stebe files canonically (or fail in CI if unformatted)
stebe fmt lang/examples/apple_reminders
stebe fmt --check lang/examples/apple_reminders

# Fast strict check: Swift boundary allowlist + Blood static & FlowIR model checker + swiftc -typecheck
stebe check lang/examples/apple_reminders

# Print the flat greppable symbol index (no LSP needed)
stebe sig lang/examples/apple_reminders

# Print every screen, state, route, sheet, alert, wired control, and transition
stebe map lang/examples/apple_reminders

# Print direct callers before editing a component, action, or Protobuf type
stebe impact lang/examples/apple_reminders Reminder

# Structural regression gate (exits 3 on weakened visual roles or broken/rewired controls)
stebe compare base_dir candidate_dir

# Full build: native SwiftUI, compiled journeys + 500-step trace check, store tests, .app binary, multi-world PNG storyboards, hard-gating optical audit, app_graph.pb
stebe build lang/examples/apple_reminders --out .stebe-out

# Fast non-rendering build (static + FlowIR + Swift compile + compiled journeys + trace check + store tests)
stebe build lang/examples/apple_reminders --no-render

# Launch the live-reloading spatial storyboard viewer
stebe serve lang/examples/apple_reminders --listen 0.0.0.0:7890
```

## Documentation index

- [llms.txt](llms.txt): compact machine-readable summary for AI agents
- [SKILL.md](SKILL.md): installable agent skill for Claude Code, Codex, OpenClaw, and Antigravity
- [docs/WHY_STEBE.md](docs/WHY_STEBE.md): shift-left architecture, three-way split, 3-tier animation non-interference, Armin Ronacher & Anomaly Blood influences, and verification proof table
- [docs/ERROR_CODES.md](docs/ERROR_CODES.md): complete catalogue of documented diagnostic `E_*` codes and optical redline checks with exact fixes
- [docs/SYNCUPS_PARITY.md](docs/SYNCUPS_PARITY.md): structural SwiftUI and live-capability parity audit of the Point-Free SyncUps port
- [docs/BACKLOG.md](docs/BACKLOG.md): deliberately parked roadmap items (Accessibility Golden Path, safe UIKit boundary, HTML vs Simulator evaluation, incremental builds)
- [lang/LANGUAGE.md](lang/LANGUAGE.md): `.stebe` syntax, tokens, palettes, controls, `focus`, `session`, `store` contracts, `FlowIR` flows, and services reference
- [lang/ARCHITECTURE.md](lang/ARCHITECTURE.md): three-way UI/contracts/business-logic boundary, `FlowIR`, and unified build pipeline architecture
- [lang/examples/syncups/SyncUpsApp.stebe](lang/examples/syncups/SyncUpsApp.stebe): Point-Free SyncUps example flagship app
- [lang/examples/apple_reminders/RemindersApp.stebe](lang/examples/apple_reminders/RemindersApp.stebe): Apple Reminders example (multi-world `preview` + `empty`)
- [lang/examples/flighty/FlightyApp.stebe](lang/examples/flighty/FlightyApp.stebe): Flighty-inspired demo entry module
- [lang/verify.sh](lang/verify.sh): end-to-end verification script for compiler, examples, and regression gates
- [The author's original posts](docs/stebe-posts.md) explain the problems Stebe set out to solve.

## Requirements

- **macOS on Apple Silicon (`arm64`)**
- **Xcode** with the iPhoneOS SDK installed (`xcode-select -p`)
- **Protobuf (`protoc`)** and [Anomaly's Blood](https://github.com/anomalyco/blood) compiler when building `.stebe` language projects from source

## Licence

MIT. See [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Questions or feedback: [@jjpcodes](https://x.com/jjpcodes).
