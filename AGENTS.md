# Stebe

Stebe is a programming language and compiler for building exceptional native iOS user interfaces with coding agents, paired with a spatial visualisation product built downstream of it.

The system is structured like an onion with a strict one-way dependency:

1. **Stebe the language** makes entire classes of agent mistakes impossible to express or impossible to compile. It stands alone and delivers full value even with no viewer installed.
2. **Stebe the visualisation product** exploits what the compiler already knows to give humans and agents complete visibility and control over the whole application. It never rediscovers or duplicates anything the language already knows.

## Route & Ground Truth

- **Architecture, owners & PR bar:** [docs/invariants.md](docs/invariants.md)
- **Naming, Modem discoverability & keywords:** [docs/style.md](docs/style.md)
- **Defaults, TCB & deliberate omissions:** [docs/defaults.md](docs/defaults.md)
- **Research bibliography & inspirations:** [docs/BIBLIOGRAPHY.md](docs/BIBLIOGRAPHY.md)
- **Generated references:** run `stebe guide`, `stebe catalog --json`, `blood map`, and `blood show` instead of trusting prose inventories.

**AI-written caveat:** This repository and its documentation are agent-written and do not always capture human intent faithfully. Never overfit to a point-in-time spec or markdown doc. Check live compiler output, read the maintainer's latest explicit steering, and keep every decision aligned with this vision, the `engineering` skill, and the original Stebe voice notes (23 December 2026). If a principle blocks a better outcome, tell the maintainer what it prevents with a concrete example and recommend the smallest change.

---

## Part 1: Stebe the language

### Shift left

Whenever an agent makes a mistake, identify the general class of failure and work backwards to the earliest point it can be prevented:

1. Eliminate the decision entirely.
2. Design the language so incorrect programmes cannot be expressed.
3. Reject incorrect programmes during compilation.
4. Derive and verify the relevant behaviour automatically.
5. Give the agent enough precise information to correct its own work.
6. Involve the human where genuine product judgement is required.

Before writing a UI test, integration test, linter, prompt, or doc rule, stop and ask why the guarantee is not already a property of the language. Apply the same rule to Stebe itself: never allow two parts of the compiler to hold independent representations of the same fact.

### Bitter-Lesson SwiftUI parity & full expressiveness

- Writing Stebe views must stay as close as possible to native SwiftUI (`struct X: View`, `Shape`, `Canvas`, `Layout`, `Gesture`, animations, native controls) so coding agents ride their SwiftUI training priors instead of fighting an invented dialect.
- Authors must be able to write virtually anything SwiftUI can express, with distinctive identity (never an Apple Settings monoculture) and **zero Rust-`unsafe` escape hatches**. Pure visual drawing and motion stay pure with zero capabilities in scope; business logic, persistence, sync, and OS IO stay in pure Swift behind typed `datastore` and `capability` interfaces.
- Bidirectional `SwiftUI <-> Stebe` compiler codegen (`stebe lift` and `stebe build`) is a first-class compiler feature so any existing SwiftUI app can be oneshot-converted into `.stebe` with explicit typed holes where contracts are missing.

### Zero stringly typing & zero regexes (normative)

A string is data. It never names behaviour, type, state, route, error, capability, identity, copy key, icon, token, or compiler node.

1. **No string dispatch or inference.** Never compare, switch, prefix/suffix-match, parse, or infer a compiler rule, AST node, type, transition, provider, error, action, route, or identity from a string. Keyword lexing and boundary format decoders are the only exceptions, and they immediately produce closed enums or nominal IDs.
2. **No magic conventions.** No `Preview*`/`Mock*` provider prefixes, no `run_<request>` generated parameter names, no quoted world labels. Declare fields and enum cases explicitly.
3. **Closed enums and nominal types.** App failures are closed enums (`failure`); compiler diagnostics are one closed `DiagnosticCode` enum generating docs and fixes; entity IDs are nominal (`Id<T>`/`<Record>.ID`); copy, tokens, and icons are typed symbols.
4. **Zero regexes** on source code, structured data, or compiler/verifier tooling.

### Pre-alpha, roll forward

Stebe has zero external users. Do not build backward-compatibility shims or migration guards. Delete old syntax, dead passes, and obsolete docs in the same commit as their replacement, and sweep callers and examples in place.

---

## Part 2: Stebe the visualisation product

The compiler that builds your application also builds its design environment, deterministically on every build with zero drift.

- **See the whole application:** Every screen, stacked state, interaction, and transition is visible at once from the compiled programme, using the real design system, native iOS rendering, and coherent sample worlds.
- **Give agents the same visibility:** Plain-text maps, signatures, blast-radius injection, cached MCP queries with PNG captures, and structured layout findings let agents reason locally without scanning thousands of lines.
- **Design through iteration:** Support design alternatives, compiler-derived semantic before/after comparisons, direct copy editing with git-tracked locks, compiler-anchored spatial comments, and per-agent-turn commit lineage tying every visual snapshot to human steering and feedback.
- **Derive once, use everywhere:** The visualisation product consumes compiler knowledge and never rediscovers element identity, transitions, or contracts from screenshots or text heuristics.

---

## Judge the result

Work backwards from someone building and using a real native app. Verify the actual outcome, never a proxy. Be honest about what is `Unrepresentable`, `Proved`, `Bounded`, `Sampled`, `Observed`, or human judgement.
