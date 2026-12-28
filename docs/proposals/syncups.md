# A whole interaction in proposed Stebe

<!-- Written by AI on 2026.12.26 by GPT-6.3 Astra. -->

This is a language specimen, not an accepted source file. See [the proposed rules](interaction-types.md) and [the currently compiling example](../examples/syncups/SyncUpsApp.stebe). The code below gives the complete control flow of a small meeting app, its typed boundaries and the views they connect. It deliberately omits the contents of the copy and style catalogues, platform adapters and the Swift database implementation. Those are outside the flow. Names under `words`, `icon`, `space`, `role`, `theme` and `motion` refer to imported catalogues. Blocks are grouped by concern. In a project each exported flow or view can live in its own module.

## How to read the programme

A flow can be started, pushed, or presented. The caller chooses how to enter. The callee owns its behaviour. `show` connects a pure view to its event handlers. A handler can change local state with `become`, open another flow, call a typed operation, or return to its caller. `stay` keeps the current state. An inline alert is a native choice whose buttons resume the owner. Its buttons automatically close that alert before the selected branch runs. They have no authority over a second presentation. An arrow never jumps by looking up a string.

`enter` runs once when entering a control state, including re-entering it on Retry. Recomputing a view never re-enters it. A flow with one state can omit `start` and `state`. `match` reads from the latest published snapshot. A pending action keeps its submitting snapshot until the response and any resulting navigation have been applied together. The wait belongs to the invoking flow. By default it suspends its competing commands, never sibling flows. A list needing independently actionable rows can put each row in a child flow. A service that may outlive that wait must expose a longer-lived operation with its own status. A parent hidden by a child cannot silently tear down that child on a data refresh.

`Some` and `None` are the two cases of the standard `Option<T>`. `Ok` and `Err` are the two cases of `Result<T, E>`. `Ok` without payload denotes success with `Unit`. All other cases are resolved against one declared type. No default branch is allowed for an exhaustive public result.

## 1. The application

```stebe
app SyncUps {
    start Library();

    provide live {
        Database = Files;
        Microphone = SystemSpeech;
        Clock = SystemClock;
        Chime = SystemAudio;
        Settings = SystemSettings;
    }

    provide preview {
        Database = Memory(sample: example);
        Microphone = ScriptedSpeech(permission: Permission.Allowed);
        Clock = ManualClock;
        Chime = SilentAudio;
        Settings = PreviewSettings;
    }

    provide preview Denied extends preview {
        Microphone = ScriptedSpeech(permission: Permission.Denied);
    }

    provide preview RetryWrite extends preview {
        Database = Memory(sample: example, writes: [WriteOutcome.Fail, WriteOutcome.Succeed]);
    }
}
```

These bindings select service implementations, never different views or flows. A preview inheritance clause copies immutable configuration and replaces only named services. Every run gets fresh service instances. This example starts a new live installation with an empty catalogue. The optional recovery action below opens an isolated example catalogue without overwriting an unreadable user file. That example is deliberate product data, distinct from implicitly seeding production with a preview.

## 2. Open the catalogue

```stebe
flow Library() needs { Catalogue } {
    start Loading;

    state Loading {
        show LoadingView();
        enter -> call Catalogue.open() {
            Ok -> become Ready;
            Err(OpenError.Unreadable) -> become Recovery;
        }
    }

    state Recovery {
        show RecoveryView() {
            Retry -> become Loading;
            Examples -> call Catalogue.useExamples() {
                Ok -> become Ready;
                Err(OpenError.Unreadable) -> present alert words.cannotOpen {
                    button words.close -> stay;
                }
            }
        }
    }

    state Ready {
        show TeamList(Catalogue.teams) {
            Add -> present sheet NewTeam();
            Open(team) -> push TeamDetails(team.ref);
            Edit(team) -> present sheet EditTeam(team);
        }
    }
}
```

The list view can emit `Edit` through a swipe or a context menu. Both controls are attached to a particular row. The UI never constructs a team ID. The event carries that immutable snapshot. The compiler knows which record the row represents even if two teams have identical titles. The row can be read even after its source disappears. Its reference can be used to query the latest snapshot, which may be absent.

## 3. Details, history and deletion

