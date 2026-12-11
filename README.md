# Crowd Camera

An iPhone app for IN YOUR FACE shows. The phone stands by the stage and faces the crowd. It listens for laughter, takes a burst of photos during each laugh, keeps the ones with the best laughing faces and saves them to the album "Crowd Camera" in Photos.

## Put it on the phone

No paid developer account is needed, only an Apple ID.

1. Once: open Xcode, Settings, Accounts, add your Apple ID.
2. Once: on the phone, Settings, Privacy & Security, Developer Mode, on. The phone restarts.
3. Plug the phone into the Mac, unlock it, tap Trust.
4. Run `scripts/install.sh`.
5. First time only: on the phone, Settings, General, VPN & Device Management, trust your Apple ID.

A free Apple ID signs the app for 7 days. After that it will not open: plug in and run `scripts/install.sh` again. Photos and logs stay.

## At a show

1. Flip the ring switch to silent, or every photo clicks.
2. Charge the phone first. It runs on battery with the camera on all night.
3. Stand it by the stage, facing the crowd, faces lit if you can.
4. Pick the lens (1x is best in the dark) and tap Start show.
5. The screen goes black after 30 seconds. Tap to wake it.
6. Tap Stop at the end. The photos are in Photos, album "Crowd Camera".

The white bar is the laugh level; the red line is where the camera fires. Low, Medium and High move that line. "Keep 2 per laugh" is how many photos of each laugh are saved. The round camera button takes one photo by hand.

Each show also leaves a folder in the Files app (On My iPhone, Crowd Camera) with `log.jsonl` (every laugh, every score, battery) and `room.m4a` (the sound, when Sound is on). Those are for tuning.

## On the Mac

| Command | What it does |
|---|---|
| `scripts/test.sh` | runs the tests |
| `swift run crowdlab listen <audio>` | lists the laughs the phone would hear in a recording |
| `swift run crowdlab faces <photo>... --detail` | scores photos the way the phone does |
| `scripts/install.sh` | builds and installs on the phone |

## How it is built

`Sources/CrowdCore` holds the logic and runs on both Mac and phone: `RoomSound` (Apple's sound classifier reduced to laugh, cheer, speech), `LaughTrigger` (start and end of a laugh), `FaceScorer` (Apple Vision lip landmarks: mouth opening and width per face), `BurstPicker` (which shots to keep). `App/` is the phone side: `Camera`, `Listener`, `PhotoAlbum`, `ShowLog`, `Show` (the glue) and `ShowView`. The Xcode project compiles both folders as they are; a new Swift file needs no project edit.

Claims and evidence are in `ISA.md`.
