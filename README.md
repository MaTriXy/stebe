# Stebe

**A compiled UI language for native iOS SwiftUI apps, built for coding agents and Swift engineers.**

Stebe compiles `.stebe` UI modules and `.proto` data contracts directly into native iOS 27 SwiftUI (`@Observable`, `NavigationStack`, Swift 6 typed throws) with zero third-party runtime dependencies.

macOS on Apple Silicon (`arm64`) · Xcode (iPhoneOS 27 SDK) · [Anomaly Blood 0.0.26](https://github.com/anomalyco/blood) (pinned in repo-local `devenv.nix`) · MIT licence

Read the [Stebe engineering principles](PRINCIPLES.md) before changing the compiler. Stebe is experimental. The application target is the iOS Simulator. Preview images come from Mac Catalyst.

## Architecture

Stebe is structured as an onion with a strict one-way dependency:

1. **Core language and compiler (`packages/core`, `packages/verify`, `packages/rules`, `packages/swift`)** — Blood parser, canonical formatter, `.proto` / `.textproto` schema and fixture validator, Apple iPhoneOS 27 SDK purity model, Swift boundary verifier, state-machine verifier, and SwiftUI code emitter + bidirectional `stebe lift`.
2. **Driver and agent tooling (`packages/driver`, `packages/mcp`)** — Unified CLI (`fmt`, `check`, `build`, `lift`, `map`, `sig`, `impact`, `guide`, `catalog`, `serve`, `mcp`) and native stdio JSON-RPC 2.0 MCP server sharing one compiler-derived `FacetStore`.
3. **Spatial visualisation product (`packages/viewer`, `canvas/`)** — Single-command `stebe build` produces the signed Swift 6 `.app` bundle, Mac Catalyst storyboard screenshots, optical redline audit, and compiler-derived `canvas_graph.json`; `stebe serve` serves the live spatial canvas (defaulting to loopback `127.0.0.1`, with `--host`, `--write-token-file`, and `--read-only` for remote viewing), span-based copy editing with lock enforcement, and spatial review comments.

## Failure classes shifted left to compile time

| Failure class | Prevented in Stebe |
|---|---|
| Unhandled async failures and store contract drift | Closed `failure` enums and inline `fails { ... }` sets compile to Swift 6 `async throws(<Failure>)` protocols; every `Err(.case)` must be handled (`E_UNHANDLED_FAILURE`, `E_UNRESOLVED_SYMBOL`) |
| Nominal ID mix-ups (`SyncUp` vs `Meeting`) | Primary IDs and `[(stebe.id) = "T"]` references compile to nominal `Id<T>` structs checked in both Stebe and Swift 6 (`E_NOMINAL_ID_MISMATCH`) |
| Undischarged editing drafts and dropped editor fields | `Draft<T>` is affine (`E_DRAFT_NOT_DISCHARGED`), and every `@Binding` on a view must be bound in `var body` (`E_UNWIRED_BINDING`) |
| Modal traps, deadlocks, unreachable states, and dead controls | Structural screenflow verifier checks reachability (`E_UNREACHABLE_STATE`), modal cancellation (`E_MODAL_TRAP`), deadlock freedom (`E_DEADLOCK_STATE`), and rejects controls under `if false` or constant `.disabled(true)` (`E_DEAD_CONTROL`) |
| Double-firing `List` row taps | Multiple unstyled `Button`s inside a `List`/`Form` row fail at compile time (`E_AMBIGUOUS_LIST_ROW_BUTTONS`) |
| Dead buttons and unwired view events | Declared events need a source and a handler. Explicit `offers` contracts additionally check availability across supported conditions (`E_UNWIRED_EVENT`) |
| UI, ambient OS state, or preview doubles leaking into production | Pure Blood Swift boundary verifier rejects `SwiftUI`/`UIKit` and ambient `Date.now`/`UUID()`/`FileManager.default` in stores (`E_SWIFT_BOUNDARY`, `E_AMBIENT_SIDE_EFFECT`, `E_EMPTY_ADAPTER_BODY`), and `appworld live` cannot reuse preview/test providers (`E_LIVE_PROVIDER_CONFLICT`) |
| Design drift, broken contrast, and raw literals | Category-typed design tokens, WCAG 4.5:1 Light/Dark contrast across all surfaces, explicit-rank typography hierarchy, Reduce Motion fallbacks, exhaustive `.proto` enum palettes, and copy decks fail before Swift compiles (`E_RAW_COLOR`, `E_RAW_SPACING`, `E_RAW_FONT`, `E_RAW_COPY`, `E_CONTRAST_WCAG`, `E_TYPE_HIERARCHY`, `E_INCOMPLETE_PALETTE`, `E_METADATA_CRAMMING`) |
| Broken sample fixtures and invalid field bounds | Pure Blood `.proto` / `.textproto` validator enforces required fields, min/max lengths (propagated to Swift bindings via `.stebeMaxLength`), and nominal ID references (`E_PROTO_CONTRACT`, `E_DANGLING_SAMPLE_REF`) |

## SwiftUI expressiveness without escape hatches

Stebe views use near-identical SwiftUI syntax (`struct X: View`, `Shape`, `Canvas`, `Layout`, `GeometryReader`, `TimelineView`, `ButtonStyle`, `ViewModifier`, `@State`, `@GestureState`, `@FocusState`, `if let`, `switch`, `ForEach`, `Picker`, `Stepper`, `DragGesture`, `ToolbarItem`, `tabs { ... }`) while keeping business logic and OS IO behind typed `datastore` and `capability` interfaces.

## Example apps

| Example | Scope | Path |
|---|---|---|
| **Point-Free SyncUps** | Multi-module standup timer with coloured theme cards, live `TimelineView` + custom `MeetingArcShape`, theme picker, attendee editing, speech permission flows, native delete & end-meeting alerts, and disk persistence | [examples/syncups/](examples/syncups/) |
| **Apple Reminders** | Multi-module smart-list overview grid with real per-list counts, custom lists, composer/add-list/inspector sheets, offline delete recovery, and disk persistence | [examples/apple_reminders/](examples/apple_reminders/) |
| **Field Tasks** | Compact single-module offline-capable task list | [examples/field_tasks/](examples/field_tasks/) |
| **Flighty-inspired Demo** | Compact flight tracker demo with offline/rate-limit radar recovery and typed guarantees | [examples/flighty/](examples/flighty/) |

## Quick start

Requires macOS on Apple Silicon (`arm64`), Xcode with the iPhoneOS 27 SDK, and [Blood 0.0.26](https://github.com/anomalyco/blood) (pinned automatically via `devenv.nix`).

```bash
# Run the Mac verification suite
blood run stebe.tasks.main -- verify

# Build the stebe CLI
blood build --release stebe.driver.main -o dist/stebe

# Core CLI commands
stebe fmt examples/syncups
stebe check examples/syncups
stebe build examples/syncups --out .stebe-out --typecheck
stebe build examples/syncups --out .stebe-out --app
stebe map examples/syncups
stebe sig examples/syncups
stebe impact examples/syncups SyncUpCopy
stebe lift SomeSwiftUIView.swift --out SomeSwiftUIView.stebe
stebe mcp examples/syncups
```

## Verification

Run the [Blood tasks](tools/tasks/src/main.blood) from the repository root with the pinned Blood toolchain.

| Command | Scope |
|---|---|
| `blood run stebe.tasks.main -- portable` | Check and lint, run tests excluding the Xcode tag, check repository rules and documentation, build a candidate compiler and run it on all four examples without swiftc. |
| `blood run stebe.tasks.main -- verify` | Run the complete Mac build, including Swift typechecking, signed Simulator apps, Catalyst rendering, layout checks, generated Swift executions and clean versus incremental comparisons. |
| `blood run stebe.tasks.main -- native <booted-simulator-udid>` | Install isolated test copies, tap through Save and Cancel in SyncUps, relaunch to check persistence, and create the first task in an empty Field Tasks list. Requires an iPhone Simulator with iOS 27 and Xcode. |
| `blood run stebe.repo_check.main -- --catalog` | Print the rules the repository checker enforces and their limits. |
| `stebe guide verification` | Explain what each result establishes. |

CI runs the portable checks, Blood's private-path scan and, for proposed merges, its lint regression check. The Apple checks run on a Mac. Run both before a release. A check with `--no-swift` or via MCP reports `swift_typechecked: false`.

## Documentation

[Review native host screens and compare recordings](docs/native-review.md) alongside the compiler’s screen graph.

- [docs/invariants.md](docs/invariants.md): compiler package DAG, purity boundaries, and PR bar
- [docs/style.md](docs/style.md): naming conventions and keyword design
- [docs/defaults.md](docs/defaults.md): defaults, trusted computing base, and deliberate omissions
- [docs/ERROR_CODES.md](docs/ERROR_CODES.md): generated catalogue of all closed diagnostic `E_*` / `W_*` codes
- [docs/BIBLIOGRAPHY.md](docs/BIBLIOGRAPHY.md): research bibliography and language inspirations
- [docs/stebe-posts.md](docs/stebe-posts.md): original public posts motivating Stebe

## Licence

MIT. See [LICENSE](LICENSE).