```stebe
flow TeamDetails(team: Ref<Team>) needs { Catalogue, Teams, History, Audio, Settings } {
    match Catalogue.find(team) {
        None -> show Unavailable(words.teamRemoved) {
            Back -> return;
        }
        Some(current) -> show TeamPage(current, History.meetings(team)) {
            Edit -> present sheet EditTeam(current);
            Start -> call Audio.permission() {
                Permission.Allowed -> push RecordMeeting(current.ref, Mode.Transcribe);
                Permission.Denied -> present alert words.denied {
                    button words.withoutSpeech -> push RecordMeeting(current.ref, Mode.TimerOnly);
                    button words.settings -> call Settings.open() {
                        Ok -> stay;
                        Err(SettingsError.Unavailable) -> present alert words.cannotOpenSettings {
                            button words.close -> stay;
                        }
                    }
                    button words.cancel role cancel -> stay;
                }
                Permission.Restricted -> present alert words.restricted {
                    button words.withoutSpeech -> push RecordMeeting(current.ref, Mode.TimerOnly);
                    button words.cancel role cancel -> stay;
                }
            }
            Read(meeting) -> push Transcript(meeting.ref);
            DeleteMeeting(meeting) -> present alert words.deleteMeeting {
                button words.cancel role cancel -> stay;
                button words.delete role destructive -> call History.remove(meeting.ref) {
                    Ok -> stay;
                    Err(DeleteError.AlreadyRemoved) -> stay;
                    Err(DeleteError.WriteFailed) -> present alert words.cannotDelete {
                        button words.close -> stay;
                    }
                }
            }
            DeleteTeam -> present alert words.deleteTeam {
                button words.cancel role cancel -> stay;
                button words.delete role destructive -> call Teams.remove(current.ref) {
                    Ok -> return;
                    Err(DeleteError.AlreadyRemoved) -> return;
                    Err(DeleteError.WriteFailed) -> present alert words.cannotDelete {
                        button words.close -> stay;
                    }
                }
            }
        }
    }
}

flow Transcript(meeting: Ref<Meeting>) needs { History } {
    match History.find(meeting) {
        Some(saved) -> show TranscriptPage(saved);
        None -> show Unavailable(words.meetingRemoved) {
            Back -> return;
        }
    }
}
```

Successful deletion publishes the new snapshot before resuming the owner. `AlreadyRemoved` means the backend has refreshed the catalogue and confirmed absence. Returning leaves the caller in place. A live read on a different device can still remove a subject at any time.

## 4. One form, two write contracts

```stebe
flow NewTeam() needs { Teams } {
    own draft = Draft.new(Team);

    show TeamForm(draft, words.newTeam, words.add) {
        Cancel -> discard draft, return;
        Save -> commit draft via Teams.create {
            Ok(saved) -> return;
            Err(WriteError.WriteFailed) -> present alert words.cannotSave {
                button words.keepEditing -> stay;
            }
        }
    }
}

flow EditTeam(team: Team) needs { Teams } {
    own draft = Draft.edit(team);
    start Editing;

    state Editing {
        show TeamForm(draft, team.title, words.done) {
            Cancel -> discard draft, return;
            Save -> commit draft via Teams.update as submitted {
                Ok(saved) -> return;
                Err(UpdateError.WriteFailed) -> present alert words.cannotSave {
                    button words.keepEditing -> stay;
                }
                Err(UpdateError.Changed(latest)) -> become Recover(submitted.proposed, Conflict.Changed(latest));
                Err(UpdateError.Deleted) -> become Recover(submitted.proposed, Conflict.Deleted);
            }
        }
    }

    state Recover(proposed: Team, conflict: Conflict) {
        show CompareEdits(proposed, conflict) {
            Discard -> discard draft, return;
            SaveCopy -> commit draft via Teams.createCopy {
                Ok(copy) -> return;
                Err(WriteError.WriteFailed) -> present alert words.cannotSave {
                    button words.review -> stay;
                }
            }
        }
    }
}
```

A new draft has provisional fields and no durable identity. Editing captures the original key, revision and values exactly once. The form only borrows editable fields. It cannot change the identity, base revision or history. The caller supplies the title and confirmation label. They cannot change what Save means.

