# Stebe in the author's words

<!-- Collected by DeepSeek V4.1 Flash 1214 and checked by GPT-6.3 Astra on 2026.12.28. Post text by @jjpcodes. -->

These are 24 public posts and replies by [@jjpcodes](https://x.com/jjpcodes) from 24–26 December 2026. The dates link to the originals, including their images and conversation context. Short links are expanded. The posts describe experiments and goals at the time. For current behaviour see the [language reference](../lang/LANGUAGE.md).

## [2026-12-24 00:30 UTC](https://x.com/jjpcodes/status/2135895920357126455)

> new experiment: a SwiftUI framework that is 1:1 linked with a design tool - compile your app, and the full set of screens, in real SwiftUI, is put on an HTML canvas that you can review.
>
> *every* screen present by design so your agent can't miss/forget stuff, instant feedback (since the app code builds the canvas directly), and immediate visibility into the flows of your app
>
> adds deterministic linters and compiler to ensure that a bunch of the most common agent crimes against UI are impossible, the code won't even compile. enforces using a design system
>
> oh and you can comment on it in the canvas to share feedback with your agent like @paper does
>
> anyone interested in this?

## [2026-12-24 01:04 UTC](https://x.com/jjpcodes/status/2135904411981652346)

> cooking some more....
>
> this is cool because the app and the design review are inextricably linked, they can never go out of sync https://x.com/jjpcodes/status/2135904411981652346/photo/2

## [2026-12-24 08:52 UTC](https://x.com/jjpcodes/status/2136022293310488684)

> @AbeBurnett it's designed to compile as part of the app compilation process, so whenever you compile your app, these outputs are generated too, so it's always in sync
>
> performance goal is max a couple of seconds or less to compile and output them for a moderate app!

## [2026-12-24 12:35 UTC](https://x.com/jjpcodes/status/2136078395695829247)

> @qhuy_uxheavy thanks! i saw that but it seems paid and like a couple million LOC haha? although the more models i throw about this, the more this seems a really hard problem to solve (the models really struggle and reward hack on this)

## [2026-12-24 12:36 UTC](https://x.com/jjpcodes/status/2136078646624608415)

> @qhuy_uxheavy thanks, sending this to clankers!

## [2026-12-24 14:34 UTC](https://x.com/jjpcodes/status/2136108380099928280)

> thanks!
>
> ideally the idea is for both, primarily for people making new iOS apps so you can quickly see if the agent actually made what you are asking for or some vibed shitty UI that doesn't make sense. being able to see the *entire* app in one place, and think from user flows
>
> but also for existing apps (vibed or not vibed) so you can see the entire app in one place and do smaller targeted re-works

## [2026-12-24 16:07 UTC](https://x.com/jjpcodes/status/2136131763873198462)

> https://github.com/joshp123/stebe here's a repo!
>
> visualise your entire iOS app as a tree of views figuring out how they connect. native swift UI compiling to HTML in the browser without a simulator.
>
> the long-term goal is figma/paper for iOS, but automagically in sync, and with your entire app visible always, as well as guardrails to ensure that UX/UI isn't shitty
>
> caveats: this is turbo-ultra -vibed, it's really shitty, and doesn't do a bunch of the things that i want to, mostly because the models aren't strong enough yet. consider it a tech preview.

## [2026-12-24 16:08 UTC](https://x.com/jjpcodes/status/2136131904470667477)

> https://x.com/jjpcodes/status/2136131763873198462

## [2026-12-24 16:09 UTC](https://x.com/jjpcodes/status/2136132199489450080)

> yeah it's really hard to build lol, the models struggle on this even if you give them really clear specifications about how it works.  they also just ignore your requirements and build something different. which sucks.
>
> https://github.com/joshp123/stebe here's my first attempt, its turbo-vibed and not really what i want but it's at least something!

## [2026-12-24 16:55 UTC](https://x.com/jjpcodes/status/2136143617727009211)

> @fitgamma_dev just added this!

## [2026-12-24 17:13 UTC](https://x.com/jjpcodes/status/2136148395756519889)

> the couple million LOC was from my agent, i guess it lied to me haha.
>
> dessn is almost exactly what i'm going for, thanks for sharing!
>
> great UX work and great design of the peachsim website, i love it. i'm not sure if your direction (simulator first) aligns with what i'm thinking, but for me as a user who builds iOS apps (mostly for myself), currently I pay for paper to design stuff, but this is out of sync with the agent, doesn't reflect the UX at all (isn't swift) and has no guardrails. if you can solve that then i'd end up being a customer! since it's quite a lot of work to build this myself 😆

## [2026-12-24 17:38 UTC](https://x.com/jjpcodes/status/2136154617717342537)

> @natebirdman @qhuy_uxheavy thanks, i would love to try it out, will shoot you a DM!
>
> i'm only pursuing it as an OSS project in the sense that it helps me build other things, it seems like you have much deeper expertise in this area than me and will go way further! (and already are further along) :)

