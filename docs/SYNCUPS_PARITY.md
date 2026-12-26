# Point-Free SyncUps Structural Parity Audit

Comparison between upstream [`pointfreeco/syncups`](https://github.com/pointfreeco/syncups) (`main`) and the pure-Stebe port in [`lang/examples/syncups/`](../lang/examples/syncups/).

## Live Capabilities & Service Boundary

| Upstream (`pointfreeco/syncups`) | Stebe Port (`lang/examples/syncups/`) | Status |
|---|---|---|
| `ContinuousClock` 1-second timer (`RecordMeetingModel.startTimer`) pausing while an alert is open (`where alert == nil`) | `Clock.sleepOneSecond()` (`LiveClock` uses `ContinuousClock().sleep(for: .seconds(1))`) driven by `session recordingSession on recording` with `isModalPresented` pause predicate; deterministic `FixedClock` / `SteppingClock` in previews & tests | Matched |
| `SFSpeechRecognizer` + `AVAudioEngine` live partial transcription (`LiveSpeechClient`), authorization flow (`.notDetermined`/`.authorized`/`.denied`/`.restricted`), failure marker (`" ❌"`), and failure alert | `SpeechRecognizer` service (`LiveSpeechRecognizer` in `Adapters/LiveAdapters.swift` requesting both speech and microphone permission, activating `AVAudioSession` `.playAndRecord` / `.measurement`, streaming via `Speech` + `AVFAudio` with clean teardown; `Info.plist` derives `NSSpeechRecognitionUsageDescription` & `NSMicrophoneUsageDescription` automatically from adapter imports; deterministic worlds for previews & tests) | Matched |
| `SoundEffectClient` (`ding.wav` loaded on recording start, played on every speaker transition) | `SoundPlayer` service (`LiveSoundPlayer` in `Adapters/LiveAdapters.swift` using `AVAudioPlayer` loading `ding.wav` or synthesized 880 Hz PCM WAV chime fallback; `PreviewSoundPlayer` in previews & tests) | Matched |
| `OpenSettings` dependency opening iOS app settings from the speech-denied alert | `SystemSettings` service (`LiveSystemSettings` via `StebeSystemCapabilities.openAppSettings()`; `PreviewSystemSettings` in previews) | Matched |
| `@Shared(.fileStorage(...))` JSON persistence on disk + corrupt-file load error recovery | `Persistence` service (`FilePersistence` atomic JSON under Application Support + corrupt-file error detection and non-destructive recovery flow; `InMemoryPersistence` / `FailingPersistence` worlds) | Matched |
| `@FocusState` on `SyncUpFormView` (`Field.title`, `Field.attendee(id)`) | First-class Stebe `focus focusedField: SyncUpFormFocus = .title;` on `SyncUpFormSheet` and `focus focusedAttendeeId: String;` on `SyncUpAttendeesEditor` compiling to `@FocusState` + `.focused(...)`, moving focus to newly added attendees and the nearest remaining attendee on `.onDelete` | Matched |
| Swipe-to-delete on past meetings and form attendees | `.onDelete(perform: store.deleteMeetingsHandler(for: syncUp.id))` on past meetings and `.onDelete(perform: syncUp.deleteAttendees)` on form attendees | Matched |
| Speech denied / restricted alerts' "Continue without recording" pushing `RecordMeeting` | Parameterized `alert speechDenied(syncUpId: String)` and `alert speechRestricted(syncUpId: String)` with `button SyncCopy.continueNoRecord -> emit store.beginRecording(syncUpId), push recording(syncUpId);` | Matched |

## Compiled SwiftUI View Parity

| Upstream File | Stebe Module(s) | Compiled SwiftUI Primitives & Notes |
|---|---|---|
| `SyncUpsList.swift` | `SyncUpsFlow.stebe`, `SyncUpCard.stebe`, `SyncUpsListScreen.stebe` | `NavigationStack(path:)`, `List`, `ForEach`, `NavigationLink(value:)`, `.listRowBackground`, `.navigationTitle`, `.toolbar` `.primaryAction` `+`, `ContentUnavailableView` load error recovery, plus swipe/context-menu Edit shortcuts |
| `SyncUpDetail.swift` (`SyncUpDetailView`, `MeetingView`) | `SyncUpDetailScreen.stebe`, `MeetingTranscriptScreen.stebe`, `SyncUpsFlow.stebe` | `List` sections (`Sync-up Info`, `Past meetings`, `Attendees`, destructive `Delete`), `Label`, `Text(duration, format: .units())`, `Text(date, style: .date/.time)`, `.toolbar` Edit button, `.alert` for delete/speech denied/speech restricted, `ScrollView` transcript viewer |
| `SyncUpForm.swift` | `SyncUpFormSheet.stebe`, `SyncUpFormControls.stebe` | `NavigationStack`, `Form`, `TextField` with `@FocusState` / `.focused`, `Slider(in: 5...30, step: 1)`, `Picker` over all `SyncUpTheme` palette cases, dynamic attendee `ForEach` + `.onDelete` + `New attendee`, `.cancellationAction` / `.confirmationAction` toolbar items |
| `RecordMeeting.swift` | `RecordMeetingScreen.stebe`, `MeetingComponents.stebe`, `SyncUpsFlow.stebe` | `ZStack`, `RoundedRectangle` theme background, `ProgressView` header, `Time Elapsed` / `Time Remaining` formatted `Duration`, `SegmentedRing` (`SpeakerArc` equivalent) with mic overlay, `Speaker X of Y` / `No more speakers.` footer, `forward.fill` button, `.navigationBarBackButtonHidden(true)`, `.cancellationAction` `End meeting`, `.alert` for `endMeeting`, `endMeetingSaveOnly`, and `speechFailed`, `.task(id:)` live session |

## Intentional Architectural Differences

1. **Zero handwritten SwiftUI or third-party dependencies:** Upstream imports `Dependencies`, `Sharing`, `SwiftUINavigation`, `Clocks`, `IdentifiedCollections`, and `IssueReporting`. The Stebe port emits self-contained native SwiftUI + `@Observable` + Swift 6 typed throws with zero third-party packages and zero handwritten `import SwiftUI` or `import UIKit`.
2. **Domain types in `.proto` + `.textproto`:** `SyncUp`, `Attendee`, `Meeting`, `SyncUpTheme`, and `SpeechAuthStatus` live in `syncups.proto` with deterministic fixture data in `default_syncups.textproto`, checked at compile time for enum palette exhaustiveness and referential integrity.
3. **Explicit flow state machine (`FlowIR`) instead of optional alert/sheet bindings:** Modal exclusivity, dismissibility, acyclic push stacks (including alert `push` buttons via `E_NAV_CYCLE`), single-source `speakerIndex`, and control-to-action wiring are verified statically at compile time and across 10 compiled journeys (including live async `session` execution and consecutive speech-denied meetings) + 500-step `FlowIR` differential bisimulation.
4. **Live focus initialization isolated from static export:** `@FocusState` auto-focuses the title field on live launch (`#if !STEBE_EXPORT_HOST`) so static storyboard captures are never obscured by an unplanned software keyboard.
5. **List-level Edit actions:** Added trailing `.swipeActions` and `.contextMenu` Edit entries on `SyncUpsMainFlow.list` so the shared `SyncUpFormSheet` editor is verified across both list and detail entry points.