The compiler elaborates `commit draft via Teams.update` to validate the current cells, keep errors and focus in the form on invalid input, then freeze a single typed change. No second update or interactive dismissal is possible while that write is outstanding. A matching success closes this instance. A rejection retains the draft. The optional `as submitted` binds the immutable input to the operation, available to all result arms. The discard transition in this example is shorthand for a native discard decision scoped to its exact owner. A clean draft can close immediately. A dirty draft requires the user's choice. A swipe on a dirty form requests that same decision. Save Copy is a product choice in this example. It creates a new identity and never silently resurrects an old one.

## 5. Permission and recording

```stebe
flow RecordMeeting(team: Ref<Team>, mode: Mode) needs { Audio, History } {
    own recording = session Audio.record(team, mode) pause when covered;
    start Running;

    state Running {
        show MeetingPage(recording.snapshot) {
            End -> present alert words.endMeeting {
                button words.resume role cancel -> stay;
                button words.discard role destructive -> discard recording, return;
                button words.saveAndEnd -> become Saving;
            }
            Advance -> match recording.snapshot.position {
                SpeakerPosition.More -> send recording.Advance;
                SpeakerPosition.Last -> present alert words.lastSpeaker {
                    button words.resume role cancel -> stay;
                    button words.saveAndEnd -> become Saving;
                }
            }
        }

        on recording.TimeElapsed -> become Saving;
        on recording.SpeechFailed -> present alert words.speechFailed {
            button words.continueMeeting -> send recording.StopTranscription;
            button words.discard role destructive -> discard recording, return;
        }
    }

    state Saving {
        show SavingView();
        enter -> commit recording via History.append as submitted {
            Ok(meeting) -> return;
            Err(AppendError.WriteFailed) -> become Unsaved(submitted);
            Err(AppendError.TeamRemoved) -> become Orphaned(submitted);
        }
    }

    state Unsaved(note: NewMeeting) {
        show UnsavedMeeting(note) {
            Retry -> become Saving;
            Discard -> discard recording, return;
        }
    }

    state Orphaned(note: NewMeeting) {
        show OrphanedMeeting(note) {
            Discard -> discard recording, return;
        }
    }
}
```

The permission request stays on Details. It can produce an alert without an intermediate loading screen. An alert takes a typed copy entry with a title and optional message. Cancelling a permission prompt revokes the waiting continuation. The OS may remember its own decision. A late reply cannot start a session. The store is responsible for rechecking the current permission before starting the microphone.

A live session is a capability with a typed snapshot, control messages, events and a final value. The Swift owner drives the clock and advances speakers. There is one source for speaker position. The flow controls the presentation. Only events from the current, running session can arrive. Sealing the session on entering Saving ends that event source. Pausing freezes progression under a modal. Resuming uses a fresh generation for callbacks from the producer. A critical event already accepted before a pause is ordered before the pause. The owner must report any persistent failure on resumption. A background timer would instead continue while covered.

In this example, the first commit seals the recording, stops resource acquisition, and freezes one `NewMeeting`. Retrying submits the same value and operation ID. It cannot resume the microphone. Every exit from a state containing a live or sealed recording must account for it. The system Back action is unavailable during recording. The end decision is always offered. A missing team leaves the transcript selectable until the user deliberately discards it. Choosing a different destination for that transcript would be a separate product decision.

## 6. The actual views

