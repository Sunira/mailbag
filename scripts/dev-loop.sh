#!/bin/zsh
# Mailbag dev loop: generates the project, then builds + installs to your iPhone
# whenever the file .rebuild appears in the project folder. Ctrl-C to stop.
set -u
cd "$(dirname "$0")/.."
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
# Use the full Xcode even if xcode-select points at the Command Line Tools
if [[ -z "${DEVELOPER_DIR:-}" ]]; then
  XC=$(ls -d /Applications/Xcode*.app 2>/dev/null | head -1)
  [[ -n "$XC" ]] && export DEVELOPER_DIR="$XC/Contents/Developer"
fi
LOG=build.log
STATUS=build.status

command -v xcodegen >/dev/null || brew install xcodegen

# Fill in DEVELOPMENT_TEAM from your Apple Development certificate if it's still empty
if grep -q 'DEVELOPMENT_TEAM: ""' project.yml; then
  TEAM=$(security find-certificate -a -c "Apple Development" -p 2>/dev/null \
    | openssl x509 -noout -subject 2>/dev/null | sed -n 's/.*OU *= *\([A-Z0-9]\{10\}\).*/\1/p' | head -1)
  if [[ -n "$TEAM" ]]; then
    sed -i '' "s/DEVELOPMENT_TEAM: \"\"/DEVELOPMENT_TEAM: \"$TEAM\"/" project.yml
    echo "Using team $TEAM"
  else
    echo "Couldn't find an Apple Development certificate. Sign in under Xcode > Settings > Accounts first." | tee $LOG
  fi
fi

build() {
  # The build steps live in build-once.sh so they can change without restarting this loop.
  zsh scripts/build-once.sh
  echo "Build finished $(date +%T) — see build.log"
}

build
echo "Watching for rebuild requests (Ctrl-C to stop)…"
while true; do
  if [[ -f .rebuild ]]; then mv .rebuild .rebuild.taken 2>/dev/null; build; fi
  sleep 2
done
