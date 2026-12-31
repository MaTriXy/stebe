<!-- Written by AI on 2026.12.28 by model gemini 4 neon, compiled from maintainer-shared links and verified research ledger sources. -->
# Stebe Language Design Bibliography

This document records the primary inspirations shared by the maintainer and the academic, industrial, and open-source prior art researched while designing Stebe. Every entry was read directly from its primary source.

---

## 1. Maintainer-Shared Inspirations & Core Design Texts

### Agent-Native Programming Languages & Compiler Craft
- **Rich Sutton**, [*The Bitter Lesson*](http://www.incompleteideas.net/IncIdeas/BitterLesson.html) (2019) — Core framing for keeping Stebe views near-identical to SwiftUI so frontier models leverage their full training distribution rather than fighting an unfamiliar dialect.
- **Anomaly / Kit Langton / Dax Raad**, [**Blood**](https://github.com/anomalyco/blood) (`blood-lang.org`, 2026) — Reference bar for Stebe's repo layout, multi-package capability DAG (`caps: []` on pure rings), `blood-lint.json {"lexicon": true, "allow": []}`, `pkg/verify` (`Proof` lattice, `try_explore`, `verify.breaks` mutation gates), `std.Tape`, `@budget`, `blood bench`, single-owner IRs, and pre-alpha roll-forward discipline.
- **johnpyp (`@paxaral`)**, [Inline narrowable failure sets in Blood](https://x.com/paxaral/status/2137403497935216838) (28 Dec 2026) — Contrasts Rust's `thiserror` wrapper-enum boilerplate and `anyhow` type erasure against Blood's inline, narrowable `fails { ... }` failure sets; directly motivates Stebe's inline failure sets on `datastore` and `capability` operations alongside closed `failure` enums.
- **Anomaly**, [Blood repository checks](https://github.com/anomalyco/blood/blob/6162b39a0fb79f8cb1592a82b21f7e2a642530b7/apps/bdev/kaizen/verify_breaks.blood) and [lint regression comparison](https://github.com/anomalyco/blood/blob/6162b39a0fb79f8cb1592a82b21f7e2a642530b7/apps/bdev/ci/ratchet_diff.blood). Stebe runs Blood’s private-path scan and lint comparison directly. The Stebe repository checker adapts the per-file model mutation rule.
- **Anomaly**, [**Bloodshot**](https://github.com/anomalyco/bloodshot) (2026) — Pure deterministic `Scene<T>` architecture, `build` (fallible I/O) vs `draw` (pure, total, allocation-budgeted), lint-clean-by-construction algebraic types, `///` contract headers, and zero-drift verification.
- **Anomaly**, [**Tear**](https://github.com/anomalyco/tear) (2026) — Model-based testing over real compiled apps (`choices(w)`), deterministic simulation rings, seeded exploration, shrinking tapes, and honest distinction between sampling evidence and proof.
- **Anomaly**, [**blood-web**](https://github.com/anomalyco/blood-web) & [**Hex**](https://github.com/anomalyco/hex) (2026) — Pure data `View<Msg>` trees, TEA separation, and `needs`/`provide` capability boundaries without framework directives.
- **Anomaly**, [**Rune**](https://github.com/anomalyco/rune) & [**OpenTUI**](https://github.com/anomalyco/opentui) (2026) — Owned state `S` + pure rendering, `motion_gate` transition verification, and test-host rendering.
- **Ben Vinegar (Modem)**, [*How Coding Agents Read Your Code*](https://modem.dev/blog/how-coding-agents-read-your-code) (2026) — Directly motivates Stebe's ripgrep-clean keyword lexicon (`screenflow`, `designsystem`, `viewstyle`, `copydeck`, `datastore`, `capability`, `failure`, `appworld`, `sampledata`, `guarantee`, `application`) and 2–3 word domain-qualified exported symbol naming rules.
- **Armin Ronacher (`@mitsuhiko`)**, [*A Language For Agents*](https://lucumr.pocoo.org/2026/2/9/a-language-for-agents/) (9 Feb 2026) & [*A Language For Nobody*](https://lucumr.pocoo.org/2026/12/13/a-language-for-nobody/) (13 Dec 2026) — Do not depart everywhere at once; keep familiar syntax; greppable qualified names; explicit flow/effect context; deterministic tests; one command with one honest verdict; measure with real agents.
- **John Ousterhout**, *A Philosophy of Software Design* (2018) — Deep modules with simple interfaces, pulling complexity downward, avoiding shallow pass-through layers and duplicated representations.
- **Tim Peters**, [*The Zen of Python* (PEP 20)](https://peps.python.org/pep-0020/) — One obvious way to do it; explicit over implicit; flat over nested.

### Spatial Design-Code Canvases & Native Visibility
- **Paper** (`paper.design`) — Spatial review canvas inspiration for seeing the whole application at once, comparing iterations side by side, and leaving pinned visual feedback.
- **Contrast / rnx** (`contrast.dev/docs/spaces/design`) — Frozen live render trees with preserved node identity, geometry, and live token re-rendering across whole-app artboards.
- **PeachSim** (`peachsim.com/why`, Dec 2026) — Evidence of the cost of reimplementing Apple UI frameworks from scratch (~2.3M LOC), confirming Stebe's strategy of compiling to real native SwiftUI and anchoring captures from compiler-known identities instead of reimplementing UIKit/SwiftUI.
- **Play** (2025 Apple Design Award, shut down Apr 2026) — Cautionary prior art on native prototyping tools that stop short of being a single compiler-derived source of truth.

---

## 2. Academic & PL Research Foundations (Agent-Researched)

### Navigation, State Machines & Formal Verification
- **Rajeev Alur, Michael Benedikt, Kousha Etessami, Patrice Godefroid, Thomas Reps, Mihalis Yannakakis**, *Analysis of Recursive State Machines*, ACM TOPLAS (2005) — Basis for Stebe's Typed Orthogonal Recursive State Machine (**TORSM**) IR: polynomial `O(n θ²)` reachability and cycle analysis per sequential column without state-space flattening.
- **Rajeev Alur, Thomas A. Henzinger, Orna Kupferman**, *Alternating-Time Temporal Logic (ATL)*, JACM (2002) — Basis for Stebe's turn-based User-vs-Environment attractor check (`⟨⟨User⟩⟩◇recoverable`), which catches modal traps where escape depends on hostile network/server cooperation rather than user-controlled exits.
- **David Harel**, *Statecharts: A Visual Formalism for Complex Systems*, Science of Computer Programming (1987); **STATEMATE** (TOSEM 1996); **SCCharts** (PLDI 2014); **Michael Breen**, *Experience of Using a Lightweight Formal Specification Method for a Commercial Embedded System* (2004) — Documents the exact pitfalls of deep history, orthogonality, and implicit step semantics avoided by TORSM's explicit tree and single modal slot.
- **Kim G. Larsen & Bent Thomsen**, *A Modal Process Logic* (LICS 1988) — Basis for modal transition interfaces (`must ⊆ may`) and `guarantee ... offers ... direct` obligations.

### Effects, Capabilities, Row Types & Linearity
- **Gordon Plotkin & Matija Pretnar**, *Handlers of Algebraic Effects* (ESOP 2009; LMCS 2013) — Theoretical grounding for pure views with empty capability rows and scoped handlers.
- **Daan Leijen**, *Type Directed Compilation of Row-Typed Algebraic Effects* (POPL 2017, **Koka**) & *Structured Asynchrony with Algebraic Effects* (2017) — Row-typed events/effects and scoped async cancellation/revocation (replacing manual generation counters where possible).
- **Robert E. Strom & Shaula Yemini**, *Typestate: A Programming Language Concept for Enhancing Software Reliability* (IEEE TSE 1986); **λ_MVU** linear-resource UI proofs — Background for the checked programme boundary and affine `Draft<T>` commit and discard rules. See Blood’s [VerifiedUnit](https://github.com/anomalyco/blood/blob/v0.0.26/compiler/prove/verify_bir.blood) for the concrete ownership pattern.

### Comparative UI Languages & Architectures
- **Elm** (`0.19.x` / Road to 1.0, 2026) & **Roc** (`0.1.0`, Nov 2026) — Pure views over typed state, closed sum types for UI states, explicit effect values, and lessons on why stateful nested component trees collapse.
- **Xilem** (Raph Levien / Linebender) — Typed `ViewState`, generational identities, and structural memoisation.
- **SwiftUI** (Apple SDK 27 / Xcode 27.3) & **The Composable Architecture (TCA)** (Point-Free) — Structural/explicit view identity (`ForEach` keying), `Destination` state modelling, and controllable dependency worlds (`appworld`).
- **Slint** & **Lustre** — Declarative UI boundaries where host languages own business logic and views remain pure functions.
- **Martin Erwig & Eric Walkingshaw**, *The Choice Calculus: A Representation for Software Variation* (TOSEM 2011) — Variational typing and finite closed design-variant checking.

### Bidirectional Lifting & Incremental Compilation
- **J. Nathan Foster, Michael B. Greenwald, Jonathan T. Moore, Benjamin C. Pierce, Alan Schmitt**, *Combinators for Bidirectional Tree Transformations: A Linguistic Approach to the View-Update Problem* (TOPLAS 2007) & **Quotient Lenses** (ICFP 2008) — Theoretical model for `stebe lift` (`get`) and `stebe build` (`put`) over one shared `SwiftUIAppIR` with typed holes.
- **Salsa** (rust-analyzer) & **Matthew A. Hammer et al.**, *Adapton: Composable, Demand-Driven Incremental Computation* (PLDI 2014) — Content-addressed query facets, early cutoff via span-free semantic digests, explicit dependency recording, and incremental-vs-clean equivalence testing.
