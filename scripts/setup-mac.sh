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
# Use Xcode for this script without changing the system-wide setting (no sudo needed).
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
if ! xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
  echo "Finishing Xcode's first-launch setup (license + components; asks for your Mac password)…"
  sudo xcodebuild -license accept
  sudo xcodebuild -runFirstLaunch
fi
xcodebuild -version | sed -n 1p

step "2/6 Checking the iOS simulator runtime"
if ! xcrun simctl list runtimes | grep "iOS" >/dev/null; then
  echo "Downloading the iOS simulator (several GB, one time)…"
  xcodebuild -downloadPlatform iOS
fi

step "3/6 Installing XcodeGen"
XCODEGEN_HOME="$HOME/.local/xcodegen-dl/xcodegen"
if command -v xcodegen >/dev/null 2>&1; then
  XCODEGEN="$(command -v xcodegen)"
else
  if [[ ! -x "$XCODEGEN_HOME/bin/xcodegen" ]]; then
    echo "Downloading XcodeGen from GitHub (no Homebrew or password needed)…"
    mkdir -p "$HOME/.local/xcodegen-dl"
    curl -fsSL -o "$HOME/.local/xcodegen-dl/xcodegen.zip" \
      https://github.com/yonaskolb/XcodeGen/releases/latest/download/xcodegen.zip
    unzip -qo "$HOME/.local/xcodegen-dl/xcodegen.zip" -d "$HOME/.local/xcodegen-dl"
  fi
  # Run it from its own folder so it finds its settings presets in ../share.
  XCODEGEN="$XCODEGEN_HOME/bin/xcodegen"
fi
"$XCODEGEN" --version

step "4/6 Generating Scrll.xcodeproj"
"$XCODEGEN" generate
mkdir -p "$ROOT/build"

step "5/6 Picking an iPhone simulator"
# Prefer a regular "iPhone NN Pro"; set SIM_NAME="iPhone 17" (etc.) to pick another.
UDID="$(xcrun simctl list devices available -j | SIM_NAME="${SIM_NAME:-}" /usr/bin/python3 -c '
import json, os, re, sys
devices = json.load(sys.stdin)["devices"]
phones = [d for k, v in devices.items() if "iOS" in k for d in v if d["name"].startswith("iPhone")]
want = os.environ.get("SIM_NAME")
def rank(d):
    n = d["name"]
    if want: return 0 if n == want else 1
    if re.fullmatch(r"iPhone \d+ Pro", n): return 0
    if re.fullmatch(r"iPhone \d+", n): return 1
    if "Duo" in n: return 3
    return 2
if phones:
    newest = lambda d: -int((re.findall(r"\d+", d["name"]) or ["0"])[0])
    print(sorted(phones, key=lambda d: (rank(d), newest(d)))[0]["udid"])
')"
[[ -n "$UDID" ]] || fail "No iPhone simulator found. Open Xcode → Settings → Components and install an iOS simulator."
NAME="$(xcrun simctl list devices | grep "$UDID" | sed -E 's/^ *([^(]+) \(.*/\1/' | sed -n 1p)"
echo "Using: $NAME ($UDID)"
xcrun simctl boot "$UDID" 2>/dev/null || true
# Older Xcodes ship Simulator.app; Xcode 27 shows simulators inside Xcode. Either is fine.
open -a "$DEVELOPER_DIR/Applications/Simulator.app" 2>/dev/null || open -b com.apple.iphonesimulator 2>/dev/null || true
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
