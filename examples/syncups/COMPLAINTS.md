# SyncUps Stebe Ergonomics & Gap Report

Written by AI on 2026.12.28 by model DeepSeek V4.1 Flash, from building the
multi-module SyncUps rewrite in this directory against the live compiler and
`stebe lift`. Every item below is a general failure class, not a SyncUps-only
quirk. Ordered roughly from correctness-critical to ergonomic.

## 1. `call` transition arms lose their continuation effects

**Class:** The transition IR keeps only a single string `ok_target` for
`Become`/`Stay`/`Return`, and drops every `Err(...)` continuation effect and
every non-Become `Ok` effect (`push`, `present`, `discard`, ...).

Minimal example:

```stebe
at ready {
    show ListView() {
        Refresh -> call Store.refresh() {
            Ok -> stay;
            Err(.offline) -> become offlineState;
            Err(.timeout) -> become timeoutState;
        };
    }
}
```

**Observed:** `offlineState` and `timeoutState` are neither reachable in TORSM
BFS nor represented as edges in `map.txt` / emitted machines, because only the
`Ok` target (and only if it is `Become`/`Stay`/`Return`) is stored. `Ok -> push
Recording()` is silently discarded as a transition target.

**Impact:** Failure-recovery states cannot be verified as reachable, and the
modal/ATL proof reasons about a smaller transition system than the source code.
This makes recovery proofs optimistic rather than sound.

**Smallest fix:** Store a closed `CallArmOutcome` (`Ok(target)`, or
`Err(case -> target)` for each case) in `TransitionEffect.Call` and feed every
arm into reachability, ATL recovery, `map`, emission, and the explorer.

## 2. ATL recovery ignores hostile failure continuations and flags real call-only states

**Class:** `verify_screenflow` treats `Call` edges as never contributing to the
user-winning set and checks only direct user-controlled `Stay`/`Return`/`Push`/
`Discard`/`Present(cancel)` transitions.

Minimal example: a state whose only button calls a datastore operation with
explicit `Err -> stay` / `Err -> become recoverable` arms is reported as
`DeadlockState` even though every failure arm keeps the user in control.

**Observed:** To make the verifier pass, SyncUps flows needed an extra
user-controlled transition (e.g. a discard/cancel/stay button) in states that
are naturally call-only. That is a workaround, not the product design.

**Smallest fix:** Combine #1 with the ATL fixpoint: a user action is winning if
all of its outcomes (including every `Err` arm) stay in the winning set. A call
whose failure arms are winning should count as user-forced recovery.

## 3. `stebe build` emits view shells, not an executable screenflow

**Class:** `render_swift_file` emits each `screenflow` as a stub
`<Name>Machine` with only a `Phase` enum (and no transitions, no rendered
view, no modal slot, no call execution, no draft/effect binding).

Minimal example: any `screenflow` with a `show View() { Event -> call ... }`
emits a `Machine` type that has no `show`, no `onEmit`, and no call wiring.

**Impact:** The "compile to SwiftUI" layer currently proves syntax/views only;
running the generated app cannot execute its state machine, so whole-app
onion proofs stop at the view boundary.

**Smallest fix:** Emit a real `@Observable`/`@MainActor` screenflow runtime
from the same TORSM transition table: current phase, rendered view switch,
modal presentation slot, scoped async call task with ticket cancellation, and
draft commit/discard discharge.

## 4. Emitted Swift references undeclared design/runtime symbols and loses zero-arg calls

**Class:** View emission is not self-contained and can emit invalid SwiftUI.

Concrete cases:

- `designsystem` tokens and `viewstyle` declarations are lowered into `FileIr`
  but never rendered into Swift (`SyncUpDesign.m`, `SyncUpRowTitleStyle` are
  referenced but undefined). There is no emitted `Color(stebeHex:)` extension,
  `.stebeSemanticAnchor` modifier, or `StebeUnresolvedPlaceholder` support file.
- A control with zero arguments loses its parentheses: `Circle()`, `Spacer()`,
  and `ProgressView()` render as bare `Circle`, `Spacer`, `ProgressView`
  identifiers/types.
