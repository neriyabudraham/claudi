#!/bin/bash
# update.sh <Claudi.app> <pictures> : an older Claudi is installed. It has to find the newer one by itself, and after one press it has to be the newer one.
set -uo pipefail
old=$1 pics=$2 app=/Applications/Claudi.app
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$pics"
"$here/press.sh" Finder "?" 1 > /dev/null 2>&1     # builds the tool
build() { plutil -extract CFBundleVersion raw $app/Contents/Info.plist; }
ditto "$old" $app
was=$(build)
defaults write co.botomat.claudi welcomed -bool true
open $app
for _ in $(seq 1 25); do pgrep -x Claudi > /dev/null && break; sleep 1; done
first=$(pgrep -x Claudi | head -1)
sleep 8
open $app
sleep 4
screencapture -x "$pics/1-there-is-a-newer-one.png"
"$here/press.sh" Claudi "עדכון והפעלה מחדש" 20 || { echo "UPDATE BAD"; exit 1; }
sleep 1
screencapture -x "$pics/2-on-its-way.png"
for _ in $(seq 1 90); do
  now=$(pgrep -x Claudi | head -1)
  [ "$(build)" != "$was" ] && [ -n "$now" ] && [ "$now" != "$first" ] && break
  sleep 1
done
sleep 8
screencapture -x "$pics/3-newer.png"
echo "build $was -> $(build), process $first -> $(pgrep -x Claudi | head -1)"
tail -5 ~/Library/"Application Support"/Claudi/claudi.log 2>/dev/null | cut -c1-200 | sed 's/^/    /'
if [ "$(build)" != "$was" ] && pgrep -x Claudi > /dev/null && codesign --verify --deep --strict $app && spctl --assess --type execute -vv $app; then echo "UPDATE OK"; else echo "UPDATE BAD"; exit 1; fi
