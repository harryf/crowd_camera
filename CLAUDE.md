# Crowd Camera

An iPhone app for IN YOUR FACE Comedy shows. The phone stands by the stage facing the crowd, hears laughter, shoots a burst per laugh and keeps the photos with the best laughing faces. After the show the photos get a look and are sent to the Mac in one go; a copy into a Photos album is optional. A show can take its name from a calendar event. The photos are for the website's moments and for Meta ads.

Harry has no paid Apple developer account. The app is signed with his free Apple ID and stops opening after 7 days; `scripts/install.sh` renews it.

## Read first

| Need | Where |
|---|---|
| What done means, open claims, decisions and why | `ISA.md` |
| How to use the app at a show | `README.md` |
| How each algorithm works and what to tune | `docs/index.html` (live at https://harryf.github.io/crowd_camera/) |
| How the app looks: colours, type, parts, screen layouts | `DESIGN.md`, code in `App/Design.swift` |

## Layout

| Path | Holds |
|---|---|
| `Sources/CrowdCore/` | The logic. Compiles for Mac and iPhone. No UIKit, no AVFoundation capture |
| `App/` | The iPhone side: camera, microphone, storage, Photos, screens |
| `Sources/crowdlab/` | Mac command line lab that runs CrowdCore over real recordings and photos |
| `Tests/CrowdCoreTests/` | Swift Testing tests; `heckle-1128.csv` is real readings from a set |
| `CrowdCamera.xcodeproj/` | Hand written project. `App/` and `Sources/CrowdCore/` are synchronized folders |
| `scripts/` | `test.sh`, `install.sh` |
| `docs/` | The GitHub Pages explainer |
| `lab-out/` | Scratch output of the lab. Ignored by git |

## Commands

```sh
scripts/test.sh                                   # tests (83)
swift run crowdlab listen <audio> --csv out.csv   # laughs the phone would hear
swift run crowdlab auto out.csv [--scale 0.6]     # replay the automatic level
swift run crowdlab replay lab-out/corpus/*.csv --quiet   # automatic level and music gate over many recordings
swift run crowdlab faces <photo>... --detail      # score photos
swift run crowdlab look <photo> --out x.jpg       # finish a photo (crop, look, labels)
scripts/install.sh                                # build, sign, install on the plugged in iPhone
scripts/selftest.sh                               # phone unlocked: start a show, stop at 4 s, print stop time and screen stalls
scripts/icon.sh <logo.png>                        # draw the app icon again from the round logo (ImageMagick)
scripts/tour.sh [folder]                          # phone unlocked: a picture of every screen with made-up shows, copied to lab-out/tour

# compile check for iOS without a phone
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project CrowdCamera.xcodeproj -target CrowdCamera -configuration Debug \
  -sdk iphoneos CODE_SIGNING_ALLOWED=NO SYMROOT="$PWD/build" build
```

## Rules for working here

- Put logic in `Sources/CrowdCore` and test it on the Mac. `App/` should only wire hardware and screens to it. A threshold is changed after a replay in the lab, not by feel.
- `xcode-select` points at the command line tools on Harry's Mac. Set `DEVELOPER_DIR` for anything that needs Xcode (the scripts do). Do not run `sudo xcode-select`.
- Plain `swift test` fails with the command line tools (no test framework on the path). Use `scripts/test.sh`.
- A new Swift file in `App/` or `Sources/CrowdCore/` needs no project edit. Other project changes mean editing `project.pbxproj` by hand; the two build configurations of the target must stay the same.
- The app compiles `Sources/CrowdCore` into its own module, so `App/` files never `import CrowdCore`. The lab and the tests do.
- `String(format:)` with `%@` or `%s` and a Swift `String` crashed the lab twice. Use string interpolation.
- The build must stay free of warnings from our own code.
- Nothing may light up or make a sound during a show: no flash, no audio playback, screen dark.
- Never delete from the Photos library without iOS asking the user. Weeding happens in the app's own show folder.
- A show folder with photos is deleted only after the user confirms. An empty one goes at Stop without asking.
- The calendar is read only (`App/Diary.swift`). No code may write, change or delete an event.
- No Team ID, device id or email in the repo. `install.sh` reads the team from Xcode's settings; `Local.xcconfig` (ignored) can override.
- The repo is public. `lab-out/` and audience photos stay out of it.
- When an algorithm or a default changes, change `docs/index.html` in the same commit.
- No face recognition and nothing stored about who a person is. People are told apart by seat position inside one show only.
- Ad spend and cost figures from the Meta readouts stay out of this repo and its page. Say which way a result points, not the money.
- Nothing on the main thread may wait for the camera or the microphone (`queue.sync`, `setActive`): Stop has to answer at once.
- Screens take colours, sizes and parts from `App/Design.swift` and write none of their own. A new one goes into `Brand` and `DESIGN.md` first.
- The show screen is fixed bands (see `DESIGN.md`): nothing may change the place of the three buttons. After a change to a screen run `scripts/tour.sh` and read the pictures.
- No haptics: a buzz shakes the phone and `Steady` reads it as a move.
- No em dashes anywhere. Short sentences, plain words.

## What I can and cannot verify

I can run the tests, the lab, an iOS compile, an install and a launch (`xcrun devicectl`). With the phone unlocked, `scripts/selftest.sh` runs a start and stop on it and prints timings, `scripts/tour.sh` brings back a picture of every screen and state (made-up shows, no live camera picture, no sheets that open on a tap), and `devicectl device copy from --domain-type appDataContainer` reads a show's `log.jsonl`. Beyond the tour's pictures I cannot see the phone's screen, and I cannot hear the room. Anything about screens, permissions, capture, rotation or battery is Harry's to confirm; say so and keep the claim open in `ISA.md`.

## Test material on Harry's Mac

- `~/Jokebox/audio` with `~/Jokebox/jokebox.db` (project `~/Code/personal/jokebox`): his own sets recorded on the phone by the stage. Since October 2025 they are from the iPhone 15 Pro Max: 133 comedy recordings, 33 hours. Read only. To rebuild the lab copy: list `id` and `audio_path` of `sets` where `kind='comedy'` and `date>='2025-10-01'`, run `crowdlab listen <audio> --csv lab-out/corpus/<id>.csv` on each (about 2.5 minutes with 8 at a time), then `crowdlab replay`.
- Nobody has marked the true laughs in those recordings. They show how a change behaves, not how right it is.
- Ad results: `bun script/meta-insights.ts --days 90` in `~/Code/personal/inyourfacecomedy` (read only) writes `script/meta-out/insights-<date>.json`; ad pictures are in `meta-ads/creative/bank/<set>/<id>-post.png`, their photos named in `meta-ads/bank/*.yml`.

## State on 11 December 2026

Version 0.6.0 is a new look on the same workings (`App/Design.swift`, `DESIGN.md`): show screen in fixed bands so the count no longer pushes the buttons off the screen (Harry's finding), status pill with a colour per state, shows as cards that say where the photos are, one show with the photos first and Select for sharing or deleting several, one photo as a swipe-through pager, two columns when the phone is on its side. `App/Tour.swift` and `scripts/tour.sh` take the pictures; before and after were read. Harry's phone runs with Display Zoom, so the screen is 812 by 375 points, not 932 by 430. Not seen: anything that opens on a tap (Select, the look sheet, the pager's swipe and delete), `ISA.md` C83 to C86.

Version 0.5.0 adds motion sensing (Core Motion, no compass; `Steady`, `Level`, `Position` in `Steady.swift`, `App/Mover.swift`): the show begins once the phone has stood still for 3 s after Start or Resume (the countdown is the longest wait), photos wait while the phone is moved, a new angle gets seats and framing learned again and a new position number on its photos, and a crooked phone's photos are straightened by the look. The self-test on the phone showed the sensors answering without a permission prompt. Every line in `Steady` is a first guess; the show log has `moved`, `settled`, `new_place` and the shaking in each `health` note. Not seen: `ISA.md` C71 to C75.

Version 0.4.1 adds a countdown after Start and Resume (10 s, 0 to 60 under the gear; `Countdown`; Stop calls it off) and learns the room, the seats and the framing again after a pause, in case the phone was moved. Not seen on the phone's screen: `ISA.md` C65 to C68. The self-test skips the countdown (`start(wait: 0)`).

Version 0.4.0 adds show names from a calendar chosen in Settings (`ShowName`, `Diary`), carrying on in the same folder on a second Start, sharing without Photos (the copy to Photos is off by default), a delete after sharing, and no folder for a show without photos. None of that has been seen on the phone's screen: `ISA.md` C60 to C63 are open.

Before it, version 0.3.1 on Harry's iPhone 15 Pro Max: 0.3.0 (music gate, group score, seats) plus his first findings on the phone (show screen sideways only, live battery icon, Stop that never waits on the camera or microphone, no review for an empty show). The self-test passed on 11 Dec (Stop in 13 ms, longest screen stall 208 ms); `ISA.md` C51 to C53 are open, with C25 to C35, C47 and C48. Version 0.1.0 (fixed level, direct save to Photos) worked in a living room test. No real show has been shot.

After the first show, tune from the show's folder in the Files app (On My iPhone, Crowd Camera): `log.jsonl` has every laugh, burst score, light and battery reading; `room-N.m4a` is the room sound and can be fed to `crowdlab listen`.
