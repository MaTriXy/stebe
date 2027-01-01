# Stebe Defaults, Trust Boundaries, and Deliberate Omissions

Status: normative. Written by AI on 2026.12.28 by model gemini-4-neon.
Viewer bind settings updated by AI on 2027.01.01 by model gpt-6.3-astra.
Modelled on Blood's `docs/blood-defaults.md` and Modem's rule that grep cannot find code that does not exist: this file states what Stebe does by default, what it costs, how to override it, and what is deliberately absent.

## Compiler & Toolchain Defaults

| Area | Default | Cost / Implication | Override / Status |
|---|---|---|---|
| **Blood toolchain** | `0.0.26` (`workspace.blood` / repo-local `devenv.nix`) | Uses Blood 0.0.26 `pkg/verify`, `blood lint`, `blood bench`, `blood profile` without touching Apple's Xcode SDK. | Upgrade intentionally across workspace in one commit. |
| **Core capabilities** | `stebe.core` declares `caps: []` | Zero FS, Env, Process, Net, Clock, or FFI inside core compiler passes. | IO lives strictly in `stebe.swift`, `stebe.driver`, `stebe.viewer`. |
| **Diagnostics output** | Sorted human text with exact span and `fix:` | Deterministic across runs; closed `DiagnosticCode` enum. | `--json` for structured machine output. |
| **Incremental cache** | The driver reuses generated code and captures. | The verification task compares a clean build with incremental edits and a revert. | Use a fresh output directory to compare results. |
| **Verification bounds** | Graph checks cover declared flow states. Availability search stops after 4,096 nodes or 128 nested decisions. | Unresolved explicit obligations fail the check. | See `stebe guide verification`. |
| **Copy deck complexity** | Plain strings + typed parameter interpolation + optional `one`/`other` plural | Simple, zero-rebuild wording edits, additive upgrade path to full ICU/MF2 later. | Keep simple; do not add full grammatical-gender machinery until needed. |
| **Inline copy editing** | Plain strings editable inline on canvas; parameterised strings edited in Copy Deck drawer/template view | Prevents corrupting typed placeholders while keeping canvas copy editing fast. | Git-tracked canonical AST locks reject agent overwrites (`E_LOCKED_COPY`). |
| **SwiftUI lift holes** | `stebe lift` emits explicit typed holes (`?copy`, `?token`, `?state`, `?effect`, `?nav`) | Strict `stebe build` rejects any remaining hole; previews render safe placeholder chrome, never executing raw Swift effect holes. | Tighten holes systematically until `stebe check` is green. |
| **Native capture host** | Mac Catalyst | Selected phases are mounted with preview data. | Use the native task for iPhone Simulator interactions. |
| **Design token enforcement** | Nominal tokens (`ColorToken`, `TypeToken`, `Space`, `Radius`, `Stroke`, `MotionToken`, `Copy`, `IconToken`, `HitTarget`) at view boundaries | Raw hex, raw spacing, raw fonts, and raw UI strings fail typecheck. | Inside pure `Shape`/`Canvas`/`Layout`/`Shader` math, `Pt`/`Double` arithmetic is free with a one-way `token.pt` bridge; custom `Layout` geometry is explicitly outside spacing-token enforcement. |
| **SDK surface classification** | Extracted automatically from installed iOS SDK symbol graph + explicit semantic classifier for interaction/time/authority modifiers | Unknown new SDK modifiers fail closed until classified. | Update semantic classification table in `stebe.swift/sdk_surface.blood`. |
| **Viewer bind address** | `127.0.0.1` | Anyone who can reach the listener can read the viewer APIs and the contents of the configured static directories. Use a dedicated `--artifacts` directory for review. | `--host` accepts an IPv4 address or `localhost`. All addresses except `127.0.0.1` block writes unless you set `--write-token-file`. `--read-only` blocks writes even with a token. |

## Explicit Trusted Computing Base (TCB)

Stebe's compile-time checks and Blood `pkg/verify` proofs rely on:
1. Blood `0.0.26` compiler, runtime, `compiler/prove`, and `pkg/verify`.
2. Stebe’s protobuf subset parser, `swiftc`, Xcode / iOS SDK symbol graphs, and pinned `tools/stebe-syntax` (`SwiftSyntax`).
3. Apple's SwiftUI / UIKit / iOS Simulator runtime (closed-source layout engine; visual fidelity is `Observed` natively, not formally proved).
4. Hand-written Swift business logic behind `datastore` and `capability` interfaces (checked at the source boundary and by swiftc. The behaviour of arbitrary Swift is trusted).

## Deliberate Omissions (Not Here Yet — Do Not Grep For These)

- **No general-purpose app logic language:** Business logic, databases, CloudKit sync, and networking stay in pure Swift behind `datastore` and `capability` interfaces.
- **No Rust-`unsafe` visual escape hatch:** Pure SwiftUI drawing (`Shape`, `Canvas`, `Layout`, `Shader`, `Gesture`, animations) is first-class pure Stebe. Genuine OS/UIKit views (`UIViewRepresentable`) stay parked behind audited Swift adapter interfaces.
- **No embedded `journey` / `task` tap-script DSL:** Replaced by static `screenflow` verification (`pkg/verify` + ATL recovery) and compiler-derived runtime exploration.
- **No backward-compatibility migrations:** Pre-alpha; old dialects (`when`/`unless`, `component`, `export sheet`, `raw(...)`) are deleted in place.
- **Repository checks:** The repository checker scans selected declarations and literals. Its catalogue describes the scope of each rule.
- **Explicitly parked for later phases:** HTML-vs-Simulator browser renderer evaluation; UIKit representable adapters; accessibility golden-path L2–L3 tiers; App Store screenshots/videos/landing-page generation; automated demo playback; analytics/dwell instrumentation.
