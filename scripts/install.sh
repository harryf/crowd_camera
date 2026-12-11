#!/bin/sh
# Builds Crowd Camera and puts it on the iPhone that is plugged in.
# With a free Apple ID the app stops opening after 7 days: run this again.
#   scripts/install.sh            first iPhone found, team from Xcode
#   TEAM=ABCDE12345 DEVICE=<id> scripts/install.sh
set -e
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

if [ -z "$TEAM" ] && [ -f Local.xcconfig ]; then
  TEAM="$(sed -n 's/^DEVELOPMENT_TEAM *= *//p' Local.xcconfig | head -1)"
fi
if [ -z "$TEAM" ]; then
  TEAM="$(defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier 2>/dev/null | sed -n 's/.*teamID = \"*\([A-Z0-9]\{10\}\)\"*;.*/\1/p' | head -1)"
fi
if [ -z "$TEAM" ]; then
  echo "No Apple team found. In Xcode: Settings, Accounts, add your Apple ID." >&2
  echo "Then run again, or write DEVELOPMENT_TEAM = <team id> into Local.xcconfig." >&2
  exit 1
fi

if [ -z "$DEVICE" ]; then
  DEVICE="$(xcrun devicectl list devices 2>/dev/null | awk '/iPhone/ && !/unavailable/ { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9A-F-]{25,}$/) { print $i; exit } }')"
fi
if [ -z "$DEVICE" ]; then
  echo "No iPhone found. Plug it in, unlock it, tap Trust, and turn on" >&2
  echo "Settings, Privacy & Security, Developer Mode." >&2
  exit 1
fi

echo "Team $TEAM, device $DEVICE"
xcodebuild -project CrowdCamera.xcodeproj -scheme CrowdCamera -configuration Release \
  -destination "id=$DEVICE" -derivedDataPath build/dd -allowProvisioningUpdates \
  DEVELOPMENT_TEAM="$TEAM" build | tail -3
xcrun devicectl device install app --device "$DEVICE" build/dd/Build/Products/Release-iphoneos/CrowdCamera.app
echo "Installed. First time: on the phone, Settings, General, VPN & Device Management, trust your Apple ID."
