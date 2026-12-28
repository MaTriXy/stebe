# Stebe UI Language Reference

<!-- Row events, display bindings, validation and native capture notes written by AI on 2026.12.26 by GPT-6.3 Astra. -->

Stebe is a compiled UI language for native iOS 27 SwiftUI applications. `.stebe` modules own views, layouts, design tokens, tokenised palettes, copy decks, Apple HIG guardrails, typed `store` contracts, `FlowIR` navigation and modal state machines, async ticket fencing, and typed failure handling. Pure domain stores stay in Foundation/Observation Swift behind declared `.proto` records, `service` protocols, and `store` contracts, while live OS and persistence adapters live in `Adapters/` (`E_SWIFTUI_ESCAPE`, `E_UIKIT_ESCAPE`, `E_DISALLOWED_IMPORT`, `E_AMBIENT_SIDE_EFFECT`, `E_ADAPTER_EXTENSION`).

## 1. Authoring SwiftUI in Stebe

<!-- Written by AI on 2026.12.27 by GPT-6.3 Astra. -->

Keep the SwiftUI view declaration, stored inputs, closures and modifiers. In a Stebe module, `export` makes the view visible to importing modules. A view builder separates statements by newlines. A semicolon can separate statements on the same line. Module declarations, data contracts and flow actions still use explicit semicolons.

```swift
module Directory;

export struct MemberRow: View {
    let member: Member
    let onOpen: () -> Void
    let onRemove: () -> Void

    var body: some View {
        Button(action: onOpen) {
            Text(member.name)
        }
        .contextMenu {
            Button(role: .destructive, action: onRemove) {
                Text(Words.remove)
            }
        }
    }
}
```

Here the application supplies the record type and copy. A callback is an event input. The button can send it and a parent can forward it. Drawing a label, resolving a modifier or evaluating a condition cannot dispatch a callback or call a store command. The compiler checks nested reads against the declared query surface. A hand-written Swift query implementation remains a trust boundary.

Inside `ForEach(items) { item in … }`, a button that sends a value must take it from a row in scope. For example, `choose(item.id)` works and `choose(store.currentID)` fails with `E_EVENT_ROW`. This check follows direct field projections, local aliases and inputs to child views. A parameterless callback can carry an action already bound by the caller. The check establishes the origin of the argument. A field with the right type can still be the wrong field for a particular operation.

The checked subset includes immutable view inputs, callback inputs with zero or one argument, `@Binding`, local `let` bindings, `if`, `if let`, multiple child views, and view modifiers. A ButtonStyle can style `configuration.label` with its pressed state and read-only inputs. Layout can read `displayScale`, `accessibilityReduceMotion` and `dynamicTypeSize` from the SwiftUI environment. Journeys and native capture use the same requested text size. Other environment and state dependencies need an explicit owner. A native control or modifier must also pass Apple's type checker.

### Import a view

Run `stebe import Screen.swift MemberRow.body > MemberRow.stebe` for one struct. A selector such as `Screen.cardsGrid` extracts a helper into a component. The Apple Swift frontend supplies declaration ranges. Blood preserves the selected source and checks the editable draft. The original file is never edited.

A nonzero exit can still produce a useful draft on standard output. Read standard error for unresolved captures, unavailable data types, effects and unsupported syntax. If the source cannot be parsed or selected unambiguously, the command fails without a draft. Importing one declaration does not migrate a project or compare the original design. Supply its real dependencies, bind actions and build the project before judging the result.

Run `stebe import Sources/Phone Sources/Shared --out Drafts` to import multiple source directories into a new directory. Stebe keeps the selected Swift declarations editable, links references to other views in the batch, and refuses to overwrite an existing destination. The import reports declarations it could not translate. Warnings describe source patterns worth checking, such as a callback that runs on animation completion. A migration diagnostic means that Stebe needs a decision or lacks support for the construct. An incomplete import returns a nonzero exit status even when it wrote files.

Run `stebe fmt <dir>` to format a project and `stebe fmt --check <dir>` to check formatting. Modules containing views, variants or flows allow 180 lines. Data and app composition modules allow 300. Declarations are private by default. Exported names need at least four characters and imports must be acyclic.

