<!-- Written by AI on 2027.01.01 by model gpt-6.3-astra. -->

# What can change when you redesign a screen?

These three rules run against [Field Tasks](../examples/field_tasks/FieldTasks.stebe)
and [SyncUps](../examples/syncups/SyncUpsViews.stebe). Run the
[examples and their broken variants](../packages/driver/src/project_tests.blood)
from the repository root with `blood test packages/driver/src/project_tests.blood`.
The tests change the app sources in memory.

## 1. Can I create the first task?

Field Tasks makes a promise in its ready state.

```stebe
at FieldTasksRootFlow.ready offers FieldTaskListView.CreateTask direct;
```

**Accepted.** Keep New Task in the toolbar at all times. Or show a button in
the list when `tasks.isEmpty` and a toolbar button when `!tasks.isEmpty`.
Together they cover both cases.

**Rejected.** Remove the empty list button and keep the conditional toolbar.
Stebe reports `E_GUARANTEE_VIOLATED` when `tasks` is empty. The event still
has a button and a handler. Nobody can create the first task.

**Boundary.** For every modelled case, the [availability check](../packages/verify/src/availability.blood)
must find at least one enabled, direct control with an active handler.
A context menu alone fails. If the [search](../packages/core/src/availability_search.blood)
cannot establish coverage, the promise fails with a reason. Without the
promise, wiring an event alone gives no such assurance. A native tap still
checks whether the rendered button is hittable.

## 2. Which task opens?

Field Tasks declares `OpenTask(Id<FieldTask>) from tasks`. Its loop uses
`ForEach(tasks, id: \.id)`. The event must carry the key of the tapped row.

**Accepted.** Inside the row, pass `task.id` directly or name it first.

```stebe
let chosen = task.id;
Button(emit: OpenTask(chosen)) { Text(task.title) }
```

**Rejected.** Change just the binding to `let chosen = tasks[0].id;`.
Both expressions have the same ID type. Stebe reports
`E_NOMINAL_ID_MISMATCH` because the first task need not be the tapped task.

**Boundary.** The [origin check](../packages/core/src/identity.blood) follows
[aliases, child actions and flow arguments](../packages/core/src/identity_tests.blood).
When a destination takes two IDs of the same type, it checks that the
selection reaches a matching argument. It cannot tell whether the selected
ID belongs in the source or destination slot.

## 3. What happens when I cancel?

The [SyncUps editor](../examples/syncups/SyncUpsFlows.stebe) owns a draft.
Its toolbar declares cancellation and confirmation through native placements.

**Accepted.** Cancel discards the draft. Save enters a state that commits it.
[Translating the labels](../packages/rules/src/check_tests.blood) leaves the
verdict unchanged.

**Rejected.** Swap the events on the buttons and leave the placements,
labels and handlers alone. Stebe reports `E_CONTROL_ROLE_MISMATCH` for both
directions. Cancellation reaches a commit through the saving state and
confirmation discards the draft. The storyboard comparison reports both
changed controls even though the flow transitions stayed the same.

**Boundary.** The [role check](../packages/core/src/editor_controls.blood)
requires a recognised role and a draft. Two ordinary buttons labelled Save
and Cancel convey no such promise. The [comparison](../packages/viewer/src/viewer_semantic_tests.blood)
can still flag a binding change for review. The [native tests](../tools/native-tests/UITests/SyncUpsSaveCancelUITests.swift)
tap the controls and relaunch SyncUps to check what actually persisted.

## What remains a product decision?

All three checks can pass while creating a task still takes too long.
Try the journey in the running app. If a redesign makes it faster, keep
the same promises and run the checks again. Judge the design by the task
someone can finish.
