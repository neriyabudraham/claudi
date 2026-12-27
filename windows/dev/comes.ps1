# On a computer without Claude, Claudi brings what it thinks with by itself: Claude Code, and then the Claude app when that is the mind. Everything here is real: the addresses, the files, the installers.
$ErrorActionPreference = 'Stop'; Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$data = "$env:LOCALAPPDATA\Claudi"; $log = "$data\claudi.log"; $bad = 0; New-Item -ItemType Directory -Force shots | Out-Null
function Shot($name) { $s = [Windows.Forms.SystemInformation]::VirtualScreen; $b = New-Object Drawing.Bitmap $s.Width, $s.Height; [Drawing.Graphics]::FromImage($b).CopyFromScreen($s.Location, [Drawing.Point]::Empty, $s.Size); $b.Save("$pwd\shots\$name.png") }
function Is($what, $ok, $more = '') { if ($ok) { "ok   $what $more" } else { "FAIL $what $more"; $script:bad++ } }
function Wait($seconds, $test) { $t = [Diagnostics.Stopwatch]::StartNew(); while ($t.Elapsed.TotalSeconds -lt $seconds) { if (& $test) { return $true }; Start-Sleep -Milliseconds 500 }; return $false }
function Leave { Get-Process Claudi -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 1; if (Test-Path $log) { Copy-Item $log "shots\comes-$args.log"; Get-Content $log }; Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue }
function App { Get-Process claude -ErrorAction SilentlyContinue | Where-Object { $_.Path -match '\\(AnthropicClaude|WindowsApps\\Claude_[^\\]+)\\' } }

Get-Process Claudi, claude -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 1
foreach ($d in "$HOME\.local\bin\claude.exe", "$HOME\.local\share\claude", "$HOME\.local\state\claude", "$HOME\.claude", "$HOME\.claude.json", $data) { if (Test-Path $d) { Remove-Item $d -Recurse -Force } }
Is 'there is no Claude Code' (-not (Get-Command claude -ErrorAction SilentlyContinue))

'--- Claude Code'; $t = [Diagnostics.Stopwatch]::StartNew(); Start-Process got/from-source/Claudi.exe; Start-Sleep 4; Shot 'comes-1'
Is 'Claude Code comes by itself' (Wait 200 { Test-Path "$HOME\.local\bin\claude.exe" }) "$([int]$t.Elapsed.TotalSeconds) s"; Start-Sleep 12; Shot 'comes-2'; Leave code

'--- the Claude app'; $here = { (Test-Path "$env:LOCALAPPDATA\AnthropicClaude\claude.exe") -or (Test-Path "$env:LOCALAPPDATA\Packages\Claude_*") }; Is 'there is no Claude app' (-not (& $here))
New-Item -ItemType Directory $data | Out-Null; [IO.File]::WriteAllText("$data\settings.json", '{"brain":"app","met":true}'); $t.Restart(); Start-Process got/from-source/Claudi.exe
Is 'the Claude app comes by itself' (Wait 240 $here) "$([int]$t.Elapsed.TotalSeconds) s"
$arch = if ((Get-CimInstance Win32_Processor | Select-Object -First 1).Architecture -eq 12) { 'arm64' } else { 'x64' }; Is 'it is the one for this processor' ((Get-Content $log -Raw) -match "fetching it, $arch") $arch
$files = { @(Get-ChildItem "$env:APPDATA\Claude\claude_desktop_config.json", "$env:LOCALAPPDATA\Packages\Claude_*\LocalCache\Roaming\Claude\claude_desktop_config.json" -ErrorAction SilentlyContinue | Where-Object { (Get-Content $_ -Raw) -match 'Claudi\.exe' }) }
Is 'Claudi is in its settings' (Wait 60 { (& $files).Count -gt 0 }) "$(& $files)"; Is 'and it is open' (Wait 40 { @(App).Count -gt 0 }) "$((App | Select-Object -First 1).Path)"; Start-Sleep 12; Shot 'comes-3'
Is 'nothing is left of the download' (Wait 60 { -not (Test-Path "$data\claude-app") }); App | Stop-Process -Force -ErrorAction SilentlyContinue; Leave app
if ($bad) { "$bad failed"; exit 1 }; 'all good'