## 2. Protobuf Records, Samples & Exhaustive Palettes

Import `buf/validate/validate.proto` to constrain a value once in the data schema. For example, `string title = 1 [(buf.validate.field).string = { min_len: 1, max_len: 80 }];` counts Unicode code points. Use `max_bytes` for a storage limit in UTF-8 bytes. The compiler checks sample records and emits the same checks for Swift draft submissions. This subset also supports bounded integers, item counts, item constraints, required fields and enum exclusions. Undeclared constraints are not inferred.

Length and fit are separate questions. The native layout pass can catch clipping in the strings it renders. A length bound alone cannot prove that every permitted string fits a particular row.

- **Protobuf schemas & samples:** Declare domain records and enums in `.proto` files and canonical fixture records in `.textproto` files (legacy `schema` and `world` declarations are rejected with `E_OLD_SYNTAX`):
  ```stebe
  module SchemaAndWorld;
  import proto "syncups.proto";

  export sample defaultSyncUps: SyncUpsCatalog from "default_syncups.textproto";
  ```
  Stebe validates every `.textproto` sample fixture for primary-key uniqueness (`E_DUP_ENTITY_ID`) and `*_id` foreign-key integrity (`E_DANGLING_REF`).
- **Tokenised palettes (`palette <Name> for <Enum>`):** Maps a Protobuf enum exhaustively to WCAG-checked Light/Dark `fill` and `ink` hex pairs plus a display `label`. Missing enum cases fail with `E_PALETTE_INCOMPLETE`; unknown cases fail with `E_PALETTE_UNKNOWN_CASE`. Emits exhaustive Swift helpers (`.paletteFill`, `.paletteInk`, `.paletteLabel`, and `.selectableCases` excluding `default case`):
  ```stebe
  export palette SyncUpPalette for SyncUpTheme {
      default case unspecified fill #EE80D1 ink #000000 label "Bubblegum";
      case appOrange fill #FF8B42 ink #000000 label "Orange";
  }
  ```

## 3. Tokens, Roles & Copy Decks

- **Semantic & custom colours:** `color ink system.primary;`, `color ground system.groupedBackground;`, `color accent system.tint;`, or custom pairs `color cockpit #0B0F17 #000000;` verified with `pair fg on bg;` (WCAG 2.1 Light & Dark: 4.5:1 body, 3.0:1 large/UI via `E_CONTRAST`).
- **Typography, spacing & icons:** Apple Dynamic Type styles (`type cardHead .headline rank 3;`, `type bodyRow .body rank 2;`) or explicit point sizes; `space`, `radius`, `hitTarget` (`>= 44` pt via `E_HIT_TARGET`), and SF Symbol `icon add "plus";`.
- **Roles:** Composable visual styles (`type:`, optional `color:`, `fill:`, `border:`, `minHit:`, `radius:`, `padH:`, `padV:`, `shape:`, `buttonStyle:`, `align:`, `fullWidth: true;`, `uppercase: true;`, `tabular: true;`, `strikethrough: true;`, `lineLimit: N;`).
- **Copy decks:** `export copy SyncCopy { listTitle = "Daily Sync-ups"; }` emits `LocalizedStringResource` constants.

## 4. First-Class Controls, Shapes, Bindings & Declarative Modifiers

<!-- Alignment and presentation warnings written by AI on 2026.12.27 and 2026.12.28 by model GPT-6.3 Astra. -->

An icon can line up with the first line of a label without changing the icon’s frame. For example, `.alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + space.xs }` reads the centre of the icon and applies a spacing token. The expression can read the view’s dimensions, alignment guides and declared inputs. It cannot dispatch an event.

Stebe reports presentation risks during `check`, `build` and `map`. Redline shows these warnings once for the whole program, above the measurements for individual captures.

