# Stebe Naming, Lexicon, and Style

Status: normative. Written by AI on 2026.12.28 by model gemini-4-neon.
Grounded in Ben Vinegar's [How coding agents read your code](https://modem.dev/blog/how-coding-agents-read-your-code) (Modem, July 2026) and Blood's naming lexicon (`blood guide naming`, `blood guide style`).

## Core Principle: Ripgrep-First Discoverability

Coding agents navigate repositories with `rg` over source text and filenames. Every keyword, exported type, file, and definition must be an unambiguous search address:

1. **Two to three domain-qualified words for exported symbols.** Single generic words collide across hundreds of files (Modem measured 61% uniqueness at 1 word vs 88 to 96% at 2 to 3 words). Name exported views, flows, failures, and IDs specifically (`TaskListView`, `TaskEditorScreenflow`, `SaveTaskFailure`, `FieldTaskID`), never bare `ListView`, `State`, `Error`, `Data`, `Item`, or `Helper`.
2. **One spelling per concept.** Never call the same thing a `machine` in compiler docs and a `flow` in source, or `org` in one file and `customer` in another.
3. **No barrels, no wildcard imports, no import aliases.** Every reference resolves to one unambiguous declaration.
4. **One-line `///` contract directly above every exported definition.** That is the exact line where `rg` lands. `stebe catalog --json` indexes those `///` lines directly.
5. **Document deliberate omissions.** Grep cannot find code that does not exist; record intentional non-features and defaults in `docs/defaults.md`.
6. **Name tests 1:1 after the source file they cover** (`foo.blood` -> `foo_tests.blood`).

## Canonical Stebe Language Vocabulary

View declarations stay **verbatim SwiftUI** (`struct TaskListView: View`, `Shape`, `Layout`, `ButtonStyle`, `ViewModifier`) so coding models ride their SwiftUI training priors directly.

Non-view top-level keywords use distinct, ripgrep-clean names that do not collide with Swift, Blood, or ordinary English identifiers:

| Keyword | Role | Replaces |
|---|---|---|
| `module` | Acyclic explicit file namespace | `module` |
| `struct X: View` | Pure SwiftUI-verbatim view (`Shape`, `Layout`, `ButtonStyle`, `ViewModifier`) | `component`, `sheet`, `variant` |
| `screenflow` | Typed hierarchical navigation & state machine (sole stateful UI unit) | `flow`, `machine` |
| `designsystem` | Checked design tokens (colours, type, spacing, radii, strokes, icons, motion, palettes) | `tokens`, `palette`, `motion` |
| `viewstyle` | Reusable visual role composing tokens, layout intent, and hierarchy | `role` |
| `copydeck` | Typed UI copy with simple parameter interpolation and optional `one`/`other` plural | `copy` |
| `datastore` | Observable domain state queries and write commands/requests | `store` |
| `capability` | External OS or IO interface (Clock, Persistence, Network, ImageLoader) | `service` |
| `failure` | Closed typed error enum returned by commands and requests | bare `fails { name }` |
| `appworld` | Deterministic binding of capabilities/datastores plus validated `.textproto` seed | `world`, `provide` |
| `sampledata` | Schema-validated `.textproto` fixture binding | `sample` |
| `guarantee` | Declarative product obligation checked across matching invocations (`offers`, `shows`, `preserves`) | `require` |
| `application` | Thin composition root naming the root `screenflow` and `appworld`s | `app` |

### View Grammar Rules
- Use SwiftUI `if`, `if let`, exhaustive `switch`, `ForEach`, `NavigationLink(value:)`, native controls, and standard modifier chains.
- Legacy `when`/`unless`, `component`, `export sheet`, `raw(...)`, and `journey` blocks are removed.
- Presentation (`present sheet`, `present alert`, `present confirmationDialog`, `present popover`, `present fullScreenCover`) lives at the `screenflow` call site, never as a separate view declaration kind.

## Blood Compiler Code Style

Follow `blood guide naming` and `blood guide style` with `blood-lint.json` (`{"lexicon": true, "allow": []}`):
- `snake_case` for files, functions, and fields; `UpperCamelCase` for types and enum variants; `kebab-case` for workspace member folders.
- Explicit `pub` and `priv` on all new items and struct fields.
- Closed operation verbs: `as_*` borrows, `to_*` copies owned, `into_*` consumes, `from_*` constructs/validates, `is_*`/`has_*`/`contains` predicates.
- Spell out `Options`, `Config`, `Context`, `Error` (never `Opts`, `Cfg`, `Ctx`, `*Err`).
- Place `@budget` assertions on private test wrappers around hot pure leaves so production leaves remain inlinable.
