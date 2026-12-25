# The app checks itself: check.ps1 <name of the results> [what else to pass to the app]. Beside the tests, with a stand-in for the model.
param([string]$name, [int]$seconds, [string[]]$more = @())
$here = Split-Path $PSCommandPath; New-Item -ItemType Directory -Force shots | Out-Null; [Console]::OutputEncoding = [Text.Encoding]::UTF8
Get-Process WWAHost, CloudExperienceHostBroker, SearchHost, wsl, WindowsTerminal, OpenConsole -ErrorAction SilentlyContinue | Stop-Process -Force # what a new Windows opens over the screen
$mind = Start-Process node -ArgumentList "$here/mind.mjs", '8471' -RedirectStandardOutput "shots/$name-mind.log" -PassThru -WindowStyle Hidden
$env:ANTHROPIC_BASE_URL = 'http://127.0.0.1:8471'; $env:ANTHROPIC_API_KEY = 'nobody'; $began = Get-Date
$p = Start-Process got/Claudi-windows-unsigned/Claudi.exe -ArgumentList (@('--check', "$pwd\shots\$name.json", '--shots', "$pwd\shots", '--brain') + $more) -PassThru
if (-not $p.WaitForExit($seconds * 1000)) { 'it did not end'; $p.Kill(); $late = $true }
Stop-Process $mind -ErrorAction SilentlyContinue
if (-not (Test-Path "shots/$name.json")) { 'no results'; Get-ChildItem $env:TEMP\claudi-check-*\claudi.log | Where-Object LastWriteTime -gt $began | Get-Content -Encoding UTF8; exit 1 }
$r = Get-Content "shots/$name.json" -Raw -Encoding UTF8 | ConvertFrom-Json
foreach ($c in $r.checks) { if ($null -eq $c.ok) { "note  $($c.what): $($c.saw)" } elseif ($c.ok) { "ok    $($c.what)$(if ($more) { ': ' + $c.saw })" } else { "FAIL  $($c.what): $($c.saw)" } }
"APP good $($r.good) bad $($r.bad) in $($r.seconds) s"
if ($r.bad -or $late) { exit 1 }