- `W_GESTURE_ONLY` identifies actions available solely by long press or row swipe, including commands that stay on the same screen. A visible button for the same action removes the warning. A separate action that opens the same editor with different data does not. A conditional alternative may still be unavailable in a particular state.
- `W_UNVERIFIED_CONTRAST` flags a risky pairing of foreground and background colours. If the enclosing conditions force an identical opaque text and background colour, the compiler reports `E_CONTRAST`. It checks named colours in both appearances. A system label on a custom fill uses black and white as reference colours. Actual system colours, materials and photographs require native review.
- `W_DISABLED_STYLE` flags a custom button style used on a button that can be disabled when its label modifiers ignore the enabled state. Declare `@Environment(\.isEnabled) private var enabled` inside the style and use it to change the appearance, for example with `.opacity(enabled ? 1 : 0.4)`. Keep the rule that disables the button at the call site. A label may already provide a visual cue, so this is advisory.
- `W_BUTTON_SURFACE` flags a button whose fill can merge with its surroundings. A border or another visible cue may still distinguish that control.
- `W_REVERSED_ACTION_LABEL` means a spoken label and visible title for the same action choose opposite branches for the same condition. This compares expressions. Deciding whether a label should describe the current state or the next action requires judgement.

Declare `tint color.accent;` inside `app` to share a design token across the live root and the captured states. A bordered content button defaults to the large system control size. For prominent buttons using a custom app tint, Stebe derives contrasting ink for each appearance. Explicit styling remains available. A native `.searchable` field defaults to preserving partial terms without autocorrection or capitalisation and allows interactive keyboard dismissal.

`Photo(record.imageName)` displays a local file from `Assets/`. A missing image fails the capture. A fixed-height, flexible-width cover should place the filled photo in an overlay of a sized shape. This lets the row set its own width even when the photo has a very wide aspect ratio.

Legacy `native view`, `native component`, and silent `raw(...)` escape hatches are removed (`E_NATIVE_VIEW_REMOVED`, `E_RAW_ESCAPE_REMOVED`). Standard iOS controls and shapes are built into Stebe:
- **Controls:** `Button`, `NavigationLink`, `TextField`, `Toggle`, `Slider` (auto-bridged for integer bindings), `Picker` + `.tag(...)` + `.pickerStyle(...)`, `DatePicker`, `ProgressView` (clamped), `Label`, `Icon`, `ContentUnavailableView` (multi-trailing closures), `List`, `Form`, `Section`, `ScrollView`, `Menu`, `.searchable(...)`, `.swipeActions(...)`, `.contextMenu { ... }`, `.toolbar { ToolbarItem(...) { ... } }`.
- **Shapes:** `Circle()`, `Capsule()`, `RoundedRectangle(...)`, `SegmentedRing(completed:, total:, lineWidth:, trackColor:, progressColor:)`.
- **Bindings & local state:** Component/sheet parameters accept `binding(T)` and `effect(T)`; `local edited: SyncUp = draft;` emits safe `init`-seeded `@State`; `ForEach($syncUp.attendees) { $attendee in ... }.onDelete(perform: ...);` supports editable lists.
- **Declarative modifier allowlist:** Only allowlisted declarative SwiftUI modifiers are permitted (`E_UNKNOWN_MODIFIER`). Imperative lifecycle and callback modifiers (`.onAppear`, `.onDisappear`, `.onChange`, `.task`, `.gesture`, `.onTapGesture`, `.onReceive`, `.onSubmit`, etc.) are rejected statically (`E_IMPERATIVE_MODIFIER`).

### Row events

<!-- Interaction checks written by AI on 2026.12.27 by GPT-6.3 Astra. -->

### Make the action and its label agree

Declare the copy key once on the flow action when it matters which decision a control advertises. For example, `action archive(message: Message) from inbox title: Words.archive { emit store.archive(message), stay; }` uses the title in this state. Stebe checks the keys on the button, its explicit accessibility label and its swipe, following callbacks into child views. A mismatch fails with `E_ACTION_TITLE`. The words themselves and the effect inside Swift still need review.

For a drag, read the recogniser’s decision. A component with `@GestureState private var choice: Swipe = .idle` can write

```swift
Text(message.subject)
    .overlay {
        if let title = choice.title { Text(title).opacity(choice.progress) }
    }
    .offset(choice.translation)
    .sensoryFeedback(.selection, trigger: choice.isReady)
    .swipe($choice, left: .action(Words.archive) { onArchive(message) })
```