```stebe
view LoadingView() { ProgressView(words.loading); }
view SavingView() { ProgressView(words.saving); }

view RecoveryView() emits { Retry; Examples; } {
    ContentUnavailableView(words.cannotOpen) {
        Button(words.retry, emit: Retry);
        Button(words.examples, emit: Examples);
    }
}

view Unavailable(reason: Copy) emits { Back; } {
    ContentUnavailableView(reason) {
        Button(words.back, emit: Back);
    }
}

view TeamList(teams: [Team]) emits {
    Add;
    Open from teams;
    Edit from teams;
} {
    List(teams) { team in
        NavigationLink(emit: Open) { TeamCard(team); }
        .swipeActions { Button(words.edit, emit: Edit); }
        .contextMenu { Button(words.edit, emit: Edit); }
    }
    .navigationTitle(words.teams)
    .toolbar { Button(icon.add, label: words.add, emit: Add); }
}

view TeamCard(team: Team) shows {
    team.title;
    team.attendees.count;
    team.durationMinutes;
} {
    VStack(alignment: .leading, spacing: space.section) {
        Text(team.title).role(cardHeadline);
        HStack {
            Label(team.attendees.count, icon: icon.people);
            Spacer();
            Label(team.durationMinutes, format: .minutes, icon: icon.clock);
        }
        .role(cardMeta);
    }
    .background(team.theme.fill)
    .foregroundStyle(team.theme.ink);
}

view TeamPage(team: Team, meetings: [Meeting]) shows {
    team.title;
    team.durationMinutes;
    team.theme;
    each team.attendees.name;
    each meetings.date;
} emits {
    Edit;
    Start;
    DeleteTeam;
    Read from meetings;
    DeleteMeeting from meetings;
} {
    List {
        Section(words.info) {
            Button(words.start, emit: Start);
            LabeledContent(words.length, team.durationMinutes, format: .minutes);
            LabeledContent(words.theme, team.theme.label);
        }
        Section(words.history) {
            ForEach(meetings) { meeting in
                NavigationLink(emit: Read) { Text(meeting.date, format: .dateTime); }
                .swipeActions {
                    Button(words.delete, role: .destructive, emit: DeleteMeeting);
                }
            }
        }
        Section(words.attendees) {
            ForEach(team.attendees) { person in Text(person.name); }
        }
        Button(words.delete, role: .destructive, emit: DeleteTeam);
    }
    .navigationTitle(team.title)
    .toolbar { Button(words.edit, emit: Edit); }
}

view TeamForm(draft: Draft<Team>, heading: TextValue, confirm: Copy) emits {
    Save;
    Cancel;
} {
    Form {
        Section(words.info) {
            Field(draft.title, label: words.title);
            Slider(draft.durationMinutes, label: words.length);
            Picker(draft.theme, label: words.theme);
        }
        Section(words.attendees) {
            ForEach(draft.attendees) { person in
                Field(person.name, label: words.name);
            }
            .editable(add: words.addAttendee, remove: words.removeAttendee);
        }
    }
    .navigationTitle(heading)
    .toolbar {
        Button(words.cancel, role: .cancel, emit: Cancel);
        Button(confirm, role: .confirmation, emit: Save);
    }
}

view EditSummary(team: Team) shows {
    team.title;
    team.durationMinutes;
    team.theme;
    each team.attendees.name;
} {
    TeamCard(team);
    Text(team.theme.label);
    ForEach(team.attendees) { person in Text(person.name); }
}

view CompareEdits(submitted: Team, conflict: Conflict) emits {
    SaveCopy;
    Discard;
} {
    List {
        Section(words.yourChanges) { EditSummary(submitted); }
        match conflict {
            Conflict.Deleted -> Text(words.teamRemoved);
            Conflict.Changed(latest) -> Section(words.latest) { EditSummary(latest); }
        }
        Button(words.saveCopy, emit: SaveCopy);
        Button(words.discard, role: .destructive, emit: Discard);
    }
}

view MeetingPage(progress: Progress) shows {
    progress.speaker;
    progress.elapsed;
    progress.remaining;
} emits { End; Advance; } {
    VStack(spacing: space.section) {
        ProgressView(value: progress.fraction);
        HStack {
            Text(progress.elapsed, format: .duration).role(timer);
            Spacer();
            Text(progress.remaining, format: .duration).role(timer);
        }
        Spacer();
        SegmentedRing(completed: progress.number, total: progress.total) {
            Text(progress.speaker).role(speakerTitle);
        }
        Spacer();
        Button(icon.forward, label: words.advance, emit: Advance);
    }
    .background(progress.theme.fill)
    .foregroundStyle(progress.theme.ink)
    .toolbar { Button(words.endMeeting, emit: End); }
}

view TranscriptPage(meeting: Meeting) shows {
    each meeting.attendees.name;
    meeting.transcript;
    meeting.date;
} {
    ScrollView {
        VStack(alignment: .leading) {
            ForEach(meeting.attendees) { person in Text(person.name); }
            Text(meeting.transcript).textSelection(.enabled);
        }
    }
    .navigationTitle(meeting.date, format: .dateTime);
}

view UnsavedMeeting(note: NewMeeting) emits { Retry; Discard; } {
    VStack {
        Text(words.cannotSave);
        ScrollView { Text(note.transcript).textSelection(.enabled); }
        Button(words.retry, emit: Retry);
        Button(words.discard, role: .destructive, emit: Discard);
    }
}

view OrphanedMeeting(note: NewMeeting) emits { Discard; } {
    VStack {
        Text(words.teamRemoved);
        ScrollView { Text(note.transcript).textSelection(.enabled); }
        Button(words.discard, role: .destructive, emit: Discard);
    }
}
```

