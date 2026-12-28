# Apple Reminders Ergonomic and Compiler-Gap Report

Written by AI on 2026.12.28 by model DeepSeek V4.1 Flash (implementation sub-agent) from direct work on `examples/apple_reminders/` against the Blood 0.0.25 compiler at commit `b389da8`.

These are general failure classes hit while building a realistic multi-module Reminders rewrite, not one-off workarounds.

## 1. Contract declarations are parsed but not validated or lowered

`import proto "reminders.proto";`, `export sampledata ... from "default_reminders.textproto";`, capability/store `needs`, and `appworld seed:` are represented in the HIR, but the driver only loads `.stebe` files and never validates or emits them. `E_PROTO_CONTRACT` and `E_DANGLING_SAMPLE_REF` are registered diagnostics that no pass emits. `stebe build` emits only copy decks, SwiftUI views, and flow-machine shells: a module containing only a `designsystem` or a `datastore` becomes an empty Swift file with just `import SwiftUI`, and views reference design tokens and domain types that are not emitted anywhere in the bundle.

For a realistic app we had to keep `RemindersStore.swift` as a separate pure-Swift file and typecheck it by hand (`xcrun swiftc -typecheck`), because the compiler neither generates nor wires store protocols, adapters, proto records, or token types into the emitted Swift. A successful `stebe build` therefore looks clean while its Swift output is not a self-contained compilable app.

## 2. `stebe lift` preserves typed-hole count but loses contracts and control wiring

Lifting emitted SwiftUI back with `stebe lift` reports **0 typed holes**, yet the lifted `.stebe` is not semantically equivalent and fails `stebe check`:

- The emitter turns `Button(Copy, emit: E)` into `Button(Copy, action: { onEmit(.E) })`. The lifted expression writes that closure back as an opaque call argument (`action: { onEmit(.E) }`), which the Stebe view parser cannot parse as a value expression and which cascades into hundreds of `E_PARSE` diagnostics.
- The generated `enum Event` and `onEmit` closure are ignored by the SwiftSyntax extractor, so the lifter cannot reconstruct `emits { ... }` declarations or `emit:` wiring.
- Modifier trailing closures are dropped by `tools/stebe-syntax`: `.toolbar { Button(...) }` lifts as a bare `.toolbar` with no children, losing actions and corrupting brace balance in the lifted file.
- `TextField(..., purpose:)` is skipped by forward emission and not restored on lift, so the lifted file fails `E_MISSING_INPUT_PURPOSE`.
- `if`/`switch` bodies are lifted as flattened node-name strings rather than structured Stebe view AST nodes.

General class: the bidirectional bridge is lossless for simple leaf calls but not for control-event wiring, modifier closures, or input metadata. A zero-hole verdict alone does not prove a faithful round-trip.

## 3. Failure-arm targets are dropped from screenflow parsing and ATL reachability

In `call ... { Err(.case) -> become state; }`, the parser records the handled failure name but discards the `Err` branch's `TransitionEffect`. Consequences:

- Error recovery states reachable only through failure transitions are absent from the reachability graph. `stebe map` does not show their edges, and TORSM/ATL verification never visits them, so `E_DEADLOCK_STATE` cannot detect a hostile-network trap located in an error state.
- During our mutation proof, turning `deleteOffline` into a network-only trap produced no diagnostic because the state was considered unreachable; only trapping a user-reachable state (`completed`) triggered `E_DEADLOCK_STATE`.
- Guarantee checking scans every declared state regardless of reachability, so guarantees over unreachable error states pass without evidence that any user can reach them.

General class: verification is only as sound as the transition graph lowering, and discarding failure edges makes error-path verification silently vacuous.

## 4. Incomplete SwiftUI expression and modifier surface blocks idiomatic views

The view expression parser supports only literals, identifiers, member paths, bindings, keypaths, dot shorthand, and calls. It rejects or misparses array literals (`LazyVGrid(columns: [...])`), closure arguments (`action: { ... }`), binary operators, and ternaries. The SDK modifier classifier also fails closed on common pure SwiftUI modifiers (for example `.tag`, `.listRowBackground`, `.scrollIndicators`), rejecting them with `E_UNCLASSIFIED_SDK_MODIFIER`.

To keep the app check-clean we used `Grid` with explicit `GridRow`s, dropped `Picker` tags, and avoided standard list styling APIs. This pushes authors away from SwiftUI training priors, contrary to the bitter-lesson parity goal.

General class: a partial whitelist for both expressions and modifiers turns valid SwiftUI into compile errors and forces unnatural view constructions.

## 5. Design-system token namespace, contrast model, and unchecked categories

- All token categories share one flat namespace: `color flag` and `icon flag` collide, as do `surface card` and `radius card`, requiring artificial renames (`flaggedInk`, `warningInk`, `cardRadius`).
- The WCAG check compares every `color` token's Light value against pure white and its Dark value against pure black, not against the declared surface tokens it is actually paired with. Light semantic colours such as `onAccent` cannot be declared as `color` at all, and subtle fills cannot either.
- We had to move `onAccent` and backgrounds into the `surface` category, which is never contrast-checked. The check therefore encourages moving tokens into an unchecked bucket rather than proving real foreground/background pairs.

General class: token namespace and contrast validation do not match how semantic colour systems are authored, creating false failures and an escape hatch that bypasses contrast checking.

## 6. Copydeck parameters and plurals are parsed but not lowered or validated

`openCount(count: Int) = { one: "..."; other: "..."; };` parses cleanly, but emitted Swift is a literal string containing `{count}` with no interpolation or plural selection, and `copy_catalog.json` stores only the `other` template. There is no check that `{count}` placeholders match declared parameters or that plural entries have both branches.

General class: typed copy syntax is ahead of its codegen, so parameterised copy compiles while producing non-localised literal placeholders.

## 7. Declaration grammar has sharp type-parsing edges

`parse_type_text` treats `?` as a terminator, so optional/protocol/function type spellings in query returns, view inputs, and parameters are cut off and leave stray tokens that misparse subsequent declarations. Arrow/optional/generic combinations only work in the narrow shapes exercised by existing examples. We removed an optional query result (`ReminderList?`) purely to keep the declaration parser stable.

General class: type declarations are parsed as loose token runs with ad hoc stop sets rather than a typed grammar, so legitimate Swift-style types fail unpredictably.

## 8. Semantic resolution and type checking are largely unimplemented

A temp probe replacing `ReminderCopy.smartToday` with `ReminderCopy.notAKey` still returned `0 errors, 0 warnings`. `E_UNRESOLVED_SYMBOL`, `E_PRIVATE_SYMBOL`, `E_MODAL_COLLISION`, `E_STALE_REQUEST_REPLY`, `E_INCOMPLETE_PALETTE`, `E_UNKNOWN_SDK_MODIFIER`, and several other registered diagnostics have no emitting pass. Store call arity/types, token references, copy keys, and screenflow transition events are not checked against their declarations.

General class: the diagnostic registry and generated `ERROR_CODES.md` advertise more guarantees than the compiler currently enforces; clean `stebe check` output means only the implemented subset passed.

## 9. Formatter only re-indents lines

`stebe fmt` walks lines, trims them, and inserts indentation from brace balance. It does not canonicalise token spacing, inline brace placement, semicolon layout, or line wrapping, and it passes through anything whose tokens do not error. Two textually different programs with different spacing can both be "formatted", weakening the claim of one canonical layout.

General class: a line-indentation pass is not a CST formatter; `fmt --check` is closer to an indentation check than canonical source formatting.
