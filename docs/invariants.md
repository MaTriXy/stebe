# Stebe Architecture Invariants and Review Bar

See [Stebe engineering principles](../PRINCIPLES.md) for the decisions behind these rules.

Status: normative. Written by AI on 2026.12.28 by model gemini-4-neon.
Subordinate to the live compiler (`stebe guide`, `stebe catalog --json`, `blood map`/`blood show`) and the maintainer's latest explicit steering.

Enforce rules with Blood types, `blood lint`, `verify.breaks`, and Blood-native repo checks first; keep prose here to locate single owners and guide review judgment.

## Single Owner Table

| Concern | Canonical Owner |
|---|---|
| Engineering principles | [PRINCIPLES.md](../PRINCIPLES.md) |
| What the compiler accepts and rejects for controls | [Control rules](control-rules.md) |
| Naming lexicon, Modem discoverability, code style | `docs/style.md` |
| Defaults, trust boundaries, deliberate omissions | `docs/defaults.md` |
| Language surface, primitives, examples | `stebe guide` (generated from `packages/core/src/guide.blood`) |
| Diagnostics, codes, fixes, error docs | `packages/core/src/diagnostic.blood` -> `docs/ERROR_CODES.md` |
| Lexing and keyword table | `packages/core/src/lex.blood` (only keyword string compares -> `TokenKind`) |
| Lossless CST, immutable HIR, proto contracts, IDs | `packages/core/src/{cst,hir,proto,ids}.blood` |
| Exhaustive IR traversal | `packages/core/src/visit.blood` (one visitor/fold; zero hand-rolled clones) |
| Digests, cache keys, incremental facets | `packages/core/src/digest.blood`, `packages/core/src/facet_store.blood` |
| Project admission and Swift emission authority | `packages/rules/src/check.blood` |
| Control sites, forwarding, row identity and availability | `packages/core/src/{availability,identity,editor_controls,availability_search}.blood` |
| Static TORSM verification & ATL recovery | `packages/verify/src/torsm.blood` |
| Bidirectional `SwiftUI <-> Stebe` bridge & iOS build | `packages/swift/src/{emit,lift,ios_build}.blood` + `tools/stebe-syntax` |
| SDK symbol-graph extraction & classification | `packages/core/src/{sdk_model,sdk_swiftui_table}.blood` |
| Craft/HIG/bloat policy | `packages/rules/src/craft.blood` |
| CLI driver, storyboard capture & optical redline | `packages/driver/src/main.blood` + `swift/StebeLayerExporter/` + `swift/OpticalRedline/` |
| Spatial viewer, comments, copy lens, live HTTP server | `packages/viewer/src/` + `canvas/` |
| Native stdio MCP server | `packages/mcp/src/` |
| Repo invariants, DAG & drift checker | `tools/repo-check/` |

## Core Invariants

1. **Strict onion dependency and Blood capability ceilings.**
   The core, verifier and rules have no ambient capabilities. Swift emission depends on the checked result in rules. The driver composes the command line, Swift toolchain, viewer and agent API. The compiler never imports the viewer. Package manifests specify the exact capability ceilings.

2. **Stop instead of hacking; one owner per fact.**
   Never duplicate, mirror, or stack workarounds around another module's parser, resolver, walker, table, or invariant. Fix the root owner.

3. **Zero stringly typing and zero regexes.**
   Closed enums and nominal/interned IDs everywhere. No `kind: str`, `type: str`, `status: str`, `role: str`, or `op: str` outside `decode/`. No `"E_*"` or `"W_*"` literals outside `diagnostic.blood`. No prefix/suffix provider guessing (`Preview*`, `Mock*`), no hidden generated parameter names (`run_<req>`), no quoted world names, and zero regexes on source or structured data.

4. **Pre-alpha, zero backward compatibility.**
   Stebe has no external users. Delete old syntax, legacy dialects, dead passes, and obsolete docs in the same commit as their replacement. Never keep compatibility shims or dead fallback code.

