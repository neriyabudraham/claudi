#!/bin/bash
# dmg.sh <Claudi.app> <out.dmg> : the installation window, with the app on one side and the Applications folder on the other.
# The app goes in exactly as it came, signature and Apple's ticket included.
set -euo pipefail
app=$1 out=$2 here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
name=Claudi
vol=/Volumes/$name
[ ! -e "$vol" ] || { echo "$vol is already open"; exit 1; }
hdiutil create -quiet -size 60m -fs HFS+ -volname "$name" "$work/open.dmg"
hdiutil attach -quiet -noverify -noautoopen "$work/open.dmg"
ditto "$app" "$vol/Claudi.app"
ln -s /Applications "$vol/יישומים"
mkdir "$vol/.background"
tiffutil -cathidpicheck "$here/back.png" "$here/back-2x.png" -out "$vol/.background/back.tiff" > /dev/null
cp "$app/Contents/Resources/icon.icns" "$vol/.VolumeIcon.icns"
xattr -wx com.apple.FinderInfo "$(printf '%016d' 0)0400$(printf '%044d' 0)" "$vol"     # "this disk has its own icon"
cat > "$work/look.applescript" <<'A'
tell application "Finder"
  tell disk "Claudi"
    open
    set w to container window
    set current view of w to icon view
    set toolbar visible of w to false
    set statusbar visible of w to false
    set bounds of w to {200, 120, 840, 552}
    set o to icon view options of w
    set arrangement of o to not arranged
    set icon size of o to 128
    set text size of o to 14
    set background picture of o to file ".background:back.tiff"
    set position of item "Claudi.app" of w to {480, 210}
    set position of item "יישומים" of w to {160, 210}
    update without registering applications
    delay 2
    close
    open
    delay 1
    close
  end tell
end tell
A
osascript "$work/look.applescript"
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$vol/.DS_Store" ] && break; sleep 1; done
[ -s "$vol/.DS_Store" ] || { echo "the window's layout was not written"; exit 1; }
rm -rf "$vol/.fseventsd" "$vol/.Trashes"
sync
for _ in 1 2 3 4 5; do hdiutil detach -quiet "$vol" && break; sleep 2; done
[ ! -e "$vol" ] || { echo "$vol stayed open"; exit 1; }
mkdir -p "$(dirname "$out")"
rm -f "$out"
hdiutil convert -quiet "$work/open.dmg" -format UDZO -imagekey zlib-level=9 -o "$out"
hdiutil verify -quiet "$out"
rm -rf "$work"
echo "made $out $(stat -f %z "$out")"