Translation drives motion. The gesture supplies its direction, title, readiness, drag state and progress. Cancellation returns to idle. A journey can use `swipe left archive("invoice");` to check the binding. Replay exercises the chosen operation. Physical dragging and feedback need device review.

### Require an entrance

In a sheet, the declared collection binds each subject. For example, a rename button must reach the right editor for every editable book.

```swift
required action rename(book: Book) when book in shelf.books, book.editable {
    present Rename(book: book);
}

ForEach(shelf.books) { book in
    if book.editable {
        Button(Words.rename) { rename(book) }
    }
}
```

A flow can also require an action in named states. An enabled ordinary control, labelled menu or disclosure can satisfy the condition. A context menu alone cannot. A wrong subject, missing case, extra permission or condition the compiler cannot establish fails the check. Source coverage cannot establish that an actual finger can reach the control.

Use explicit Swift `switch` cases over a domain enum in a view. Adding a case to the Swift enum makes `stebe check` and `stebe build` fail until the view handles it. No copy of the enum is needed. Default arms are forbidden.

For a label that must remain readable, declare `role bookName { type: subhead; overflow: wrap; }`. Stebe gives it native multiline height and rejects local truncation or downscaling. The native audit still checks actual content in each captured configuration. A zero-sized frame around a control or interactive component fails with `E_ZERO_CONTROL_FRAME`. A small icon may have a larger hit shape. Put the minimum frame inside its button label before applying `.contentShape(Rectangle())`.

Declare which collection an event comes from. Stebe infers the payload type from the input and supplies the row that owns the button.

```stebe
component MemberList(members: [Member]) emits {
    pick from members;
} {
    List {
        ForEach(members) { member in
            Button(member.name, emit: pick);
        }
    }
}

flow TeamFlow(store: TeamStore) navigation: stack {
    state list;
    route detail(id: String) sample: store.sampleMemberId;
    action showMember(person: Member) from list { push detail(person.id); }
    view list { MemberList(members: store.members, pick: showMember); }
    view detail { Text(id); }
}
```

In the same loop, a row component can accept `onOpen: { pick(member) }`. Blood binds the event to the current row of the declared collection. Supplying another record, shadowing the row or sending an event to a handler with a different input type fails compilation. The short `emit: pick` form derives the same argument.

## 5. Flows, `FlowIR` Model Checking, Navigation & Typed Failures

Two parameterless phases can share one SwiftUI subtree, for example `view browsing, removed { … }`. Inside the builder, `if phase == .removed { … }` exposes controls only in that phase. The compiler checks the two control sets independently and emits one switch case so the scroll position survives. Entering a timed phase again restarts its deadline.

A journey can use `edit listMode = true;` to operate a local picker with a matching enabled `.tag(true)`. The picker can be inside a child view that receives a binding. The compiler resolves the tag and checks the binding against the active view. The runner checks that the control exists and is enabled in the sample before selecting it. Dynamic option lists require a different selection mechanism.

The viewer groups journeys by their provider. A journey using `provide preview` appears in Journeys. A journey using `provide test "validation"` appears in Test cases. Both run during the build. Use a test provider for deliberate invalid input and other regression cases. A passing journey establishes what happened along that sequence in its starting world. The compiler cannot tell whether the sequence is a useful task.

Use `action viewBasket from list { select basket; }` to resume another tab. The selected tab keeps its own route stack and locals. Both tabs see the same application model. A journey can check this by returning to the first tab and continuing from its previous screen.

### Check a task on the offered records

Write the result that matters inside the app. A direct task uses a fresh sample for each available record.

```swift
task addBook from search using preview {
    tap each add;
    require store.contains(book.id);
}

task finishList from reading using preview {
    while store.pending {
        tap read where book.isNext;
    }
    interrupt from search {
        tap each add;
        require store.contains(book.id);
    }
    require store.finished;
}
```

The second task follows a single next choice, letting declared timers settle after every answer. After each answer, including the last, the runner discovers enabled additions. It restarts from the same provider for each alternative, replays that prefix, adds one book and resumes with the original reading tab’s locals intact. An interruption may select a Boolean picker using `edit listMode = true;` before its tap.

