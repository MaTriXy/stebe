# Stebe Defaults, Trust Boundaries, and Deliberate Omissions

Status: normative. Written by AI on 2026.12.28 by model gemini-4-neon.
Modelled on Blood's `docs/blood-defaults.md` and Modem's rule that grep cannot find code that does not exist: this file states what Stebe does by default, what it costs, how to override it, and what is deliberately absent.

## Compiler & Toolchain Defaults

| Area | Default | Cost / Implication | Override / Status |
|---|---|---|---|
| **Blood toolchain** | `0.0.26` (`workspace.blood` / repo-local `devenv.nix`) | Uses Blood 0.0.26 `pkg/verify`, `blood lint`, `blood bench`, `blood profile` without touching Apple's Xcode SDK. | Upgrade intentionally across workspace in one commit. |
| **Core capabilities** | `stebe.core` declares `caps: []` | Zero FS, Env, Process, Net, Clock, or FFI inside core compiler passes. | IO lives strictly in `stebe.swift`, `stebe.driver`, `stebe.viewer`. |
| **Diagnostics output** | Sorted human text with exact span and `fix:` | Deterministic across runs; closed `DiagnosticCode` enum. | `--json` for structured machine output. |
| **Incremental cache** | Full 256-bit BLAKE3 framed facet store | Span-free semantic hashing; verified equal to `--clean`. | `--clean` bypasses cache and recomputes all facets. |
| **Verification bounds** | Exact finite exploration when exhausted (`Proved`), else explicit `Bounded` / `Unknown` | Never relabels bounded or sampled runs as `Proved`. | Explicit budget flags for larger exploration spaces. |
| **Copy deck complexity** | Plain strings + typed parameter interpolation + optional `one`/`other` plural | Simple, zero-rebuild wording edits, additive upgrade path to full ICU/MF2 later. | Keep simple; do not add full grammatical-gender machinery until needed. |
| **Inline copy editing** | Plain strings editable inline on canvas; parameterised strings edited in Copy Deck drawer/template view | Prevents corrupting typed placeholders while keeping canvas copy editing fast. | Git-tracked canonical AST locks reject agent overwrites (`E_LOCKED_COPY`). |
| **SwiftUI lift holes** | `stebe lift` emits explicit typed holes (`?copy`, `?token`, `?state`, `?effect`, `?nav`) | Strict `stebe build` rejects any remaining hole; previews render safe placeholder chrome, never executing raw Swift effect holes. | Tighten holes systematically until `stebe check` is green. |
| **Native capture host** | Fast Mac Catalyst storyboard host (`run_stebe_storyboard.sh`) on macOS 27.2; optional genuine iOS Simulator capture (`run_stebe_sim_storyboard.sh`) | Mac Catalyst renders all screens in ~5 s with low RAM (avoiding the macOS 27.2 iOS Simulator memory leak); Simulator gives 100% iPhone UIKit chrome when explicitly requested. | Never label Mac Catalyst renders as iPhone Simulator screenshots; state the renderer honestly. |
| **Design token enforcement** | Nominal tokens (`ColorToken`, `TypeToken`, `Space`, `Radius`, `Stroke`, `MotionToken`, `Copy`, `IconToken`, `HitTarget`) at view boundaries | Raw hex, raw spacing, raw fonts, and raw UI strings fail typecheck. | Inside pure `Shape`/`Canvas`/`Layout`/`Shader` math, `Pt`/`Double` arithmetic is free with a one-way `token.pt` bridge; custom `Layout` geometry is explicitly outside spacing-token enforcement. |
| **SDK surface classification** | Extracted automatically from installed iOS SDK symbol graph + explicit semantic classifier for interaction/time/authority modifiers | Unknown new SDK modifiers fail closed until classified. | Update semantic classification table in `stebe.swift/sdk_surface.blood`. |
| **Viewer bind address** | `127.0.0.1` with `0600` bearer token | Prevents unauthenticated file writes from LAN. | Explicit opt-in flag with auth for Tailscale remote viewing. |

## Explicit Trusted Computing Base (TCB)

Stebe's compile-time checks and Blood `pkg/verify` proofs rely on:
1. Blood `0.0.25` compiler, runtime, `compiler/prove`, and `pkg/verify`.
2. Installed `protoc`, `swiftc`, Xcode / iOS SDK symbol graphs, and pinned `tools/stebe-syntax` (`SwiftSyntax`).
3. Apple's SwiftUI / UIKit / iOS Simulator runtime (closed-source layout engine; visual fidelity is `Observed` natively, not formally proved).
4. Hand-written Swift business logic behind `datastore` and `capability` interfaces (checked by Swift typechecking and derived runtime exploration, not static Blood proof).

## Deliberate Omissions (Not Here Yet — Do Not Grep For These)

- **No general-purpose app logic language:** Business logic, databases, CloudKit sync, and networking stay in pure Swift behind `datastore` and `capability` interfaces.
- **No Rust-`unsafe` visual escape hatch:** Pure SwiftUI drawing (`Shape`, `Canvas`, `Layout`, `Shader`, `Gesture`, animations) is first-class pure Stebe. Genuine OS/UIKit views (`UIViewRepresentable`) stay parked behind audited Swift adapter interfaces.
- **No embedded `journey` / `task` tap-script DSL:** Replaced by static `screenflow` verification (`pkg/verify` + ATL recovery) and compiler-derived runtime exploration.
- **No backward-compatibility migrations:** Pre-alpha; old dialects (`when`/`unless`, `component`, `export sheet`, `raw(...)`) are deleted in place.
- **No regexes in compiler or repo tooling:** All scanning and linting uses real lexers, CSTs, or typed ASTs.
- **Explicitly parked for later phases:** HTML-vs-Simulator browser renderer evaluation; UIKit representable adapters; accessibility golden-path L2–L3 tiers; App Store screenshots/videos/landing-page generation; automated demo playback; analytics/dwell instrumentation.
