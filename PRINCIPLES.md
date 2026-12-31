# Stebe engineering principles

<!-- Written by AI on 2026.12.31 by model GPT-6.3 Astra. -->

Stebe should make a good native interface easier to build and a regression harder to miss. The compiler must earn that claim on changes a person can see or feel.

## 1. Start with the decision under the person's finger

A button has a label, a role, a subject and an effect. Check the relationship between them. The type of a record ID tells us what sort of record it identifies. The row binding tells us which record the person chose. A control that only appears when a list has entries cannot let someone create the first entry.

## 2. Make the common case native

Use ordinary SwiftUI composition and native platform controls. Let people change a layout, translate its copy or give an app its own visual character without rewriting its behaviour. A rule that rejects a good alternative needs a narrower premise. Reserve hard errors for contradictions, unsafe behaviour and promises the programme explicitly makes. Show judgement calls in context.

## 3. Give each fact one owner

Resolve the action in the compiler. Use that result for checking, generation and comparison. The viewer consumes the result. A new interpretation of source text in a viewer, prompt or build script is a second compiler. Fix the original analysis instead.

The Swift emitter accepts the checked programme itself. A separate list of successful reports cannot authorise another tree. Keep partial analysis available to editors when a programme fails.

## 4. Specify what must remain possible

For each applicable state, required actions must be available and enabled actions must be permitted. Combine legitimate alternatives before looking for a counterexample. Check the subject and destination across a call. Do not infer the meaning of an operation from an English label.

Distinguish a direct action from a shortcut. Keep the conditions on a control when forwarding it through another view. If the compiler cannot establish an explicit requirement, show the missing case or explain the limit.

## 5. Give work an owner and a lifetime

Capture the values the person submitted before suspending. A late reply may finish a submitted write, but it cannot close a new editor, replace a newer query or pop another invocation of the same route. Make cancellation, serialisation and error recovery explicit. Discarding an edit and committing it have different effects.

## 6. Check the checker

Start with a working programme. Plant a plausible mistake and require the specific failure. A syntax error, harness crash or unrelated failure proves nothing about the intended rule. Keep a valid alternative beside the broken case. For a finite model, assert the property and show that the model detects a deliberately broken version.

Exercise generated Swift independently. If a test sends the Save event directly, it cannot establish that tapping Save sends that event. A native test should tap the installed control and check the resulting data after relaunch.

## 7. State the limits

A proof describes a property of a specified model. A build demonstrates compilation. A render shows one state in one environment. A native run shows what happened during that run. Give unknown results the same visibility as successes. Be explicit about trusted Swift and Apple runtime behaviour. Keep taste and product judgement with the person building the app.

## 8. Keep the feedback loop short

Check a change at the earliest layer that can decide it. Compare incremental outputs with fresh builds after an edit and its reversal. Measure the time until a change is reviewable. A quick stale preview is a failure. Put permanent checks in the language, Blood tests or the existing task runner. Remove duplicated work as the compiler learns to enforce a rule.

## Applying these principles

See [ownership and review](docs/invariants.md), [trust boundaries](docs/defaults.md) and [the runnable checks](README.md#verification). The compiler reports individual diagnostics through [its registry](docs/ERROR_CODES.md). The repository checker prints its own guarantees and their limits.

The [Blood architecture rules](https://github.com/anomalyco/blood/blob/6162b39a0fb79f8cb1592a82b21f7e2a642530b7/docs/invariants.md), [checked compilation units](https://github.com/anomalyco/blood/blob/v0.0.26/compiler/prove/verify_bir.blood) and [verification library](https://github.com/anomalyco/blood/tree/v0.0.26/pkg/verify) informed this design. In Stebe the last step is the native interaction.