Use a declared Boolean query for the result. A per-record result must change from false to true. A missing choice, ambiguous next record, empty experiment, failed effect or unfinished task fails the build. A loop stops with an error after 128 answers. These checks cover one interruption at a time in the chosen provider. They do not enumerate arbitrary schedules or prove that every possible record was offered. Use a required action for that separate obligation.

### Returning to a presented sheet

An action declared inside a sheet can present a child. The parent stays mounted with its own inputs and edits. The child receives the selected value when the action fires. For example, an index can open a chapter in the same model.

```swift
sheet Index(store: Library) {
    action read(chapter: Chapter) {
        present Reader(chapter: chapter);
    }

    List {
        ForEach(store.chapters) { chapter in
            Button(chapter.title) { read(chapter) }
        }
        Button(Words.close) { dismiss() }
    }
}
```

Dismissal returns to the immediate presenter. The graph retains that caller. When a sheet has no standalone sample, its first captured arrival from that caller supplies the preview. This includes editing an item that a journey just created. Other samples stay unverified. A scroll view can use `onScrollGeometryChange(for: Bool.self)` with a read-only transform and a single assignment to a local Boolean. The assignment cannot invoke a command.

Use `commit(TaskDraft)` as the callback type for an editor that can fail. The editor works on a local copy. Bind the callback at presentation to a declared store command such as `command saveTask(_ draft: TaskDraft) fails { invalid, unavailable };`.

```stebe
Button(
    TaskCopy.save,
    action: onSave(edited),
    onFailure: {
        .invalid: TaskCopy.rejected,
        .unavailable: TaskCopy.offline,
    },
);
```

Include a `validation` arm for a schema-constrained draft. A single failure needs only a copy key. Schema rejection prevents the call. A store rejection keeps the edited fields open with feedback. Success dismisses the sheet. In a journey, `tap onSave fails .invalid;` checks the real operation's result. It cannot force that result.

Every `flow` lowers into typed `FlowIR` and runs Stebe's bounded structural product-state model checker over `(phase, nav_stack, active_modal, pending_request)`:
- **Navigation, states & annotations:** `navigation: stack` emits `NavigationStack(path:)`. Declare root `state` phases (or `terminal state <name>;` when a state is intentionally terminal) and pushed `route` destinations (or `recursive route <name>;` when unbounded drill-down is intended), with `sample: <expr>` on parameterised states, routes, alerts, and actions for deterministic storyboard rendering.
- **Actions, events & presentations:** `action` (UI-triggered, checked by `E_UNWIRED_ACTION`) and `event` (external/system-triggered, supporting `whenIdle` to suppress modal presentation while another modal is active) transition via `become`, `push`, `pop`, `popToRoot`, `present Sheet(...)`, `present alert <name>`, or `present dialog <name>`, optionally prefixing `emit <effect>,`.
- **Async requests & exhaustive `fails`:**
  ```stebe
  request reloadSyncUps from list, listLoadError -> loadingSyncUps fails { failed } {
      on .loaded -> become list;
      on fail .failed -> become listLoadError;
  }
  ```
  Every request must be wired in every declared `from` state (`E_UNWIRED_REQUEST`), cannot list its own pending state in `from` (`E_REQUEST_REENTRANT`), must handle every `fails { ... }` case (`E_UNHANDLED_FAILURE`, `E_UNREACHABLE_FAILURE`), and invalidates `activeTicket` on every navigation, modal, or tab change.
- **Declarative `motion` tokens & auto-cancelling `after` timers (3-tier non-interference):**
  ```stebe
  export motion cardSpring spring(response: 0.35, damping: 0.82) reduced: fade(0.18);
  export motion quickSnap snappy(0.25) reduced: instant;
  ```
  Every `motion` token requires an explicit `reduced:` fallback (`E_MOTION_MISSING_REDUCED`, `E_MOTION_INVALID`), emits `StebeMotion.<name>(reduceMotion: Bool) -> Animation?` with zero completion closures, and attaches to flow actions via `with motion.<name>` (`E_UNKNOWN_MOTION`). State-owned timers (`state savedBanner after 1200ms -> become overview;`) validate positive durations (`E_AFTER_DURATION`) and root state targets (`E_AFTER_TARGET`), are verified inside `FlowIR`, cancel automatically on exit/navigation/tab switch, and can be stepped in journeys with `timeout <state>;`.
