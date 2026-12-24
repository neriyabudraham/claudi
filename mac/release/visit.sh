#!/bin/bash
# visit.sh <file.dmg> <pictures> [drag|direct] : what happens to a person who downloads this file.
#   drag     opened, dragged to Applications, started from there
#   direct   started right from the open file, without dragging: it has to move itself to Applications
set -uo pipefail
dmg=$1 pics=$2 way=${3:-drag} bad=0
here=$(cd "$(dirname "$0")" && pwd)
app=/Applications/Claudi.app
mkdir -p "$pics"
say() { echo "$1: $2"; [ "$1" = ok ] || bad=1; }
# Nothing here may wait for ever: a question on the screen that nobody answers would hold the whole test.
most() { perl -e 'alarm shift; exec @ARGV' "$@"; }
try() { local n=$1; shift; if most 60 "$@" > /tmp/visit.log 2>&1; then say ok "$n"; else say NO "$n"; fi; sed 's/^/    /' /tmp/visit.log | head -8; }
# "Claudi is an app downloaded from the internet. Are you sure you want to open it?" is the one question everybody gets. Press Open.
allow() {
  "$here/press.sh" CoreServicesUIAgent "?" 10 2>&1 | cut -c1-600 | sed 's/^/    asked: /'
  "$here/press.sh" CoreServicesUIAgent Open 5 2>&1 | cut -c1-300 | sed 's/^/    /'
}
look() { screencapture -x "$pics/$1.png" & sleep "${2:-3}"; }
up() { for _ in $(seq 1 "$2"); do pgrep -x "$1" > /dev/null && return 0; sleep 1; done; return 1; }
gone() { for _ in $(seq 1 20); do pgrep -x "$1" > /dev/null || return 0; sleep 1; done; return 1; }
"$here/press.sh" Finder "?" 1 > /dev/null 2>&1     # builds the tool now, not while a question is on the screen
# The mark a browser leaves on what it downloads. Gatekeeper looks at files that carry it.
xattr -w com.apple.quarantine "0083;$(printf %x "$(date +%s)");Safari;$(uuidgen)" "$dmg"
try "the file is signed" codesign --verify --strict --verbose=1 "$dmg"
try "Gatekeeper accepts the file" spctl --assess --type open --context context:primary-signature -vv "$dmg"
try "Apple's ticket is on the file" xcrun stapler validate "$dmg"
open "$dmg" &     # "open" comes back only after the question is answered
for _ in $(seq 1 40); do [ -d /Volumes/Claudi/Claudi.app ] && break; sleep 1; done
sleep 4
look 1-window 4
[ -d /Volumes/Claudi/Claudi.app ] || { say NO "the file opens"; exit 1; }
say ok "the file opens"
if [ "$way" = direct ]; then
  open /Volumes/Claudi/Claudi.app &
  sleep 6
  look 2-first-open 4
  allow
  if up Claudi 25; then say ok "it runs from inside the file"; else say NO "it runs from inside the file"; fi
  sleep 5
  look 3-asks-to-move 4
  ps -o comm= -p "$(pgrep -x Claudi | head -1)" 2>/dev/null | sed 's/^/    from: /'
  try "it moves itself" "$here/press.sh" Claudi "העברה ופתיחה"
  for _ in $(seq 1 40); do pgrep -f "^$app/" > /dev/null && break; sleep 1; done
  pgrep -f "^$app/" > /dev/null && say ok "it runs from Applications" || say NO "it runs from Applications"
else
  most 60 osascript -e 'tell application "Finder" to duplicate item "Claudi.app" of disk "Claudi" to folder "Applications" of startup disk' > /dev/null || ditto /Volumes/Claudi/Claudi.app $app
fi
echo "    Finder calls it: $(most 20 osascript -e "tell application \"Finder\" to get displayed name of (POSIX file \"$app\" as alias)" 2>&1)"
echo "    quarantine on the copy: $(xattr -p com.apple.quarantine $app 2>/dev/null || echo none)"
try "the copy is signed, inside too" codesign --verify --deep --strict --verbose=1 $app
try "Gatekeeper accepts the app" spctl --assess --type execute -vv $app
try "Apple's ticket is on the app" xcrun stapler validate $app
if [ "$way" = drag ]; then
  open $app &
  sleep 6
  look 2-first-open 4
  allow
fi
if up Claudi 25; then say ok "it runs"; else say NO "it runs"; fi
sleep 6
look 4-running 4
ps -o comm= -p "$(pgrep -x Claudi | head -1)" 2>/dev/null | sed 's/^/    from: /'
pkill -x Claudi
gone Claudi || say NO "it quits"
if most 200 $app/Contents/MacOS/Claudi --check > /tmp/check.log 2>&1; then say ok "$(tail -1 /tmp/check.log)"; else say NO "$(grep -a FAIL /tmp/check.log | head -5)"; fi
# The app exactly as people get it: Claude Code arrives and opens its sign-in page, the voice, from macOS 27 the ears, and our service.
if [ "$way" = drag ]; then
  node "$(dirname "$0")/mind.mjs" 47990 > /tmp/mind.log 2>&1 & mind=$!
  if CLAUDI_MIND=http://127.0.0.1:47990 most 700 $app/Contents/MacOS/Claudi --outside > /tmp/outside.log 2>&1; then say ok "the outside world"; else say NO "the outside world"; fi
  sed 's/^/    /' /tmp/outside.log | cut -c1-400; sed 's/^/    /' /tmp/mind.log | cut -c1-300; kill $mind 2>/dev/null || true
fi
hdiutil detach -quiet /Volumes/Claudi || true
[ $bad = 0 ] && echo "VISIT OK" || echo "VISIT BAD"
exit $bad
