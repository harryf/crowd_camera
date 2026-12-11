---
phase: climbing
progress: 10/17
task: iPhone app photographing the laughing audience at shows
slug: crowd-camera
project: crowd-camera
started: 2026-12-11T11:45:00+01:00
updated: 2026-12-11T12:05:00+01:00
---

## Problem

The ads that work are a real laughing face from the room with the crowd behind it (meta-ads bank, rule of 26 Sep 2026). Such photos exist only when somebody happens to shoot at the right second. Most laughs go unrecorded.

## Vision

Harry stands the phone by the stage, taps Start show and forgets it. After the show the album "Crowd Camera" holds a few dozen sharp photos of people mid-laugh, and some are good enough for the website's moments and the next ad set.

## Out of Scope

Choosing, cropping or captioning photos for ads (the bank tools do that). Importing into the site gallery (`build-gallery-data.rb import` takes a folder). Video. An App Store release. Deleting a guest's photo on request is done by hand in Photos.

## Principles

- Sound says when, faces say which: the microphone times the burst, the faces pick the keepers.
- The logic runs on the Mac too, so thresholds are set on real recordings, not at a show.
- The phone must not disturb the room: no light, no click.

## Constraints

- No paid Apple developer account: free Apple ID signing, 7 day expiry.
- iPhone 15 Pro, fixed by the stage, on battery for a whole show.
- Kept photos go to a Photos album.
- Swift for the app (no other way to the camera); no Python.

## Goal

"I want to build an app for my iPhone (15 Pro) for comedy shows which would watch the audience and take photos automatically when the audience is laughing, that can be used as moments on the IN YOUR FACE Comedy website and also for meta ad campaigns." Done is: the app runs a whole show on Harry's phone and leaves laughing audience photos in the album.

## Claims

- [x] C1: Apple's sound classifier offers laughter, applause and cheering classes on this OS.
- [x] C2: On a real set recording with the comedian on the PA, the listener finds laughs where Harry's own notes put them and none in a stretch he marked as setup.
- [x] C3: `LaughTrigger` needs two loud readings, ends on quiet, cuts long roars, rests between laughs (tests).
- [x] C4: `FaceScorer` finds faces in real room photos and gives the visibly laughing face the highest worth (two photos checked by eye).
- [x] C5: `BurstPicker` keeps the best N above a floor (tests).
- [x] C6: `scripts/test.sh` passes.
- [x] C7: The app compiles for iOS 17 with no warnings from its own code.
- [x] C8: The built app's Info.plist carries camera, microphone and photo library texts and file sharing.
- [x] A1: Anti: no photo flash and no code path that plays a sound.
- [x] C9: `scripts/install.sh` puts the app on Harry's phone with his free Apple ID.
- [ ] C10: On the phone, Start show asks for camera, microphone and Photos once and shows the live picture (after: C9).
- [ ] C11: A laugh in the room makes a burst and saves photos into the album "Crowd Camera" (after: C10).
- [ ] C12: Photos come out upright in portrait and in landscape (after: C10).
- [ ] C13: With the ring switch on silent no shutter sound is heard (after: C10).
- [ ] C14: The phone lasts a full show (about 2.5 h) on battery; `log.jsonl` shows the drain (after: C11).
- [ ] C15: The show folder with `log.jsonl` and `room.m4a` is visible in the Files app (after: C11).
- [ ] Antecedent C16: After a real show at least five kept photos show a face mid-laugh, sharp, with the crowd behind, that Harry would put in the bank (after: C11).

## Not yet specified

- How dark ROBIN's and the Brew room are for the 1/60 s shutter cap; may need a slower cap or the 1x lens only.
- Whether 79 laughs in 41 minutes (two photos each) is too many to sort; Low sensitivity or keep 1 are the levers.
- A face gate while listening (shoot only when faces react) to save battery and shots.
- An app icon.

## Test Strategy

| isc | type | check | threshold | tool |
|---|---|---|---|---|
| C1 | bash | swift script lists classifier labels | laughter present | bash |
| C2 | bash | `crowdlab listen` on the 28 Nov set against `phone_heckle/timing.md` | laughs inside 13:15 to 14:22, none 12:53 to 13:08 | bash |
| C3, C5, C6 | bash | `scripts/test.sh` | 18 pass | bash |
| C4 | screenshot | `crowdlab faces --detail` beside the photo | top worth is the laughing face | Read |
| C7 | bash | `xcodebuild ... -sdk iphoneos` | BUILD SUCCEEDED, no warnings in App or CrowdCore | bash |
| C8 | bash | `plutil -p` on the built Info.plist | four usage keys | bash |
| A1 | rg | `flashMode`, `AudioServices`, `AVAudioPlayer` | flash off only, no players | rg |
| C9 to C15 | manual | Harry's phone | as claimed | manual |
| C16 | manual | Harry's verdict on the album | five or more | manual |

## Decisions

- 2026-12-11 Harry chose: native app, fixed by the stage on battery, Photos album.
- 2026-12-11 Listener: Apple's built in classifier, 1 s window, 75% overlap, a reading every 0.25 s. A 0.5 s window found 61 laughs against 79 and lower peaks, so 1 s stays.
- 2026-12-11 Face scoring uses Vision lip landmarks (mouth opening over width, mouth width over face) because Vision has no smile score and MediaPipe would need CocoaPods. Ramps set on twelve gallery photos: opening 0.08 to 0.45, width 0.28 to 0.45. It ranks frames of one laugh well enough; it is not a judge of ad quality.
- 2026-12-11 Battery: sensor at 15 fps, preview off and screen at 2% while dark, no video analysis. Faces are scored on stills after the burst only.
- 2026-12-11 Shutter capped at 1/60 s so laughing faces stay sharp, at the price of noise.
- 2026-12-11 12 megapixel stills, HEVC, balanced quality: about three shots a second.
- 2026-12-11 The project file is hand written with folder references, so new files need no project edit. No second look was run: nothing is published and nothing is on a phone yet.

## Verification

- C1: swift script, 303 labels incl. laughter, giggling, belly_laugh, applause, cheering.
- C2: `crowdlab listen` on the 41 min set: 79 laughs; 13:17, 13:24, 13:36, 13:44, 13:54, 14:00, 14:06 and 16:57, 17:07, 17:19 match timing.md; test `findsTheHeckleLaughsInTheRealRecording`.
- C3, C5, C6: `scripts/test.sh`, 18 tests in 4 suites passed.
- C4: IMG_4472 (two men laughing, worth 0.316 and 0.174) and IMG_1764 (foreground man laughing, worth 0.361, top) read by eye.
- C7, C8: xcodebuild Debug iphoneos BUILD SUCCEEDED, one warning (Apple's metadata tool); plutil shows the keys.
- A1: rg, see commit.
- C9: `scripts/install.sh` on 11 Dec 12:15: BUILD SUCCEEDED, "App installed", listed by `devicectl device info apps`.

## Remaining Work

- First install and a living room test (C9 to C13, C15), then a real show (C14, C16).
- Tune thresholds from the first show's `log.jsonl` and `room.m4a`.