- **Model-checked flow invariants:** `E_MODAL_COLLISION` (no competing modals), `E_MODAL_TRAP` (every modal is dismissible), `E_DEADLOCK_STATE` (every non-terminal state reaches live root), `E_NAV_CYCLE` (no accidental push cycles unless `recursive route`), `E_REQUEST_REENTRANT`, and `E_STATE_SPACE_LIMIT` (4,096-state bound).

## 6. Typed `store` Contracts, Effect Services & Named Preview Worlds

To use an existing local Swift package, place `SwiftPackage.json` beside the Stebe sources, for example `{"path":"../Core","products":["Accounts"]}`. Each selected library product must share its importable module name. Stebe links it into the app, contract runner and native capture host. The package checks reject UI dependencies. They cannot establish the purity of arbitrary Swift methods.

- **Effect services (`export service`):** Declare external capabilities as `Sendable` Swift protocols:
  ```stebe
  export service Clock {
      nowIso() -> String;
  }
  ```
- **Store contracts (`export store`):** Declare the store's public `query`, `command`, and `request ... fails { ... }` surface:
  ```stebe
  export store RemindersStore needs { Clock, Persistence } {
      query lists: [ReminderList];
      query list(id: String) -> ReminderList?;
      command toggleComplete(id: String);
      request reloadReminders() fails { failed };
  }
  ```
  Stebe validates emitted commands (`E_UNKNOWN_STORE_MEMBER`) and request failure alignment (`E_STORE_REQUEST_MISMATCH`), and emits `@MainActor protocol StebeStore_<Name>` + `extension <Name>: StebeStore_<Name> {}` plus Swift 6 typed-throw error enums (`ReloadRemindersError`) checked by `swiftc -typecheck`.
- **Named preview worlds (`provide live`, `provide preview`, `provide preview "<name>"`):** Bind `seed:` samples and service providers in `app`. Every app must declare at least one `provide preview` world (`E_MISSING_PREVIEW_WORLD`), and every required service in `needs { ... }` must be bound in `provide live` and every `provide preview` world (`E_MISSING_PROVIDER`):
  ```stebe
  provide live { seed: defaultReminders; Clock.Live; Persistence.File; }
  provide preview { seed: defaultReminders; Clock.Fixed("2026-12-25T09:41:00Z"); Persistence.InMemory; }
  provide preview "empty" { Clock.Fixed("2026-12-25T09:41:00Z"); Persistence.InMemory; }
  ```
- **Compiled journeys & trace check:** Declare `journey <name> [from <tab>] using <world> { ... }` blocks inside `app`. `stebe build` compiles them into `StebeJourneyRunner.swift` alongside 500-step `FlowIR` differential tests per flow and requires at least one compiled journey, task or `Tests/` store contract test (`E_MISSING_VERIFICATION`).
- **Isolated `Adapters/`:** Pure domain stores (`*Store.swift`) may only import `Foundation`/`Observation` and cannot call ambient OS APIs (`E_DISALLOWED_IMPORT`, `E_AMBIENT_SIDE_EFFECT`). Live service implementations (`LiveClock`, `FilePersistence`, etc.) live in `Adapters/*.swift` without `extension` blocks (`E_ADAPTER_EXTENSION`) or UI imports (`E_SWIFTUI_ESCAPE`, `E_UIKIT_ESCAPE`).

### Sharing a selection

<!-- Written by AI on 2026.12.27 by model GPT-6.3 Astra. -->

A selection names a value the model supplies when a flow is shown. Two tabs share the choice by passing the same model property. A separate property of the same type makes an independent choice explicit.

```stebe
store MailStore {
    selection personal: Account;
    selection work: Account;
    command file(_ message: Message, account: selection(Account));
}

flow Inbox(store: MailStore, account: selection(Account)) {
    state messages;
    action save(message: Message) from messages {
        emit store.file(message, account: account), stay;
    }
    view messages {
        List {
            ForEach(account.messages) { item in
                Button(item.subject, action: save(item))
            }
        }
    }
}
```

