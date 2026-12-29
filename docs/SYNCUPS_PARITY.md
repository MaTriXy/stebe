# Point-Free SyncUps Parity Status

Honest comparison between upstream [`pointfreeco/syncups`](https://github.com/pointfreeco/syncups) and the current Stebe port in [`examples/syncups/`](../examples/syncups/) built with the `packages/` compiler.

## Capabilities & Architecture

| Feature in `pointfreeco/syncups` | Current `examples/syncups/` status | Status |
|---|---|---|
| Coloured sync-up cards (`Poppy`, `Navy`, `Teal`) with WCAG Light/Dark palettes | `SyncUpThemePalette` checked exhaustively against `SyncUpTheme` proto enum; `.listRowBackground(syncUp.theme.paletteFill)` and `paletteInk` | Matched |
| Create / Edit sheet with title, length stepper (`1...60`), theme `Picker`, attendee add/remove, and validation | `SyncUpEditorFlow` + `SyncUpEditorView` with affine `Draft<SyncUp>`, nominal `Id<SyncUp>?`, inline empty-title error state (`invalidTitle`), and double-submit guard | Matched |
| Detail screen with formatted past meeting dates, attendee list, Edit, Start Meeting, Delete sync-up & Delete meeting | `SyncUpsDetailFlow` + `SyncUpsDetailView` with `.buttonStyle(.borderless)` / `.swipeActions`, native `.alert` confirmation, and `Ok -> pop` back to list | Matched |
| 1-tap `Start Meeting` with speech authorization prompt (`NSSpeechRecognitionUsageDescription`), denied/restricted recovery, and working `Open Settings` | `SyncUpsRecordingFlow` + `LiveSpeechRecognizer` (`nonisolated` TCC callback for Swift 6 safety) + `LiveSystemSettings` (`StebeSystemCapabilities.openAppSettings()`) | Matched |
| Live 1-second ticking meeting timer with custom `MeetingArcShape: Shape` and speaker advancement | `TimelineView(.periodic(from: .now, by: 1.0))` + `MeetingArcShape` + `Next Speaker` + native `End meeting?` alert (`Save and End`, `Discard`, `Resume`) | Matched |
| Atomic JSON disk persistence + corrupt-file load error recovery | `FilePersistence` under Application Support + `SyncUpsLoadErrorView` recovery | Matched |
| Live audio recording & speech-to-text transcription (`AVAudioEngine` + `SFSpeechAudioBufferRecognitionRequest`) | Authorization flow is live, but audio capture and live transcript streaming are not yet ported to `examples/syncups/` | Not yet ported |
| Sound effect chime (`ding.wav`) on speaker transitions | Not yet ported to `examples/syncups/` | Not yet ported |
| Automatic end-of-meeting auto-finish when timer reaches 0 | Manual `End Meeting` works; automatic end-of-timer finish is not yet ported | Not yet ported |
| Automatic `@FocusState` focus jump on newly added attendees | `@FocusState` is supported by the compiler, not yet wired into `SyncUpEditorView` | Not yet ported |

## Compiler Guarantees Verified on SyncUps

- **Nominal entity IDs:** `Id<SyncUp>` and `Id<Meeting>` are distinct types generated directly from `syncups.proto` (`[(stebe.id) = "SyncUp"]`); passing a `Meeting` ID where a `SyncUp` ID is expected fails compilation (`E_NOMINAL_ID_MISMATCH`).
- **Affine drafts:** `Draft<SyncUp>` and `Draft<Meeting>` must be committed or explicitly discarded on every exit path (`E_DRAFT_NOT_DISCHARGED`).
- **Exhaustive typed throws & no silent failure swallowing:** Every store/capability failure enum case is verified in Stebe (`E_UNHANDLED_FAILURE`), emitted as Swift 6 `async throws(<Failure>)`, and silently staying on a non-error state after `Err(...)` is rejected (`E_SILENT_FAILURE`).
- **Single-command full onion build:** Plain `stebe build examples/syncups` compiles and signs the Swift 6 iOS 27 Simulator `.app` (with auto-derived `NSSpeechRecognitionUsageDescription` and `NSMicrophoneUsageDescription` in `Info.plist`), renders all 19 native iPhone screen/state PNGs via Mac Catalyst, runs optical layout redline (`0` errors), and emits the compiler-derived `canvas_graph.json` for `stebe serve`.