5. **One canonical digest and incremental cache protocol.**
   No bespoke caches, sidecars, or truncated hashes outside `digest.blood` and `facet_store.blood`. Every digest is full 256-bit BLAKE3, length-framed, domain-separated, versioned, and span-free (source spans live in side tables). Invalidation follows real dependency reads (`Stage<R: Reads>`). Incremental builds must match clean builds byte-for-byte on every semantic output and diagnostic.

6. **Honest verification and mandatory mutation gates.**
   Compare the effect of a real control with its declared contract. Require a working alternative alongside every planted failure. Never present `Bounded`, `Sampled`, or `Observed` as `Proved`. Never call `Proof.assert_ok()` for a compiler invariant that requires `Proved` (it accepts `Sampled`); match `Proof` exhaustively or call `assert_proved()`. Every compiler check and verification pass must have a `verify.breaks` planted mutant that fails it. Never execute unverified raw Swift effect holes during preview.

7. **Blood-native tooling and zero doc drift.**
   Write compiler, verifier, and repo tooling in Blood (keep shell wrappers minimal; zero Python in compiler/verifier). Generate `docs/ERROR_CODES.md`, `skills/stebe/SKILL.md`, `stebe guide`, and `stebe catalog --json` from compiler source and test them in CI for zero drift.

8. **No artificial line-count caps on compiler source.**
   Split or merge Blood compiler files by concept and ownership boundary, never to satisfy an arbitrary line limit.

## Changing the language

<!-- Written by AI on 2027.01.01 by model gpt-6.3-astra. -->

**What must survive the edit?** Start with a mistake in a real app. Hold the
product requirement fixed and change the layout. Both designs should compile.
Now break the behaviour without changing the words or the appearance. If the
compiler has enough information, it should point to the mistake. Otherwise say
what it cannot know. See the [control rules](control-rules.md) for worked cases.

**Who can answer that question?** Prefer a type that rules out the mistake.
For example, [Swift emission](../packages/swift/src/emit.blood) takes a
[checked programme](../packages/rules/src/check.blood).
When the answer depends on the whole flow, derive it once and let other tools
inspect the result. If the same defect keeps coming back in review, stop adding
exceptions and change the representation or move the decision to its owner.

**Which spelling should agents write?** Keep one canonical form. When two
spellings mean the same thing, compare automatic formatting with refusing the
alternative. When the choice changes which record gets written, require enough
information to decide. Never guess from a label.

**How do we know it helped?** For a syntax or diagnostic change, give fresh
agents the same unseen edit with and without the change. To judge Stebe itself,
use native SwiftUI as the comparison. Hold the model, brief, Swift store,
starting data and time budget fixed. Try the resulting apps against the same
user task. Compare completion, repairs, regressions and time to a working edit.
Keep failures in the comparison. A quicker edit that loses a draft fails.

Measure feedback separately. For a shared view edit, time the first preview
and the point when affected callers, checks and previews reflect that edit.
Report which checks ran. Compare with a clean build for correctness. Faster
agent edits and complete feedback across every affected screen are targets
until measured on the app in question.

## PR Review Checklist

Judge design first. Leave syntax, formatting, lexicon, and drift checks to `blood check`, `blood lint`, and the Blood repo verifier.

1. Does this add a second representation, walker, cache, or parser for a fact that already has an owner?
2. Does this introduce any stringly field, string dispatch, magic prefix/convention, or regex?
3. Does every new static check or verification rule have a `verify.breaks` planted mutant that fails with the expected diagnostic?
4. Does every new cache or incremental boundary use full 256-bit framed digests and pass incremental-vs-clean equivalence?
5. Are `///` docs, generated error docs, `stebe guide`, and `stebe catalog` updated in the same commit with zero drift?
6. Does the change make real native UI authoring simpler and closer to SwiftUI while preserving full expressiveness?
