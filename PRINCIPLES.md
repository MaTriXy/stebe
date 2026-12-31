# Stebe engineering principles

**the ONLY test of the language is “does this make better ux easier and slop/regressions harder?”** if not then you're doing it wrong.

## the language

- we should keep Stebe general. i want to be able to write pretty much anything in Stebe that you can in SwiftUI. how do we do that without making every app look the same?
- writing Stebe UI should be basically as close as possible, if not almost identical, to SwiftUI, so that models can easily write it without getting tripped up on writing shitty UIs. native components everywhere.
- we're only rewriting the UI layer to make agentic iteration more efficient. the business logic is elsewhere. the UI should have zero ambient side effects. you pass it the world state and it will just render the UI.
- explicit beats implicit. no UI escape hatch. if anything can have a side effect outside of our framework, declare it and get a proper compiled interface.
- [you gotta shift left so agents can't even compile the slop UIs](https://x.com/jjpcodes/status/2138248576220135881). if you ever find yourself writing an integration test or a UI test, hang on a fucking second. why isn't this a language feature?
- shift left both in your design and in the language itself. i want formal verification of the compiler itself and the invariants we rely on, as well as proving things that matter to humans about apps written in Stebe at compile time.

## see all of your app at once

- because the compiler knows everything, it should derive everything. [the app and the design review are inextricably linked, they can never go out of sync](https://x.com/jjpcodes/status/2135904411981652346).
- [*every* screen present by design](https://x.com/jjpcodes/status/2135895920357126455) so your agent can't miss/forget stuff. instant feedback, and immediate visibility into the flows of your app.
- the agent should be able to play through the app itself and see what doesn't make sense. as a user you should be able to see immediately with the storyboard how this app works.

## we write quality software

- quality software does not break. it just works. steve jobs would be proud. you never notice any of the work done to make this software good.
- quality software does not demand attention. the best software is quiet, does not announce itself, interrupt you, or ask to be admired. less is more.
- quality software knows its limits and purpose. every megabyte of ram, every cpu cycle, every UI element/button is a claim on your machine and your attention. restraint is respect. what does this software do? what do i want it to do? software that tries to do everything does nothing valuable.
- quality software fixes fast, and fixes itself. nothing is unbreakable. but the user is not a computer janitor. users should never be told to fix something. it should simply fix itself.
- quality software is easy to debug and easy to change. quality software has sensible logging/o11y/telemetry/exception handling by default, without shoehorning it in. failures are easy to trace and fix. logging is a first class citizen.

## how we work

- we always hill climb towards simpler, more oosterhout/zen of python. every design and every change leaves the code it touches with less to understand and fewer moving parts. delete before you add.
- one and only one obvious way of doing things. just compose the native tools, don't write additional software that can break.
- agents use `rg` to read code, so your variables/functions/etc all need really good names. if a name can explain enough context such that it never needs a comment to explain it, it's a good name.
- [code is boring plumbing, model is intelligence/judgement](https://steve-yegge.medium.com/zero-framework-cognition-a-way-to-build-resilient-ai-applications-56b090ed3e69).
- death to JSON, yay to protobuf. strongly prefer proto or other strongly typed interface contracts over stringly-typed shit like JSON.
- [prove the operating path](https://x.com/jjpcodes/status/2082249195985990019) before you add guardrails or tests. we only care about error/failure states that are real, not imagined.
- tests must test a human path not an invented one. prefer no tests over useless tests. can we prove that the tool works by using it to rebuild real applications in Stebe?

Adapted from [@jjpcodes’ engineering principles](https://github.com/joshp123/jjpstack/blob/30922d44d2de0f7fe392c5f2d2d114a36e296afb/skills/engineering/SKILL.md), [Stebe posts](docs/stebe-posts.md) and dictation. Edited for length and transcription errors.

## how we decide what belongs in Stebe

<!-- Written by AI on 2027.01.01 by model gpt-6.3-astra. -->

1. **Leave the design open.** A list can become a grid. Tapping a task must still open that task, even after a reorder. A rule that forces everyone to draw the same screen needs a better formulation.
2. **Make mistakes impossible to express where we can.** Give Swift generation a checked programme. If it can take a raw tree and a separate list of errors, somebody can pass an empty list.
3. **Give each fact one owner.** If the compiler knows what a button does, the storyboard can ask it. A second implementation can agree with the first right up to the edit we need it to catch.
4. **Declare intent once. Infer the consequences.** The author decides whether people must be able to create a task on an empty list. The compiler works out which buttons, branches and handlers fulfil that promise.
5. **Make the verdict predictable.** Show a change that works, the smallest change that breaks it and the reason Stebe gives. Say where the check stops.
6. **Measure how agents work.** Give agents the same unfamiliar app change in Stebe and SwiftUI. Count the repairs they need and the regressions they leave behind. Keep syntax that earns its place.
7. **Time the whole edit.** Start when the file changes. Stop when you can trust the answer about every affected screen. A fast preview of yesterday’s behaviour is a bug.

See the [executable control rules](docs/control-rules.md) and [engineering decisions](docs/invariants.md#changing-the-language). These rules draw on Blood’s [engineering practice](https://github.com/anomalyco/blood/blob/79bd1e01f130a05aec844272b41aa97284749060/AGENTS.md) and [ownership rules](https://github.com/anomalyco/blood/blob/79bd1e01f130a05aec844272b41aa97284749060/docs/features/ownership-spec.md).