- `Shape`/`Layout`/`ButtonStyle`/`ViewModifier` bodies are emitted as
  `public var body: some View` instead of `path(in:)`, `sizeThatFits`/
  `placeSubviews`, `makeBody(configuration:)`, or `body(content:)`. SwiftUI
  rejects the conformance.
- `copydeck` plural/parameter entries emit a function returning the literal
  `other` template (`"{count} sync-ups"`) with no interpolation or plural
  selection; `copy_catalog.json` also drops parameter/plural metadata.

**Smallest fix:** Emit a support file for tokens, viewstyles, `Color(stebeHex:)`,
capture anchors, and hole placeholders; always emit call parentheses; emit
conformance-correct methods (`path(in:)`, `sizeThatFits`, `makeBody`, etc.) or
reject unsupported conformance bodies at check time; generate a real copy
formatter from the same parameter/plural IR.

## 5. `stebe lift` round-trip is structurally lossy and can produce unchecked `.stebe`

**Class:** The CLI lift path re-parses rendered Swift through SwiftSyntax, but
loses contracts and emits syntax the Stebe parser cannot re-check.

Observed on the emitted SyncUps app:

- `.stebeSemanticAnchor("...")` modifiers remain in the lifted `.stebe` even
  though the direct `FileIr` lift path strips them (the CLI path exercises the
  SwiftSyntax JSON decode path).
- `emits { ... }` is replaced by `let onEmit: (Event) -> Void` and `Button(..., action: { onEmit(.X) })`
  arguments that the Stebe parser rejects inside call arguments.
- `TextField(..., purpose:)` loses its `purpose`, so the lifted file fails
  `stebe check` with `E_MISSING_INPUT_PURPOSE`.
- Modifier trailing closures (`.toolbar { ... }`, `.swipeActions { ... }`) lose
  their children in the SwiftSyntax extractor.
- `if`/`else` view expressions are captured as one raw control-name string
  instead of a structured `ViewExpr.If`, so the lifted file is not equivalent
  AST-wise and is not cleanly re-parseable.
- Lift reports `0 typed holes` even when it has dropped `emits`, `purpose`,
  toolbar contents, or non-view declarations (designsystem, copydeck,
  datastore, screenflow, failure, guarantee, appworld). Hole accounting does
  not flag those lost contracts.

**Smallest fix:** Lift modifier trailing closures and `IfExprSyntax` properly,
map `onEmit(.Event)` back to `emits {}` and `emit: Event`, preserve `purpose:`
and conformance method bodies, and count every dropped contract as a typed
hole. Make the lifted output pass `stebe check` before reporting success.

## 6. View expression grammar cannot express ordinary Swift expressions

**Class:** `parse_view_value_expr` supports identifiers, member paths, calls,
literals, bindings, keypaths, and holes, but no binary operators, comparisons,
unary minus (beyond a small skip), ternary, ranges, closures, or arithmetic.

Minimal examples that do not parse as intended:

```stebe
if count > 0 { Text(...) }
Slider(value: $minutes, in: 5...30)
Text(elapsed + remaining)
```

**Workaround used:** Precompute booleans and formatted strings as view inputs
(`let hasMoreSpeakers: Bool`) or flow/domain fields instead of writing the
natural SwiftUI expression.

**Smallest fix:** Parse a typed expression grammar for Swift-like literals,
binary operators, ranges, and function calls, lowering it to a closed
`ViewValueExpr` enum instead of falling through to `Unknown` and skipping
tokens.

## 7. Parser silently skips or ignores constructs, so mistakes pass `check`

**Class:** Several parser branches skip unknown or unsupported tokens without
emitting a diagnostic:

- `show View(args)`, `push Flow(args)`, `present ... Flow(args)`, and
  `call Store.op(args)` discard their argument lists; no check ties them to
  declared parameters or types.
- `present alert/sheet` bodies are scanned only for a raw `cancel` keyword;
  modal actions and their effects are not parsed.
- `enum` declarations are skipped entirely; `func` bodies and non-`body` `var`
  bodies inside view structs are skipped; `@FocusState` and other attributes
  are accepted but not emitted as attributes.
- `on enter <state>` before the state is declared is silently dropped (the
  parser searches the existing state list and does nothing if not found).
- `Failure` enum cases with payloads cannot be expressed; the parser takes only
  identifier names and ignores associated data.