## [2026-12-24 17:58 UTC](https://x.com/jjpcodes/status/2136159573488611645)

> nice to hear! thanks for trying it out :)
>
> yes, i had considered native screenshots as PNGs. the upside is that you get pixel perfect rendering but the downside is that you can't (later) edit the fields in place, which would be good for deslopping agent copy, or making quick edits in the browser like @paper does.
>
> i'm still not sure which choice is the correct one, both have pros and cons. and i came up with the idea about 24 hours ago so the whole thing is very early days :D

## [2026-12-24 21:07 UTC](https://x.com/jjpcodes/status/2136207170261656031)

> ok i'm going full on insane and rewriting this from a swiftui framework and visualization tool to an entire programming language written in blood. will this work? i have no idea. is it a good idea? i also have no idea.

## [2026-12-24 22:01 UTC](https://x.com/jjpcodes/status/2136220725610451077)

> i don't really know yet haha! how would you want it to work?
>
> i'm mostly a backend/infra guy, making iOS apps for personal use.
>
> i've been using tools like @paper to ensure that my agents don't slop up their designs everywhere for review, and for me this was the natural next step.
>
> i don't know how most people use figma really - back in the day at work people sent me a few boards or whatever but i've forgotten it all - so i'm curious what you think/how you like using these tools!

## [2026-12-24 23:57 UTC](https://x.com/jjpcodes/status/2136249938958823535)

> @jtwaleson - comper for ui. plz dont sherlock me

## [2026-12-25 01:01 UTC](https://x.com/jjpcodes/status/2136265925854662662)

> @gabechantayan that's the (eventual) goal, absolutely!
>
> (it's a ton of work wrestling with the agents to build this atm)

## [2026-12-25 20:07 UTC](https://x.com/jjpcodes/status/2136554568234541137)

> not yet, but the project is only 48 hours old so it could go anywhere!
>
> for now i'm focusing on swift because that's a smaller surface area. but it's all OSS so feel free to point a clanker at it and see how far you get.
>
> i changed a bit so you write the UI code in the new stebe language itself, the compiler enforces all the constrains that agents fuck up, whilst wrapping the underlying native swiftUI primitives. the compiler builds the full storyboards for the app at compile time so the entire app is always in sync with storyboards.
>
> if you're interested in testing it out lmk, i can look into adding UI kit too if i can make it work well. i aim to do the same for react native too.

## [2026-12-25 21:08 UTC](https://x.com/jjpcodes/status/2136569700457054292)

> demo of this!
> https://stebe-demo.jjpcodes.com
>
> "Stebe" is now a UI language for agents, written in Blood
>
> i rebuilt Reminders, a flightly clone, and an OSS meeting app in Stebe
>
> Stebe gives you automatic storyboards at compile time, so they're always in sync
>
> it catches all your agents' annoying slop design errors at COMPILE time, so you never have to yell at them for slop design again (in theory)
>
> compiler enforces:
> - design systems
> - radii/spacings
> - proper state handling
> - no ui side effects, effects are all declared
> - strongly typed UI models/world state so everything stays consistent
> - a bunch of other smart stuff that neon came up with that i forgot
>
> linter has built in alignment grids
>
> repo link is still http://github.com/joshp123/stebe
>
> tell your agent to rewrite your app in stebe today and let me know how it went!
>
> same caveats apply about it being turbo vibed :)

## [2026-12-25 21:19 UTC](https://x.com/jjpcodes/status/2136572493389324331)

> @jjacky https://x.com/jjpcodes/status/2136569700457054292?s=46 new UI language for writing iOS apps, compiler builds your app AND storyboards you can comment on; plus the compiler catches all UI crimes at compile time instead of human review time
>
> compiler written in blood

## [2026-12-25 21:20 UTC](https://x.com/jjpcodes/status/2136572722931253262)

> demo here: https://x.com/jjpcodes/status/2136569700457054292?s=46

## [2026-12-26 13:31 UTC](https://x.com/jjpcodes/status/2136817161184088101)

> yeah it's a bit of friction indeed. but if you use a specific framework (or even a programming language, which i ended up on), then you can catch all these bugs deterministically at compile time, shifting left all the feedback - so your agent can't even COMPILE their slop code with stupid side effects that they wrote; it forces them to do it properly first time. this means no more ui tests, no more CI for things like this, they shift left into the language, which means much less wasted time for you.
>
> at least that's the idea. tech preview :)

## [2026-12-26 14:02 UTC](https://x.com/jjpcodes/status/2136825031254839690)

> @MainActorDev got a link to the source code? would like to try it and compare notes!

## [2026-12-26 19:07 UTC](https://x.com/jjpcodes/status/2136901714154262567)

> @mont_py thanks! hope you like it, cooking harder on more improvements