In the app, mount `Inbox(store: model, account: model.personal)` as a tab or root. The command's selection parameter names the flow input it requires. Passing another account, shadowing the selection with a row or omitting the input fails with `E_SELECTION`. Swift supplies the read-only property and implements the operation. Stebe checks the binding up to that call. A journey can check which record Swift actually changed.

The map names the commands that receive a selection and the direct calls that omit it. `W_TASK_SELECTION` flags a task action or interruption that calls a store command without any selection parameter from a flow that has one. It also checks other actions in that flow with the same declared title and payload type, such as a swipe and a button. This is advisory. Some operations act independently of the current selection. A passing sample alone cannot establish where an opaque store command writes.

### Binding a shared sheet to its store

<!-- Written by AI on 2026.12.28 by model GPT-6.3 Astra. -->

When every entrance to a sheet performs the same operation, bind it once on the sheet.

```stebe
sheet Details(
    message: Message,
    store: MailStore,
    account: selection(Account),
    save: effect(Message) = store.file(_, account: account),
) {
    Button(Words.save) { save(message); dismiss() }
}
```

Every presenter writes `present Details(message: item, store: store, account: account);`. Stebe checks the store type, the command signature and the named selection. The sheet captures the account when it opens. The underscore receives the message when the user taps Save. Even if the current account changes, the operation still receives the original account. A child sheet can receive that same selection.

The equals sign fixes the binding. Supplying `save:` at any call site is an error. For a command without selections use a reference such as `archive: effect(Message) = store.archive`. A flow can also present an editor with a fixed `onSave: commit(TaskDraft) = store.saveTask` and the usual failure handling.

When the operation genuinely varies by caller, declare `save: effect(Message)` and pass `save: store.file(_, account: account)` at presentation. The first argument comes from the sheet. The remaining arguments must be selections. A child sheet can forward the callback with `save: save`.

`stebe impact <project> model.personal` shows the connected flows and direct commands. The map and compiled graph record the bindings. Comparison reports a switch from one property to another.

## 7. Shift-Left Apple HIG Guardrails (`stebe check`)

- `E_SOFT_DEPRECATED`: rejects `.cornerRadius`, `.foregroundColor`, `.accentColor`, `NavigationView`, `.navigationBarTitle`, `.navigationBarItems`, `.navigationBarHidden`, `.tabItem`, `.statusBarHidden`, `.toolbarBackground`.
- `E_TOOLBAR_ROLE`: rejects `.role(...)` inside `.toolbar` / `ToolbarItem`.
- `E_SINGLE_CHILD_GROUP`: rejects `Group` wrapping a single view.
- `E_MULTI_LIST_ROW`: rejects multi-view rows or bare `when` without `else` inside `List` `ForEach`.
- `E_CONTENT_BUILDER_OVERLOAD`: requires trailing-closure `.overlay { ... }` / `.background { ... }` for view constructors.
- `E_FAKE_BACK_CHROME`: rejects hand-rolled back chevron buttons inside `navigation: stack` flows.
- `E_DUPLICATE_SHEET_CTA`: structurally rejects sheets that pair a `.confirmationAction` toolbar button with a body button styled with `.buttonStyle(.borderedProminent)` or a filled `fullWidth: true` role.
- `E_MONOSPACE_PROSE`: rejects full `monospaced` font family on low-rank prose (`rank <= 2`); use `tabular: true` or mark `custom`.

## 8. CLI Commands

- `stebe import <source.swift> <Type.member>` writes one editable draft to standard output and returns a nonzero exit status for unresolved work.

