# A type system for the interface a person gets to use

<!-- Written by AI on 2026.12.26 by GPT-6.3 Astra. -->

**Design proposal.** The current compiler accepts the language in [LANGUAGE.md](../LANGUAGE.md). The [worked programme](syncups.md) uses the proposed syntax. These are separate decisions from which language implements the compiler.

## The question that decides the design

What may a component change without asking its callers?

A component designer should be able to replace a list with a grid, split a form into steps or change an animation. Every caller should keep the same subject, information, possible decisions, effects and return contract unless the change explicitly alters one of them.

A view that renders nothing never emits a forbidden event. It can therefore pass a conventional type check of the form `State -> UI<Event>`. For a UI language this is half a type. We also need to know what a person is guaranteed to see and be able to do. This is the difference between permitting a transition and requiring it to be offered. It is related to [modal transition systems](https://vbn.aau.dk/ws/portalfiles/portal/16110003/CONCUR2007withappendix.pdf) and [input/output interface refinement](https://web.cs.wpi.edu/~heineman/html/teaching_/CS562/p109-de_alfaro.pdf). The UI-specific work lies in relating those transitions to the actual presentation and the object under the user's finger.

## Two units of composition

A **view** is a pure expression. Given values and a presentation environment, it produces a native view tree with typed events at its controls. An event declaration describes its payload and the circumstances in which it is offered. A child view's events are handled or explicitly forwarded, just as a function uses the return value of another function. An event cannot execute arbitrary Swift. A built-in editing control can update only its bound provisional field. The system can execute the same view any number of times without triggering business work.

A **flow** is a typed function that can wait for a person, a child flow or a service reply. It owns state and work for the lifetime of an invocation. Its signature says what it receives, which capabilities it uses and what it can return. Its body is the executable control flow. Every waiting point has a presentation. Each branch has a typed continuation. The compiler can check each definition in isolation against the signatures it imports. Targets resolve statically, including all alternatives of a closed choice. Arbitrary computed jumps and hidden closures would lose the property.

```stebe
flow PickMember(members: [Member]) -> Option<Ref<Member>> {
    show MemberList(members) {
        Pick(member) -> return Some(member.ref);
        Cancel -> return None;
    }
}

view MemberList(members: [Member]) emits {
    Pick from members;
    Cancel;
} {
    List(members) { member in
        Button(member.name, emit: Pick);
    }
    .toolbar { Button(words.cancel, role: .cancel, emit: Cancel); }
}
```

A parent can `push PickMember(members)` or `present sheet PickMember(members)` and match `Some(member)` and `None`. Neither parent can reach into the child and change which selection it returns. A non-Unit flow must explain the result of Back or a system dismissal. The single cancellation event above supplies that result. A plain Unit flow with no outstanding work can return directly. A root has no parent to return to.

**The distinction earns its cost.** Reuse a view for the same presentation with different consequences. Reuse a flow for the same decisions with different callers. A caller that wants to change an operation changes its own handling of a typed result. It cannot pass a replacement bag of controls into a shared flow. An onboarding flow and a subsequent settings flow can call the same schedule chooser. The step that collects experience belongs to the caller that lacks it. There is no `isOnboarding` flag in the chooser.

## What the compiler checks at a boundary

Let a context be a legal combination of input cases, ownership state, current subject bindings, entry arguments and supported presentation variants. For each context, check

```text
required operations ⊆ enabled operations ⊆ permitted operations
required facts      ⊆ displayed facts
```

Apply the first test at the view boundary to **events** and at the product boundary to **the resulting operations and operands**. The proposed checks have the following rules.

* A declaration in `emits` is a promise of availability and a restriction on authority. Unguarded events are required throughout the applicable ready state. A conditional event is required where its guard holds and forbidden elsewhere. A pending operation has its own state. The compiler derives its allowed actions from the operation's suspension policy.
* The row form `Pick from members` quantifies over each item presented by that collection. Only a control in that row can originate the event. The event payload is an immutable element of that collection. An entity snapshot carries a resolved `.ref` and, when declared, a revision. A plain value element carries no such authority. The compiler binds the row by stable key when it presents the control. Keys must be unique within the collection. Zero rows generate zero row obligations. A collection being permanently empty cannot establish a product requirement about actually selecting a person.
* At a control the compiler records the source binding, enclosing guards, enabled condition, mode of access, event constructor and its target. A label, neighbouring button or matching string contributes no authority. A native menu, swipe and direct action are distinct access paths. Layout may expose the same action twice. A requirement for a direct action cannot be met solely by a shortcut.
* Every ordinary view input must be used. Normal inputs can affect colour, spacing or an accessibility value. A whole-record input does not imply that every field must appear. Flag the disappearance of a previously presented field in the interface diff, even when it was optional. A `shows` promise requires the actual value at a visible semantic leaf. Formatting a duration as minutes preserves it. Computing a tint from a duration, hiding it at zero opacity or using the title twice does not. A forwarded promise follows the child argument. Only recognised display operations preserve this fact. A domain-provided summary is a new fact. Geometry still needs the renderer.
* At a call site substitute the actual arguments into the child's checked summary. The caller must handle every event and return case. An opaque Swift branch cannot count as evidence that an action is reachable. The operation named in a requirement is the resolved command or flow invocation. A handler that ignores the event or calls a different command cannot satisfy it.
* The compiler can check local cases without expanding a list or enumerating all text. It can take an arbitrary row, distinguish its key from another key, and retain predicates over finite alternatives. For a trace through arbitrary data or independent stacks the checker must justify its abstraction or report a bound or uncertainty.

For a concrete operation, let `G` be the circumstances in which it is required. Each candidate control contributes a predicate `P` including its enclosing branches, enabled state, binding and access mode. Seek a counterexample to `G implies (P1 or ... or Pn)`. Check the reverse implication against permission independently. Two controls under complementary size conditions can meet a single obligation. Checking each branch for one specific button would reject good designs. Checking for a button somewhere would accept broken ones.

The compiler need only understand a small pure expression language for these decisions. It has records, case analysis, keyed iteration, projections, equality of bound identities, Boolean operations, simple scalar and collection constraints, and typed formatters. Domain algorithms, arbitrary recursion over data and OS calls stay behind capabilities. If a business decision determines the UI, expose that decision as a typed value. Check how the UI handles every case. Separately test that Swift classifies the data correctly.

## Product requirements are public contracts

For a calendar app with an event and a calendar selected, two different questions are worth asking. Does opening an event preserve the selected calendar? Can the person schedule that event here? A working route to a different calendar answers neither.

```stebe
require ScheduleFromDetails(event: Ref<Event>, calendar: Ref<Calendar>) {
    at EventDetails(event, calendar)
    when CalendarData.placement(event, calendar) is Placement.Available
    offers CalendarCommands.schedule(event, calendar) direct;
}
```

The binders are universal. `at` names a typed flow and all its invocations, including a sheet, a pushed detail and a restored destination. `when` uses a fact from the same immutable snapshot the flow reads. `offers` checks the resolved invocation on the next deliberate user action. A different property would be needed if the action opens a confirmation before calling the store. A flow that never opens this destination is outside this rule. If a product requires every search result to open it, that belongs to the contract for opening a search result. Do not equate any rendering of an Event, such as a small search suggestion, with viewing its details.

There are three sources of knowledge. The compiler supplies universal laws. A flow or view signature supplies local obligations. A named requirement contributes independent product intent across the programme. Keep the third for intent the first two cannot derive. A requirement is a predicate over the same checked programme. It neither creates an action nor prescribes test steps. Reject a missing or impossible premise as unestablished. Removing a requirement, weakening an access mode or changing the bound operation belongs in the semantic diff even if today's implementation passes.

`shows` and `offers` are observations at a state. `preserves` compares a named observation before and after a completed operation. Agreement between two read models is ordinary equality of their typed observations on the same revision. Recovery is a path property. Avoid an open-ended temporal logic embedded in view files.

### How to check intent across the caller boundary

The following two rules answer different questions. A picker can return precisely the row that was selected and a caller can still ignore it. A correct detail page can also be bypassed entirely.

```stebe
require OpenSelectedEvent(calendar: Ref<Calendar>) {
    at Search(calendar)
    on EventResults.Open(event)
    enters EventDetails(event.ref, calendar);
}
```

OpenSelectedEvent constrains the `Open` event of the results view at that use site. `ScheduleFromDetails` constrains the behaviour of all calls to EventDetails. A search result opening another event fails the first. Opening the right event without its required action fails the second. When several callers use the same search feature, put `Open` on that feature's public boundary once. A type-correct new feature that routes around both declarations requires a new judgement of intent.

`at` scopes a predicate to a flow instance and, optionally, a local state. `on` binds an event or command. `enters` and `commits` constrain the resulting transition. `offers` checks the enabled, correctly bound source control. `shows` checks a displayed value. `preserves` compares observations. Each predicate has a typed subject. These are queries on the programme and its traces, not a second language for scripting taps.

### A small experiment that changes the design

I tried a finite checker in Blood, separately from the shipping parser. The inputs were a set of guarded controls, each with a resolved operation and argument origins. One operation was required and permitted when an item could be scheduled. The checker varied two entry paths, two widths and three availability cases. This makes twelve possible contexts per candidate. It accepted a different control at each width, and also accepted redundant ways of invoking one operation. It rejected a missing entry path, a disabled control, a different subject, a substituted target, an unrelated operation and an operation offered when unavailable.

The useful conclusion is that counting controls, searching for an action name or requiring the same visual structure on both layouts all give the wrong answer. Combine the path predicates of equivalent actions **after** binding their subjects. The experiment assumes the input bindings are already resolved. It does not establish that the current compiler derives those bindings, proves arbitrary predicates or verifies hit testing.

### Evidence that would change this proposal

Compare edits to the same native application in ordinary SwiftUI, current Stebe and the proposal. Use equivalent instructions, the same backend and examples, and independent changes whose defects the language designer has not seen. Give an agent a narrow edit, then change a shared component, a store reply and a capability. Inspect what a user can actually do after each change. Include valid but very different layouts so a restrictive implementation cannot win by rejecting everything. A new rule earns its place only if it prevents a class of silent errors or removes decisions without increasing unrelated edits or sacrificing a useful design. If deriving a fact works, delete the annotation. If the checker repeatedly needs to inspect arbitrary Swift, move the fact into the typed boundary or narrow the claim.

## The model that executes

The **source** is modular. The **static programme** is a typed hierarchical statechart with calls and returns. Each flow has a finite set of control locations, potentially unbounded data and typed entry, event and result cases. The **running configuration** is a tree of live invocations. Each navigation column retains a stack. Tabs and split panes keep independent child configurations. A presenter can own a single active modal child, which can run a flow with its own stack and child presentation. A native alert or confirmation dialog accepts restricted content and returns a choice. A banner or an undo affordance is ordinary non-blocking state in the owner. It does not occupy that modal slot.

```text
render(configuration, snapshot, environment) -> native tree + bindings
step(configuration, snapshot, addressed input) -> next configuration + work
```

1. Resolve the event against its originating invocation, bound arguments and currently enabled operation. Ignore an event from a dead invocation. A later invocation for the same record has a different identity.
2. Run one deterministic reaction to completion. The visible control state and the list of work to start change together. A local `become` replaces a state inside the same invocation. A push or presentation retains its caller, and `return` resumes precisely that caller. No ambient event broadcast, transition priority by source order or unbounded chains of automatic transitions.
3. Issue work outside the pure reaction. Deliver replies as new inputs with their request identity. A watch produces new snapshots. A session produces a stream of typed events. Leaving the owner revokes its authority to receive replies. A task may outlive the current screen only through an explicit longer-lived owner. Dropping a late reply does not roll back an external write.
4. Redraw only the parts that read changed inputs. Continuous presentation values such as drag distance and spring phase cannot write durable state. A completed gesture can emit a decision bound to the object at gesture start. A cancelled gesture emits none. Changing motion preferences cannot change the logical trace.

This is a restricted use of [statechart semantics](https://www.w3.org/TR/scxml/#SelectingTransitions) with [recursive state-machine calls](https://www.cis.upenn.edu/~alur/toplas2005.pdf). The call stack explains a return. A flat graph of screen **names** forgets the caller. A graph of **complete configurations** would work mathematically but is usually enormous or infinite. One stack with finite control admits useful exact analyses. Multiple interacting stacks, arbitrary data and opaque effects do not inherit that result. Check a component locally under its declared interface where possible.

## Values, ownership and the Swift boundary

Immutable data comes from Protobuf records, closed alternatives and projections. A search term, a partially typed number and a committed quantity have different types. An `Id<T>` is a portable key. A `Ref<T>` denotes a particular resolved subject. It can come from selecting a row, a trusted command result or explicit resolution of external data. An incoming link must be resolved. Reading a reference remains fallible. Distinct type, subject, revision, invocation and request identity solve different errors.

Ownership is restricted to flow locals. Ordinary immutable values remain freely shareable. A flow can lend fields to a view. An owned value with outstanding changes cannot disappear on return, Back, swipe dismissal, tab reset or replacement. At a join, every incoming path must agree on what is still owned, or be different cases of a named state. A flow may transfer ownership to a longer-lived owner that accepts it, obtain an acknowledgement for a particular submitted change, or process an explicit user discard decision. An ordinary event has no authority to discard. The expression `discard x, return` elaborates to a native discard decision bound to the current owner, value and revision. Confirmation enters the success continuation. Refusal resumes the same state. A destructive choice already inside a native alert can supply that decision directly for the value named by that branch. Only an explicit user edge can request discard, never a failure, timer or reply. The generated system checks the decision token at consumption, even if a newer value has the same entity key. A failure branch cannot manufacture consent to discard. This checks in-program exits. Durability across process death needs storage.

An operation accepting a `commit` parameter is a consuming operation. Submitting freezes that particular value and ties the continuation to the submission. Acknowledgement discharges exactly that obligation. A rejection gives it back. The type checker rejects a second submit or an exit while it is outstanding. This simple policy fits local writes. For a network with uncertain completion, expose a receipt or a pending operation with a longer-lived owner, and resolve its status. A timeout is insufficient evidence of rejection. Keeping a draft after a failed save does not entitle the UI to retry arbitrary non-idempotent work.

A store is a narrow interface. Read capabilities expose observable immutable values. Write capabilities accept typed commands and return closed results. A service describes external authority and `provide` chooses its implementation. One Swift object can implement multiple interfaces. The compiler emits ordinary Swift protocols. No runtime RPC, duplicate navigation model in Swift, or view parameter granting access to the whole store. A domain implementation can be reused by an entirely different front end. A successful local write means durable acceptance and publication of that revision to the read model before the waiting flow resumes. Only the backend can actually meet that promise. Swift protocol conformance checks signatures. Executions against the real implementation check observable behaviour in named worlds.

## What belongs in the compiler

* **Value domains.** Consume declared integer ranges, counts, length units, finite choices and item constraints once from schema descriptors. Check allowable inputs and outputs, including precision, steps and absence. Refuse an unsupported translation. Do not infer business limits from sample extrema or from the space on a phone. Keep schema evolution and data migration in the backend.
* **Editing.** Let the platform retain provisional text, selection and composition. Derive keyboard, AutoFill, capitalisation, submit behaviour, focus movement, error attachment and redaction from the value domain, declared purpose, form and locale. An email used as a login and a contact email differ in purpose. A one-time code may have leading zeroes. A name has no universal character budget.
* **Visual vocabulary.** Typed copy lives separately from domain data and sample values. Platform controls and accessibility semantics are built in. Roles, palettes, spacing, shape and motion are composable. The type system distinguishes a native navigation operation from a drawing of a chevron. Preserve original layouts and bespoke compositions. Statically check known conflicts, contrast pairs, symbol availability, and reduced-motion alternatives. A style change cannot create a new command. No arbitrary SwiftUI, UIKit or callback escape.
* **Layout.** Compare finite content with known bounds early. Measure actual glyphs. In a negotiated layout measure siblings together. Unknown text needs an adaptive presentation. macOS measurements are early evidence about iOS. Check actual native output for the selected device, locale, accessibility and appearance profiles. A logical fact reaching a text node does not prove that the person can see the text.
* **Local reasoning.** Braces, explicit termination, trailing commas, private definitions, direct imports, qualified external names, no import cycles, canonical formatting and small modules. A public signature should answer what is read, offered, called and returned. Report the two sides of a mismatch and a concrete path. A file-length limit is a heuristic. A closed interface is the boundary.
* **Compilation.** One resolved programme supplies native SwiftUI, verification, a typed Protobuf bundle, agent-readable signatures, reverse dependencies, replay and native capture jobs. One build publishes a consistent snapshot. Keep source positions in a separate mapping from stable semantic identities. Reuse compilation and captures only when all relevant inputs are known unchanged. Unknown native dependencies invalidate conservatively. Check clean and incremental builds against each other.
* **Product derived from compilation.** Group states under screens. Use actual call sites to explain reuse. A task can be named at its public flow or requirement. Example traces, including failures, are generated or recorded with a starting world, user events, returned data and external events. The human and agent see the same consequences. Design alternatives, comments, copy edits and history can point to the exact definition, invocation, data world and revision. They need no second model of behaviour.

## What makes a replacement compatible?

A public flow signature alone cannot establish substitutability. Two implementations might accept the same arguments, require the same store, and return Unit while one updates a record and the other makes a copy. Define the observable boundary before labelling a change compatible.

For an existing caller, a replacement must accept at least the old valid inputs, require no new undeclared authority, preserve promised information and choices for those inputs, and produce only effects and returns the caller accepts. For a required action, follow its implementation through the handler to the promised operation, with symbolic subject and scope bindings intact. Repeat at each externally visible successor. Internal layout steps can differ. Return cases, cleanup obligations and recoverability are observable. The comparison must preserve progress as well as allowed traces. An implementation which waits forever has few traces.

* A layout-only change can be checked against the same view declaration. Moving a direct action into a menu weakens its access mode. Introducing a second equivalent control need not.
* At the flow boundary, a typed requirement can tie a particular public choice to a particular write. For example, `on TeamForm.Save commits Teams.update(subject: original.ref, revision: original.revision)`. A matching call on another branch is insufficient.
* A changed business operation with the same type is a semantic change even if there is no corresponding requirement. The compiler should report the changed effect. It cannot infer whether the change is desirable. An intentionally new user task can change its public contract and all the affected callers together.

The first implementation should check signatures, finite guards, bound operations, ownership and direct obligations. Full observational equivalence of arbitrary interactive applications is outside the claim.

## Composition away from an editor

These fragments exercise the same syntax in a different domain. The enclosing modules supply their own domain declarations and copy.

```stebe
flow Inbox(account: Ref<Account>) needs { Directory, Mail } {
    show InboxView(Mail.threads(account)) {
        Forward(thread) -> present sheet PickMember(Directory.people(account)) {
            None -> stay;
            Some(recipient) -> push Compose(thread.ref, recipient);
        }
    }
}

flow Assign(task: Ref<Task>, members: [Member]) needs { Tasks } {
    show Assignment(Tasks.assignee(task)) {
        Choose -> push PickMember(members) {
            None -> stay;
            Some(person) -> call Tasks.assign(task, person) {
                Ok -> return;
                Err(AssignmentError.Unavailable) -> present alert words.cannotAssign {
                    button words.close -> stay;
                }
            }
        }
    }
}
```

The proposed compiler summary for PickMember says that it reads the supplied list, calls no external capabilities, offers Cancel and a selection for every row, and returns either absence or the reference from that row. Its caller decides whether that starts composition or requests reassignment. It cannot access either command. Both call sites depend on its output type. Adding a third result forces a decision at both call sites. Changing how names are formatted invalidates the relevant pictures without changing either handler.

### Shared context and persistent children

```stebe
flow Workspace(account: Ref<Account>) needs { Directory } {
    tabs {
        InboxTab(words.inbox, icon.inbox) -> Inbox(account);
        SentTab(words.sent, icon.sent) -> Sent(account);
    }

    on link Message(id: Id<Message>) -> call Directory.resolve(id, account) {
        Some(message) -> select InboxTab, push MessageDetails(message.ref);
        None -> present alert words.unavailable {
            button words.close -> stay;
        }
    }
}
```

A tab is a named child instance. Switching selection leaves other instances intact. On a link, decoding checks its entry type. The authenticated store resolves the portable ID for the active account. The transition selects and enters the destination as one logical step. An outstanding editor cannot be destroyed by a jump. If a blocking presentation prevents the jump, the owner defers the link until the presentation has returned and resolves it again. The same flow can be mounted in several columns. Its instance identity includes the parent's key and the mount site. An extra entry point changes the compiler's input to reachability and impact analysis.

### Continuous interaction and lifetime

```stebe
view InboxView(threads: [Thread]) emits {
    Forward from threads;
    Archive from threads;
} {
    List(threads) { thread in
        ThreadRow(thread)
            .swipeActions { Button(words.archive, emit: Archive); }
            .contextMenu { Button(words.forward, emit: Forward); }
    }
}
```

To add Archive to the preceding Inbox, the compiler now demands an Archive handler. Attach it in the same `show` block.

```stebe
Archive(thread) -> call Mail.archive(thread.ref) {
    Ok(receipt) -> notify UndoArchive(receipt);
    Err(ArchiveError.Unavailable) -> present alert words.cannotArchive {
        button words.close -> stay;
    }
}

flow UndoArchive(receipt: ArchiveReceipt) needs { Mail } {
    show UndoBar(words.archived) {
        Undo -> call Mail.undo(receipt) {
            Ok -> return;
            Err(UndoError.Expired) -> present alert words.tooLate {
                button words.close -> return;
            }
        }
    }
    after 5s -> return;
}
```

`notify` mounts a non-blocking child keyed by the call site. A second success supersedes the last idle offer in that slot. It does not erase the first archive. Undo addresses the operation receipt, so archiving the same object twice cannot undo the wrong action. The deadline belongs to the offer, stops when Undo is accepted, and cannot expire its successor. A child holding unresolved work cannot be replaced. An app needing multiple outstanding offers mounts keyed children in a collection. This is the same lifetime rule used by any child.

A continuous custom drag can also produce Archive. It captures the row at gesture start and emits once on completion, with no business action on cancellation. In contrast, an audio scrubber needs a stream of provisional positions to the player. A typed, scoped preview session may accept those positions. The durable decision remains a separate event. Treating every drag as one final tap would lose expressiveness. An outbox can acknowledge a durable local enqueue, transferring responsibility for delivery to the application. Sending and delivery are different facts.

### Input meaning

```stebe
view Login(form: Draft<Credentials>) emits { Submit; } {
    Form {
        Field(form.email, purpose: .username, label: words.email);
        Field(form.password, purpose: .currentPassword, label: words.password);
        Button(words.signIn, emit: Submit);
    }
}
```

The email remains an email, its purpose is signing in. The password has type `Secret<Password>`. There is no conversion from a secret into copy, ordinary text, a trace payload or a screenshot field. Preview worlds provide a surrogate. Typed purpose matters where the value type leaves more than one possibility. An ambiguous purpose should generate a precise question for the programme author, never a guess based on a variable name.

## The earlier design choices

| Earlier mechanism | Proposed disposition |
|---|---|
| Statecharts, navigation stacks, parallel regions | Keep their semantics. Express them through typed flow calls, named local states and persistent child instances. |
| Separate routes, sheet registry, global transition table | Replace repeated destination metadata with statically resolved calls. Use presentation verbs at the call site. |
| Components and views | One pure view construct with native composition, explicit inputs and row-bound outputs. |
| Slots | Replace decorative named wrappers with actual display and operation obligations. Retain the old checks until the replacements cover the same cases. |
| `request ... fails`, untyped commands and callbacks | One operation result type. A closed enum handles ordinary alternatives. `Result<T, E>` describes acceptance or rejection. Sessions expose typed input and event cases. |
| Store, services and sample worlds | Retain explicit dependencies. Split interfaces by authority. Share the underlying state. Preview and production have separate provider targets. |
| Per-screen sample objects | Use one coherent schema-checked world. Resolve a particular state by its inputs and history. |
| Mandatory tap scripts | Derive paths from the programme. Keep useful regressions as recorded inputs. Product requirements constrain every matching invocation. |
| Tokens, palettes, roles, copy, motion and variants | Keep native expressiveness. Treat a design variant as another implementation of the same public interface. |
| Structural checking and execution | Keep both. Add premise checks, explicit verification bounds and independent checks of generated behaviour. |
| Build, diagnostics and feedback | Blood owns compilation and publication. Keep the Apple renderer. Stable identities, source maps, profile separation and incremental capture need separate validation. |
| Arbitrary SwiftUI or UIKit embedded in a view | Exclude for now. Extend the typed native library when a real application needs a new primitive. No unrestricted foreign view. |
| Browser, history, comments and alternative designs | Downstream consumers. They depend on the language. Building a correct UI never depends on running a viewer. |

## Evidence and limits

A local type check can rule out an absent case, an ill-typed binding or a lost obligation. Model checking can prove a property of a specified abstraction when the abstraction preserves that property. A path through a friendly service is weak evidence of a user's ability to recover. A recovery claim must say what happens if every reply fails, if no reply comes and if background events keep arriving. A user strategy cannot rely on distinguishing hidden states unless the interface tells them apart.

Report the shortest failing path, a proof with its assumptions, a bounded search with its limit, sampled execution with its worlds, a native observation with its profile, or an unknown with its cause. [Blood's verification package](https://github.com/anomalyco/blood/blob/v0.0.23/pkg/verify/README.md) provides useful building blocks. The compiler must still define the abstraction and its relation to generated Swift. Test that relation by comparing actual transitions, values and work across both implementations. Deliberately break a lowering or emitter to check that the comparison detects it.

The proposed surface still has to earn its place. Compare it with ordinary typed SwiftUI and the current Stebe on unseen changes. Measure accidental omissions, wrong targets, lost state, unrelated edits and context the agent must load. Check valid alternatives too. A language which catches errors by preventing an excellent design fails the experiment.
