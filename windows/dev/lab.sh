#!/bin/sh
# Builds Claudi for Windows and runs the tests that need no Windows, in a container. dev/lab.sh [app|tests]
cd "$(dirname "$0")/.." && exec docker run --rm -v "$PWD":/src:ro -v claudi-nuget:/nuget -e NUGET_PACKAGES=/nuget/packages -v "${OUT:-/tmp/claudi-win}":/out -e DOTNET_CLI_TELEMETRY_OPTOUT=1 -e DOTNET_NOLOGO=1 mcr.microsoft.com/dotnet/sdk:10.0 sh -c '
  cp -r /src /w && cd /w && rm -rf bin obj Tests/bin Tests/obj
  if [ "$1" != app ]; then dotnet build Tests/Tests.csproj -v q -o /tmp/t 2>&1 | grep -E "error|warn" | sed "s/ \[.*//" | sort -u | head -n ${MOST:-25} | cut -c1-230; [ -f /tmp/t/Tests.dll ] && dotnet /tmp/t/Tests.dll Tests/words.json; fi
  if [ "$1" != tests ]; then dotnet build Claudi.csproj -c Release -v q -o /tmp/a 2>&1 | grep -E "error|warn" | sed "s/ \[.*//" | sort -u | head -n ${MOST:-25} | cut -c1-230; [ -f /tmp/a/Claudi.exe ] && cp /tmp/a/Claudi.exe /out/ && ls -l /out/Claudi.exe; fi' sh "$1"