- `stebe fmt <dir> [--check]`: format `.stebe` files canonically (or verify formatting in CI).
- `stebe check <dir>` runs the static checks and Swift typecheck with source locations mapped back to Stebe.
- `stebe sig <dir>`: print the flat greppable symbol signature index (`app.sig`).
- `stebe map <dir>` / `stebe impact <dir> <symbol>`: print the compiled screen/control map or symbol blast radius.
- `stebe compare <baseDir> <candidateDir>` exits 3 on structural changes that require review. It reports lost display bindings, actions moved behind a menu, changed row sources, guards, disabled conditions and changes to the store command or argument emitted by a flow action. It cannot establish visual equivalence or check the meaning of arbitrary Swift methods. A normal rebuild reports presentation changes against the last published graph and permits intentional changes.
- `stebe build <dir> [--out <outDir>] [--no-render]`: compile SwiftUI modules, run compiled journeys + 500-step `FlowIR` trace check + store contract tests (`E_MISSING_VERIFICATION`), build clean `<Product>.app`, render multi-world native iOS 27 storyboard PNGs, run hard-gating optical layout audit (`E_OPTICAL_REDLINE`, `layout.txt` + `layout.png`), and emit `app_graph.pb`, `map.txt`, and `app.sig`.
- `stebe serve <dir>` serves the live viewer from `application_screen_graph.pb` and the matching measurements and captures. The viewer groups screens by application tab and lets you switch between compiled sample worlds.

If native layout checks fail, the build exits nonzero and keeps the previous successful application. When the captures and their graph are complete, the viewer can inspect the failed result under `<outDir>.failed-layout`. It labels the failure and includes the journey frames in Redline. The total counts occurrences across the renders. A single control may account for many occurrences. A Mac Catalyst preview can differ from an iOS device in its safe areas, system bars and materials.

To test a narrow layout, set `STEBE_STORYBOARD_DEVICE=iphone-12-mini` for a separate build. Set `STEBE_STORYBOARD_APPEARANCES=light,dark` for both appearances. A build can also select `STEBE_STORYBOARD_TEXT_SIZE` from `default`, `accessibility_large` or `accessibility_xxl`. Each build targets one device profile and text size. The headless Catalyst host emulates layout traits. It does not measure a physical phone.


### Check the rendered result

<!-- Written by AI on 2026.12.27 by GPT-6.3 Astra. -->

The native audit checks measured control frames, clipping, overlap and truncation in the chosen captures. A control rectangle does not establish how its gesture recogniser handles a physical tap. Redline keeps findings from a later scroll position with that observation.

For eligible painted text in the first viewport, a contrast range below 2∶1 produces a `LOW_VISIBLE_CONTRAST` warning. The check excludes native field prompts and areas under fixed bars. Uniform luminance across a measured label fails the build with `E_CAPTURE_BLIND`. Stebe also checks for blank text in the assembled scroll image, where a lazy list can report a row before painting it. A busy background can conceal a contrast problem. A warning-free screen still needs visual judgement.

### Compare a change

<!-- Written by AI on 2026.12.28 by GPT-6.3 Astra. -->

A rendered build compares against the previous publication at the same output. Pin a saved build with `stebe build Project --out Candidate --before Baseline`. Stebe includes the original native captures and the aligned journeys in the build. Agents can read the same comparison in `comparison.txt`.

Stebe matches journeys by name and sample. It checks the sample fingerprint, renderer, device, text size and set of selected record IDs before pairing visits. A missing fingerprint or a mismatch keeps the routes separate. Matching sample files do not establish that business logic interprets those files identically.

By default, the compiler aligns actions by source, action, destination and record. A changed gesture stays visible at the same decision. To name a particular moment, such as a saved list that opens directly in one version and takes a tap in the other, use `capture savedBooks;` in each journey. A declared copy key such as `capture Words.savedBooks;` gives the moment a readable title. The names must identify the same destination, state and record. A capture neither performs an action nor supplies its own image.

In Compare, Full journey shows both routes, including visits unique to either revision. Details links each assertion to the visit where it ran. Removing a book and undoing the removal can produce opposite results on the same screen. These checks cover execution on the selected sample. Physical taps and keyboard behaviour still need separate verification.

To switch devices without losing your place, pass a second rendered output with `stebe serve Project --out Candidate --before Baseline --profile Small`. Build each profile against its own matching baseline. The server requires the same project and source revision and retires the device picker when a build changes. Restart it with the updated profiles to compare them again.

Use `stebe compare OriginalProject CandidateProject` for the structural check on two source trees. It reports dropped requirements even if the remaining controls compile.