**Impact:** Invalid or mistyped code can pass `stebe check` and then fail in
`swiftc` or, worse, compile with a silently missing transition/property.

**Smallest fix:** Fail closed with `E_PARSE`/`E_UNSUPPORTED_SYNTAX` for anything
not represented in the IR. Parse arguments and modal bodies into typed nodes;
never drop tokens silently. Add associated-value payloads to `failure`.

## 8. Cross-reference and type checking is mostly name-absent

**Class:** `stebe check` validates some structural rules, but many references
are never resolved:

- Copy keys (`SyncUpCopy.typo`), design tokens (`SyncUpDesign.typo`),
  viewstyles (`TypoStyle`), view inputs, event-to-collection bindings, and
  provider names in `appworld` are not checked for existence. `UnresolvedSymbol`
  and `PrivateSymbol` diagnostics exist but are not emitted for these paths.
- Cross-module imports are checked only for module existence and cycles; symbol
  visibility/import wiring is not resolved per module.
- `datastore`/`capability` `needs {}` declarations and child `screenflow`
  `needs {}` lists are not checked against `appworld` providers; only the root
  flow's needs are checked.
- `sampledata` and `import proto` files are never read or schema-validated;
  `InvalidProtoContract` and `DanglingSampleReference` are never raised.
- `guarantee` checks only `offers`: `shows`, `preserves`, and `enters` are
  parsed but ignored, `direct` access mode is not enforced, and the `offers`
  check only asks whether the event name appears anywhere in a summarized
  view body (not whether it is directly reachable or bound to a row).

**Smallest fix:** Resolve every reference through a real symbol table per
module (tokens, copy keys, styles, params, providers, flows, proto messages)
and emit the existing closed diagnostics. Validate `needs` on every flow and
datastore, not just the root. Verify each guarantee kind against actual view
controls/access paths/operations, not name presence.

## 9. Design-system and copydeck checks are partial

**Class:** Design checks cover some invariants but not the ones the docs imply:

- Colour contrast compares each declared colour only against pure `#FFFFFF`
  (light) and `#000000` (dark), not against the paired `surface`/background
  token it will actually sit on; `surface` tokens are not contrast-checked at
  all.
- `type` tokens are arbitrary identifier strings (no check that they map to a
  real SwiftUI type style/scale); `icon` tokens are not checked against SF
  Symbols; `IncompletePalette` is never emitted.
- `copydeck` templates are not checked for placeholder/parameter agreement or
  required plural branches; duplicate keys are not rejected.

**Smallest fix:** Check colour pairs against the declared surface/foreground
combinations actually used by views (or require explicit background pairing),
validate type/icon tokens against the SDK surface model, and typecheck copy
template placeholders against declared params/plural forms.

## 10. Verification and CLI gaps

**Class:** The incremental facet store and some proof artefacts are
implemented in the core library but not wired into the CLI or proof output.

Observed:

- `stebe check`, `stebe build`, and `stebe fmt` call `compile_program`
  directly each invocation; there is no warm CLI cache, so cold/warm timing
  differences are only OS page-cache effects (see measurements in the final
  report).
- `stebe build` does not run `swiftc -typecheck` on emitted Swift; emitted
  Swift can be structurally emitted yet fail to compile.
- `ModalCollision`, `StaleRequestReply`, `VerificationBounded`, and several
  other registered diagnostic codes are not emitted by the current verifier.
- The parser accepts `proto` imports and `.textproto` sample declarations but
  never checks the fixture.

**Smallest fix:** Wire the existing `FacetStore` into the CLI with an explicit
cache directory and `--clean` flag; add an optional `--typecheck` build gate
for emitted Swift; implement or remove unemitted diagnostics so the error code
registry stays honest.

## 11. Formatter fidelity

**Class:** `stebe fmt` is a line-based brace-depth indenter using the lexer
only for brace balance. It does not normalise spacing inside lines, split or
join multiline expressions, align modifier chains, or canonicalise semicolons.
It is idempotent, but many semantically identical styles remain distinct
canonical forms.

**Smallest fix:** Format from the lossless CST token stream (spacing rules per
token pair, consistent modifier-chain indentation, one declaration per block)
while preserving comments and string literals verbatim.
