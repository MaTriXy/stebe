# Why Stebe: Shift-Left UI Architecture and Compile-Time Verification

Written by AI on 2026.12.29 by model gemini-4-neon (updated to match the live `packages/` Blood compiler).

Stebe is a compiled UI language and visual design-review environment targeting native iOS 27 SwiftUI. Coding agents write views in syntax nearly identical to SwiftUI while design tokens, copy decks, `.proto` record schemas, navigation graphs, modal presentations, affine drafts, and typed store contracts are checked at compile time. One `stebe build` command verifies the program, compiles a runnable Swift 6 iOS app bundle with real Swift stores, renders native screenshots of every screen and state, checks layout and touch targets with optical redline, and feeds a live spatial browser board.

## 1. The Shift-Left Ladder

| Stage | What Stebe checks |
|---|---|
| **0. Grammar & view purity** | Views use near-standard SwiftUI (`struct X: View`, `Shape`, `Layout`, `Canvas`, `Gesture`, `TimelineView`, `@Binding`, `@FocusState`, `@Namespace`, `@Environment`) with zero `raw(...)` escapes and zero durable/ambient view state (`@AppStorage`, `@ObservedObject`, `Date()`, `UUID()`). |
| **1. Compiler semantic & boundary checks** | Pure Blood `.proto`/`.textproto` schema and foreign-key validation (`E_PROTO_CONTRACT`, `E_DANGLING_SAMPLE_REF`), nominal `Id<T>` checking (`E_NOMINAL_ID_MISMATCH`), WCAG contrast, explicit typography ranks, reduced-motion fallbacks, copy locks (`E_LOCKED_COPY`), no hardcoded strings/colours/fonts/icons, no dead controls, no unwired events or bindings, and strict Swift store boundary checks (`E_SWIFT_BOUNDARY`, `E_AMBIENT_EFFECT`). |
| **2. TORSM screenflow verification** | Exact graph reachability (`E_UNREACHABLE_STATE`), single exclusive modal slot (`E_MODAL_COLLISION`), ATL user-forced recovery (`E_DEADLOCK_STATE`, `E_MODAL_TRAP`), acyclic pushes (`E_NAV_CYCLE`), affine `Draft<T>` discharge (`E_DRAFT_NOT_DISCHARGED`), exhaustive closed `failure` handling (`E_UNHANDLED_FAILURE`), and no silent `Err -> stay` swallowing on normal states (`E_SILENT_FAILURE`). |
| **3. Single-module Swift 6 compilation** | Both `stebe check` and `stebe build` compile emitted views, `<Flow>Machine`/`<Flow>Runtime`/`<Flow>Host`, `.proto` models, and real hand-written Swift stores/adapters together in one iOS 27 Simulator Swift 6 module. `stebe build` packages a signed `.app` with auto-derived `Info.plist` privacy usage descriptions. |
| **4. Native storyboard capture & optical redline** | `stebe build` mounts every compiled screen and state on Apple's native SwiftUI stack, records real PNGs and compiler-anchored element bounds, and runs optical redline (`layout_audit.json`, `layout.png`, `layout.txt`) checking real rendered truncation, clipping, overlap, alignment rails, and 44pt touch targets. |
| **5. Live spatial canvas & agent loop** | `stebe serve` opens the compiled app tree (and optional before/after comparison bundles) in a browser with inline copy editing (source write-back + copy locks) and compiler-anchored spatial comments exposed directly to coding agents via `stebe mcp` (`stebe_comments`) and `stebe comments`. |

## 2. Clean Three-Way Separation

1. **Pure `.stebe` views & `screenflow` machines:** Views receive read-only values and `@Binding` inputs and emit closed typed events. `screenflow` owns phases, navigation stacks, exclusive modals, affine `Draft<T>` lifetimes, and async `call` ticket fencing.
2. **Typed `.proto` records, `datastore`, `capability`, and `appworld`:** Domain types come from `.proto` schemas with nominal `Id<T>` and field constraints (`min_len`/`max_len`). `appworld live` and `appworld preview` bind distinct providers (`E_LIVE_PROVIDER_CONFLICT`).
3. **Pure Swift stores & OS adapters:** Business logic, persistence, and OS APIs live in ordinary Swift conforming directly to the compiler-emitted protocols with Swift 6 typed throws (`async throws(Failure)`).

## 3. Bidirectional SwiftUI Conversion

`stebe lift` parses existing SwiftUI files through pinned `SwiftSyntax` (`tools/stebe-syntax`) into `.stebe` modules with explicit typed holes (`?copy`, `?token`, `?state`, `?effect`, `?nav`, `?view`) that block `stebe build` until tightened.

For generated, always-current references, run `stebe guide`, `stebe catalog`, or inspect [docs/ERROR_CODES.md](ERROR_CODES.md) and [docs/invariants.md](invariants.md).
