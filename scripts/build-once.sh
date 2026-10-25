#!/bin/zsh
# One build + install to the connected iPhone. Called by dev-loop.sh; output goes to build.log.
cd "$(dirname "$0")/.."
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
if [[ -z "${DEVELOPER_DIR:-}" ]]; then
  XC=$(ls -d /Applications/Xcode*.app 2>/dev/null | head -1)
  [[ -n "$XC" ]] && export DEVELOPER_DIR="$XC/Contents/Developer"
fi
LOG=build.log
echo "running" > build.status
{
  echo "=== $(date) ==="
  echo "Developer dir: ${DEVELOPER_DIR:-$(xcode-select -p)}"
  xcodebuild -version
  xcodegen generate || { echo "XCODEGEN FAILED"; echo done > build.status; exit 1; }
  if grep -qx test .rebuild.taken 2>/dev/null; then
    # Newest iOS runtime's first iPhone simulator
    SIM=$(xcrun simctl list devices available | awk -F'[()]' '/^-- iOS/ {sec=$0} /iPhone/ {last[sec]=last[sec]?last[sec]:$2; order=sec} END {print last[order]}')
    echo "Running tests on simulator $SIM"
    xcodebuild -project Mailbag.xcodeproj -scheme Mailbag -destination "platform=iOS Simulator,id=$SIM" \
      -derivedDataPath DerivedData test > DerivedData.build.txt 2>&1
    RC=$?
    grep -v 'doesn.t match' DerivedData.build.txt | grep -E 'error:|warning:|✔|✘|[Tt]est.*(passed|failed)|TEST (SUCCEEDED|FAILED)|Executed' | awk '!seen[$0]++' | head -200
    echo "xcodebuild test exit: $RC"
    echo done > build.status
    exit 0
  fi
  xcrun devicectl list devices 2>&1 | tail -n +1
  DEVICE=$(xcrun devicectl list devices 2>/dev/null | awk '/iPhone/ && /(available|connected)/ {for(i=1;i<=NF;i++) if ($i ~ /^[0-9A-F]{8}-/) {print $i; exit}}')
  echo "Device: ${DEVICE:-none found}"
  xcodebuild -project Mailbag.xcodeproj -scheme Mailbag -configuration Debug \
    -destination 'generic/platform=iOS' -derivedDataPath DerivedData \
    -allowProvisioningUpdates build > DerivedData.build.txt 2>&1
  RC=$?
  grep -E 'error:|warning:|BUILD (SUCCEEDED|FAILED)|Signing|[Pp]rovision' DerivedData.build.txt | grep -v '^note:' | awk '!seen[$0]++' | head -200
  echo "xcodebuild exit: $RC"
  APP=DerivedData/Build/Products/Debug-iphoneos/Mailbag.app
  if [[ $RC -eq 0 && -d "$APP" && -n "$DEVICE" ]]; then
    echo "--- install ---"
    xcrun devicectl device install app --device "$DEVICE" "$APP" 2>&1 | tail -8
    echo "--- launch ---"
    xcrun devicectl device process launch --device "$DEVICE" dev.sunira.mailbag 2>&1 | tail -5
  fi
} > $LOG 2>&1
echo "done" > build.status