The UI vocabulary is a typed standard library. The platform supplies the native visual implementation. `TextValue` accepts typed copy or display text from a record, never an inline copy literal. A form's `.editable` supplies native collection editing over provisional rows, including stable local row identity and focus. The submitted proposal used by CompareEdits is read-only. Only the original flow retains the right to retry, save a copy or discard. The complete comparison includes attendee names and theme, since counts alone cannot expose those differences.

## 7. Data and operations

```protobuf
syntax = "proto3";
package meetings.v1;
import "buf/validate/validate.proto";
import "google/protobuf/timestamp.proto";

enum Theme {
  THEME_UNSPECIFIED = 0;
  THEME_POPPY = 1;
  THEME_NAVY = 2;
}

message Person {
  string id = 1;
  string name = 2;
}

message Team {
  string id = 1;
  uint64 revision = 2;
  string title = 3;
  int32 duration_minutes = 4 [(buf.validate.field).int32 = {gte: 1, lte: 30}];
  Theme theme = 5 [(buf.validate.field).enum = {defined_only: true, not_in: [0]}];
  repeated Person attendees = 6 [(buf.validate.field).repeated.min_items = 1];
}

message Meeting {
  string id = 1;
  string team_id = 2;
  google.protobuf.Timestamp date = 3 [(buf.validate.field).required = true];
  repeated Person attendees = 4;
  string transcript = 5;
}

message ExampleData {
  repeated Team teams = 1;
  repeated Meeting meetings = 2;
}
```

Here 1–30 is a proposed product range, not a fact inferred from sample data. The live example currently has an unconstrained integer. The generator should accept a slider only if it can represent every admissible value and emit only admissible values. Every palette covers the admissible themes. The exact length units, required presence and unknown enum handling are properties of the imported schema.

```textproto
teams {
  id: "design" revision: 1 title: "Design" duration_minutes: 1 theme: THEME_NAVY
  attendees { id: "a" name: "Alex" }
}
teams {
  id: "eng" revision: 3 title: "Engineering" duration_minutes: 10 theme: THEME_POPPY
  attendees { id: "b" name: "Sam" }
  attendees { id: "c" name: "Jo" }
}
meetings {
  id: "m1" team_id: "eng" date { seconds: 1773133200 }
  attendees { id: "b" name: "Sam" }
  transcript: "Scope agreed"
}
```

```stebe
import proto "meetings.proto";
sample example: ExampleData from "teams.textproto";

entity Team key id version revision;
entity Meeting key id;
reference Meeting.teamId -> Team.id;

enum OpenError { Unreadable; }
enum WriteError { WriteFailed; }
enum UpdateError { Deleted; Changed(latest: Team); WriteFailed; }
enum DeleteError { AlreadyRemoved; WriteFailed; }
enum AppendError { TeamRemoved; WriteFailed; }
enum Conflict { Changed(latest: Team); Deleted; }
enum Mode { TimerOnly; Transcribe; }
enum Permission { Allowed; Denied; Restricted; }
enum SpeakerPosition { More; Last; }
enum SettingsError { Unavailable; }
enum WriteOutcome { Succeed; Fail; }

record Progress {
    speaker: String;
    number: Int;
    total: Int;
    position: SpeakerPosition;
    fraction: Double;
    elapsed: Duration;
    remaining: Duration;
    theme: Theme;
}

record NewMeeting {
    team: Ref<Team>;
    operation: OperationId;
    attendees: [Person];
    transcript: String;
}

session Recording {
    snapshot: Progress;
    input { Advance; StopTranscription; }
    event { TimeElapsed; SpeechFailed; }
    final: NewMeeting;
}

store Catalogue needs { Database } {
    command open() async -> Result<Unit, OpenError>;
    command useExamples() async -> Result<Unit, OpenError>;
    query teams: [Team];
    query find(team: Ref<Team>) -> Option<Team>;
}

store Teams needs { Database } {
    command create(commit value: New<Team>) async -> Result<Team, WriteError>;
    command update(commit value: Change<Team>) async -> Result<Team, UpdateError>;
    command createCopy(commit value: Change<Team>) async -> Result<Team, WriteError>;
    command remove(team: Ref<Team>) async -> Result<Unit, DeleteError>;
}

store History needs { Database } {
    query meetings(team: Ref<Team>) -> [Meeting];
    query find(meeting: Ref<Meeting>) -> Option<Meeting>;
    command append(commit value: NewMeeting) async -> Result<Meeting, AppendError>;
    command remove(meeting: Ref<Meeting>) async -> Result<Unit, DeleteError>;
}

store Audio needs { Microphone, Clock, Chime } {
    command permission() async -> Permission;
    session record(team: Ref<Team>, mode: Mode) -> Recording;
}

service Settings {
    command open() async -> Result<Unit, SettingsError>;
}
```

