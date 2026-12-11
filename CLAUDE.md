# Crowd Camera

An iPhone app for IN YOUR FACE Comedy shows. The phone stands by the stage facing the crowd, hears laughter, shoots a burst per laugh and keeps the photos with the best laughing faces. After the show the photos get a look, go to a Photos album and can be sent to the Mac in one go. The photos are for the website's moments and for Meta ads.

Harry has no paid Apple developer account. The app is signed with his free Apple ID and stops opening after 7 days; `scripts/install.sh` renews it.

## Read first

| Need | Where |
|---|---|
| What done means, open claims, decisions and why | `ISA.md` |
| How to use the app at a show | `README.md` |
| How each algorithm works and what to tune | `docs/index.html` (live at https://harryf.github.io/crowd_camera/) |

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
scripts/test.sh                                   # tests (34)
swift run crowdlab listen <audio> --csv out.csv   # laughs the phone would hear
swift run crowdlab auto out.csv [--scale 0.6]     # replay the automatic level
swift run crowdlab faces <photo>... --detail      # score photos
swift run crowdlab look <photo> --out x.jpg       # finish a photo (crop, look, labels)
scripts/install.sh                                # build, sign, install on the plugged in iPhone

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
- No Team ID, device id or email in the repo. `install.sh` reads the team from Xcode's settings; `Local.xcconfig` (ignored) can override.
- The repo is public. `lab-out/` and audience photos stay out of it.
- When an algorithm or a default changes, change `docs/index.html` in the same commit.
- No em dashes anywhere. Short sentences, plain words.

## What I can and cannot verify

I can run the tests, the lab, an iOS compile, an install and a launch (`xcrun devicectl`). I cannot see the phone's screen or hear the room. Anything about screens, permissions, capture, rotation or battery is Harry's to confirm; say so and keep the claim open in `ISA.md`.

## State on 11 December 2026

Version 0.2.0 is installed on Harry's iPhone 15 Pro Max. Version 0.1.0 (fixed level, direct save to Photos) worked in a living room test. Nothing of 0.2.0 has been tried yet: `ISA.md` claims C25 to C35 list what to check. No real show has been shot.

After the first show, tune from the show's folder in the Files app (On My iPhone, Crowd Camera): `log.jsonl` has every laugh, burst score, light and battery reading; `room-N.m4a` is the room sound and can be fed to `crowdlab listen`.
