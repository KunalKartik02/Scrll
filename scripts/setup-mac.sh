#!/usr/bin/env bash
# Sets up Panelo on a Mac: checks Xcode, installs XcodeGen, generates the project,
# runs all tests in an iPhone simulator, then launches the app there.
#
#   ./scripts/setup-mac.sh              # full setup + tests + launch
#   ./scripts/setup-mac.sh --skip-tests # setup + launch only
set -euo pipefail

SKIP_TESTS=0
[[ "${1:-}" == "--skip-tests" ]] && SKIP_TESTS=1

BUNDLE_ID="org.scrll.panelo"
cd "$(dirname "$0")/.."
ROOT="$(pwd)"

step() { printf '\n\033[1;35m==> %s\033[0m\n' "$1"; }
fail() { printf '\n\033[1;31mError: %s\033[0m\n' "$1"; exit 1; }

[[ "$(uname)" == "Darwin" ]] || fail "This script runs on macOS only."

step "1/6 Checking Xcode"
if [[ ! -d /Applications/Xcode.app ]]; then
  open "macappstore://apps.apple.com/app/id497799835" || true
  fail "Xcode isn't installed. Install it from the App Store (it opened), open it once, then run this script again."
fi
if [[ "$(xcode-select -p)" != /Applications/Xcode.app/* ]]; then
  echo "Pointing command-line tools at Xcode (asks for your Mac password)…"
  sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
fi
if ! xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
  echo "Finishing Xcode's first-launch setup (asks for your Mac password)…"
  sudo xcodebuild -license accept
  sudo xcodebuild -runFirstLaunch
fi
xcodebuild -version | head -1

step "2/6 Checking the iOS simulator runtime"
if ! xcrun simctl list runtimes | grep -q "iOS"; then
  echo "Downloading the iOS simulator (several GB, one time)…"
  xcodebuild -downloadPlatform iOS
fi

step "3/6 Installing XcodeGen"
if ! command -v xcodegen >/dev/null 2>&1; then
  if ! command -v brew >/dev/null 2>&1; then
    echo "Installing Homebrew (asks for your Mac password)…"
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    if [[ -x /opt/homebrew/bin/brew ]]; then eval "$(/opt/homebrew/bin/brew shellenv)"; fi
    if [[ -x /usr/local/bin/brew ]]; then eval "$(/usr/local/bin/brew shellenv)"; fi
  fi
  brew install xcodegen
fi
xcodegen --version

step "4/6 Generating Scrll.xcodeproj"
xcodegen generate

step "5/6 Picking an iPhone simulator"
UDID="$(xcrun simctl list devices available -j | /usr/bin/python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
for runtime in sorted((k for k in devices if "iOS" in k), reverse=True):
    phones = [d for d in devices[runtime] if d["name"].startswith("iPhone")]
    if phones:
        print(phones[-1]["udid"]); break
')"
[[ -n "$UDID" ]] || fail "No iPhone simulator found. Open Xcode → Settings → Components and install an iOS simulator."
NAME="$(xcrun simctl list devices | grep "$UDID" | sed -E 's/^ *([^(]+) \(.*/\1/' | head -1)"
echo "Using: $NAME ($UDID)"
xcrun simctl boot "$UDID" 2>/dev/null || true
open -a Simulator
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl privacy "$UDID" grant photos-add "$BUNDLE_ID" 2>/dev/null || true

if [[ $SKIP_TESTS -eq 0 ]]; then
  step "6/6 Running unit + end-to-end UI tests (watch the Simulator window)"
  rm -rf "$ROOT/build/TestResults.xcresult"
  if xcodebuild test \
      -project Scrll.xcodeproj -scheme Scrll \
      -destination "id=$UDID" \
      -derivedDataPath "$ROOT/build/DerivedData" \
      -resultBundlePath "$ROOT/build/TestResults.xcresult" \
      CODE_SIGNING_ALLOWED=NO > "$ROOT/build/test.log" 2>&1; then
    grep -E "Executed [0-9]+ tests" "$ROOT/build/test.log" | tail -1
    printf '\033[1;32mAll tests passed.\033[0m\n'
  else
    grep -E "error:|failed|Executed [0-9]+ tests" "$ROOT/build/test.log" | tail -30
    fail "Tests failed. Full log: $ROOT/build/test.log  (open build/TestResults.xcresult for screenshots)"
  fi
else
  step "6/6 Skipping tests"
fi

echo
echo "Building and launching Panelo in the simulator…"
xcodebuild build \
  -project Scrll.xcodeproj -scheme Scrll \
  -destination "id=$UDID" \
  -derivedDataPath "$ROOT/build/DerivedData" \
  CODE_SIGNING_ALLOWED=NO > "$ROOT/build/build.log" 2>&1 || fail "Build failed. Log: $ROOT/build/build.log"
APP="$ROOT/build/DerivedData/Build/Products/Debug-iphonesimulator/Scrll.app"
xcrun simctl install "$UDID" "$APP"
xcrun simctl launch "$UDID" "$BUNDLE_ID" >/dev/null

printf '\n\033[1;32mPanelo is running in the Simulator.\033[0m\n'
echo "Tip: drag photos from Finder onto the Simulator window to add them to its Photos library."
echo "To edit and run from Xcode instead: open Scrll.xcodeproj, pick a simulator or your iPhone, press ⌘R."
