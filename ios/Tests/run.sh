#!/bin/bash
# Builds the app for a simulator and walks through it (Walk.swift), against the small server in server.mjs.
#
#   Tests/run.sh                       everything
#   Tests/run.sh TheWholeWay Moments   only these: TheWholeWay, EveryPage, BigLetters, Moments
#
# Pictures of every screen, and what the accessibility inspector says about them, land in out/pictures.
# PHONE=<id of a simulator> chooses one; otherwise it is an iPhone Pro with the newest iOS there is.
set -euo pipefail
cd "$(dirname "$0")/.."

command -v xcodegen >/dev/null || brew install --quiet xcodegen
xcodegen --quiet
mkdir -p out/pictures
rm -rf out/result.xcresult

PHONE=${PHONE:-$(xcrun simctl list devices available --json | node -e '
  const all = JSON.parse(require("fs").readFileSync(0, "utf8")).devices
  const age = (r) => { const [, a, b] = r.match(/iOS-(\d+)-(\d+)/) ?? [0, 0, 0]; return a * 100 + +b }
  const newest = Object.keys(all).filter((r) => all[r].some((d) => d.name.startsWith("iPhone"))).sort((a, b) => age(b) - age(a))[0]
  const phones = all[newest].filter((d) => d.name.startsWith("iPhone"))
  const one = phones.find((d) => d.name.endsWith("Pro")) ?? phones[0]
  console.error(`${one.name}, ${newest.split(".").pop()}`)
  console.log(one.udid)')}

node Tests/server.mjs 7998 &
SERVER=$!
trap 'kill $SERVER 2>/dev/null || true' EXIT
xcrun simctl boot "$PHONE" 2>/dev/null || true

only=()
for name in "$@"; do only+=("-only-testing:ClaudiTests/Walk/test$name"); done
nice_log() { if command -v xcbeautify >/dev/null; then xcbeautify --quiet; else cat; fi; }

export TEST_RUNNER_CLAUDI_TEST_SERVER=http://localhost:7998
export TEST_RUNNER_CLAUDI_TEST_PICTURES="$PWD/out/pictures"
settings=(-project Claudi.xcodeproj -scheme Claudi -destination "id=$PHONE" -derivedDataPath out/build)
xcodebuild build-for-testing "${settings[@]}" CODE_SIGN_IDENTITY=- | nice_log
xcrun simctl bootstatus "$PHONE" >/dev/null
xcodebuild test-without-building "${settings[@]}" -resultBundlePath out/result.xcresult ${only[@]+"${only[@]}"} | nice_log