`entity` and `reference` supply identity information absent from bare Protobuf. The same relation can be imported from an existing schema with explicit keys. `Person` is a value here, including in an archived transcript. Its ID is a collection key, not ownership of a second live person record. `Progress` and `NewMeeting` are local interface products. They do not define additional persisted models. If an app already declares either in its schema it imports that type.

`Database`, `Microphone`, `Clock` and `Chime` are dependencies of Swift implementations. Their Swift service protocols specify reading and conditional writes, permission/transcription, time and playback. Only the store implementations see them. `Settings` is shown as a complete leaf service because the permission flow calls it directly. A compiler derives the dependency closure from the signatures, then checks each named provider. The names of implementations in `provide` resolve to Swift types or factories in their respective targets. Domain logic is identical across worlds.

## 8. What a backend engineer implements

This is the relevant part of the generated Swift interface for the update operation. The compiler also emits the request types, associated error cases and binding. `Change<Team>` exposes the original identity, original revision, validated fields and operation identity. Its constructor belongs to the generated boundary. The Swift service sees no view, modal, flow state, animation or user-facing message.

```swift
protocol TeamUpdating: Sendable {
    func update(_ value: Change<Team>) async -> Result<Team, UpdateError>
}
```

A database writer checks the version and writes atomically, then makes the accepted revision visible to queries before resuming the caller. A rejection publishes no proposed change. Swift is free to implement this with an actor and a separate observable read model. Calling a generated interface is a local Swift call. No per-keystroke serialisation, RPC or database framework is specified.

## 9. Product checks

```stebe
require EditingKeepsHistory(team: Ref<Team>) {
    on Teams.update(change) where change.subject == team
    preserves History.meetings(team);
}

require DetailsCanEdit(team: Ref<Team>) {
    at TeamDetails(team) when Catalogue.find(team) is Some(current)
    offers EditTeam(current) direct;
}

require SaveEdits(original: Team) {
    at EditTeam(original).Editing
    on TeamForm.Save
    commits Teams.update(subject: original.ref, revision: original.revision);
}
```

The first is evaluated on actual Swift snapshots with external mutations held fixed during the observation. Report it as execution evidence. A public rule needs a reachable premise. The second refers to subject identity, not snapshot equality. It checks every eligible invocation of the detail flow in its ready state. Showing Edit only on the list, presenting an editor for a different team or wiring Edit to delete all fail. The third links an event to a consuming operation. It requires the submitted draft from this form, with this identity and base revision. It permits field validation to reject invalid input before the call. Replacing Update with Save Copy in Editing fails even though both operations are type-correct and use the same capability. None of these rules dictates where to put the button. The editor's draft retention follows from the ownership rule without an app-specific assertion.

The resulting route through the programme starts with `Library.Loading`, enters `Library.Ready`, opens `TeamDetails(eng)`, presents `EditTeam(eng)`, receives a write rejection, shows the error above that same draft, returns to editing, retries and returns to `TeamDetails(eng)`. Editing from the list returns to the list. These traces are consequences of the code. No one writes them as a second implementation.
