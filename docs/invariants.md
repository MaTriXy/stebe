# Stebe Architecture Invariants and Review Bar

Status: normative. Written by AI on 2026.12.28 by model gemini-4-neon.
Subordinate to the live compiler (`stebe guide`, `stebe catalog --json`, `blood map`/`blood show`) and the maintainer's latest explicit steering.

Enforce rules with Blood types, `blood lint`, `verify.breaks`, and Blood-native repo checks first; keep prose here to locate single owners and guide review judgment.

## Single Owner Table

| Concern | Canonical Owner |
|---|---|
| Vision, shift-left rules, zero-stringly law | `AGENTS.md` |
| Naming lexicon, Modem discoverability, code style | `docs/style.md` |
| Defaults, trust boundaries, deliberate omissions | `docs/defaults.md` |
| Language surface, primitives, examples | `lang/LANGUAGE.md`, `stebe guide` (generated) |
| Diagnostics, codes, fixes, error docs | `stebe.core/diagnostic.blood` -> `docs/ERROR_CODES.md` |
| Lexing and keyword table | `stebe.core/lex.blood` (only keyword string compares -> `TokenKind`) |
| Lossless CST, immutable HIR, TORSM, IDs | `stebe.core/{cst,hir,torsm,ids}.blood` |
| Exhaustive IR traversal | `stebe.core/visit.blood` (one visitor/fold; zero hand-rolled clones) |
| Digests, cache keys, incremental facets | `stebe.core/digest.blood`, `stebe.core/facet_store.blood` |
| Static verification & mutation gates | `stebe.verify/` (Blood `pkg/verify`, `Proof<A>`, ATL recovery, `verify.breaks`) |
| Bidirectional `SwiftUI <-> Stebe` bridge | `stebe.swift/` + `tools/stebe-syntax` (pinned SwiftSyntax, shared `SwiftUIAppIR`) |
| SDK symbol-graph extraction & classification | `stebe.swift/sdk_surface.blood` |
| Craft/HIG/bloat policy & runtime probes | `stebe.rules/` (separate from Ring 0 soundness) |
| External format decoders (JSON, proto, CLI) | `stebe.driver/decode/` (only place wire-string DTOs exist) |
| Compiler-anchored capture & warm daemon | `stebe.driver/` + `swift/StebeCaptureRuntime/` |
| Spatial viewer, comments, copy lens, MCP | `stebe.viewer/` + `canvas/` |
| Repo invariants, DAG & drift checker | `tools/stebe-verify/` (Blood-native; no regex/shell duplication) |

## Core Invariants

1. **Strict onion dependency and Blood capability ceilings.**
   Every ring depends strictly inward: `stebe.core` (`caps: []`) <- `stebe.verify` (`caps: []` model core) / `stebe.swift` (`Fs, Process`) / `stebe.rules` (`caps: []`) <- `stebe.driver` (`Fs, Env, Process, Clock`) <- `stebe.viewer` (`Fs, Net, Clock`). Nothing in an outer ring may rediscover or mirror a fact owned by an inner ring.

2. **Stop instead of hacking; one owner per fact.**
   Never duplicate, mirror, or stack workarounds around another module's parser, resolver, walker, table, or invariant. Fix the root owner.

3. **Zero stringly typing and zero regexes.**
   Closed enums and nominal/interned IDs everywhere. No `kind: str`, `type: str`, `status: str`, `role: str`, or `op: str` outside `decode/`. No `"E_*"` or `"W_*"` literals outside `diagnostic.blood`. No prefix/suffix provider guessing (`Preview*`, `Mock*`), no hidden generated parameter names (`run_<req>`), no quoted world names, and zero regexes on source or structured data.

4. **Pre-alpha, zero backward compatibility.**
   Stebe has no external users. Delete old syntax, legacy dialects, dead passes, and obsolete docs in the same commit as their replacement. Never keep compatibility shims or dead fallback code.

5. **One canonical digest and incremental cache protocol.**
   No bespoke caches, sidecars, or truncated hashes outside `digest.blood` and `facet_store.blood`. Every digest is full 256-bit BLAKE3, length-framed, domain-separated, versioned, and span-free (source spans live in side tables). Invalidation follows real dependency reads (`Stage<R: Reads>`). Incremental builds must match clean builds byte-for-byte on every semantic output and diagnostic.

6. **Honest verification and mandatory mutation gates.**
   Never present `Bounded`, `Sampled`, or `Observed` as `Proved`. Never call `Proof.assert_ok()` for a compiler invariant that requires `Proved` (it accepts `Sampled`); match `Proof` exhaustively or call `assert_proved()`. Every compiler check and verification pass must have a `verify.breaks` planted mutant that fails it. Never execute unverified raw Swift effect holes during preview.

7. **Blood-native tooling and zero doc drift.**
   Write compiler, verifier, and repo tooling in Blood (keep shell wrappers minimal; zero Python in compiler/verifier). Generate `docs/ERROR_CODES.md`, `skills/stebe/SKILL.md`, `stebe guide`, and `stebe catalog --json` from compiler source and test them in CI for zero drift.

8. **No artificial line-count caps on compiler source.**
   Split or merge Blood compiler files by concept and ownership boundary, never to satisfy an arbitrary line limit.

## PR Review Checklist

Judge design first. Leave syntax, formatting, lexicon, and drift checks to `blood check`, `blood lint`, and the Blood repo verifier.

1. Does this add a second representation, walker, cache, or parser for a fact that already has an owner?
2. Does this introduce any stringly field, string dispatch, magic prefix/convention, or regex?
3. Does every new static check or verification rule have a `verify.breaks` planted mutant that fails with the expected diagnostic?
4. Does every new cache or incremental boundary use full 256-bit framed digests and pass incremental-vs-clean equivalence?
5. Are `///` docs, generated error docs, `stebe guide`, and `stebe catalog` updated in the same commit with zero drift?
6. Does the change make real native UI authoring simpler and closer to SwiftUI while preserving full expressiveness?
