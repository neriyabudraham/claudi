# The whole life of a copy on a clean Windows: downloaded, installed, updated on request, saved from two bad updates, and removed.
# Beside it: Claudi-1..4.exe (3 closes at once, 4 never comes up) and the signed news of each. They read their news from 127.0.0.1 only.
$here = Split-Path $PSCommandPath; New-Item -ItemType Directory -Force shots | Out-Null; [Console]::OutputEncoding = [Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms, System.Drawing, UIAutomationClient, UIAutomationTypes
$data = "$env:LOCALAPPDATA\Claudi"; $exe = "$env:LOCALAPPDATA\Programs\Claudi\Claudi.exe"; $link = [Environment]::GetFolderPath('Programs') + '\קלודי (Claudi).lnk'; $listed = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Claudi'
$down = "$env:USERPROFILE\Downloads\Claudi.exe"; New-Item -ItemType Directory -Force (Split-Path $down) | Out-Null; $script:bad = 0
function Is($ok, $what, $saw = '') { if ($ok) { "ok    $what" } else { $script:bad++; "FAIL  ${what}: $saw" } }
function Until($seconds, [scriptblock]$what) { $t = [Diagnostics.Stopwatch]::StartNew(); while ($t.Elapsed.TotalSeconds -lt $seconds) { try { if (& $what) { return $true } } catch { }; Start-Sleep -Milliseconds 250 }; $false }
function Up { @(Get-Process Claudi -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe }) }
function Build { if (Test-Path $exe) { (Get-Item $exe).VersionInfo.FilePrivatePart } }
function Log { if (Test-Path "$data\claudi.log") { [IO.File]::Open("$data\claudi.log", 'Open', 'Read', 'ReadWrite,Delete') | ForEach-Object { $r = [IO.StreamReader]::new($_); $r.ReadToEnd(); $r.Dispose() } } }
function Told { try { [IO.File]::ReadAllText("$data\settings.json") | ConvertFrom-Json } catch { } }
function News($n) { if ($n) { Copy-Item "$here\news-$n.json" "$here\latest.json" -Force } else { Remove-Item "$here\latest.json" -ErrorAction SilentlyContinue } }
function Quit { [Threading.EventWaitHandle]::OpenExisting('Local\ClaudiQuit').Set() | Out-Null; Until 10 { -not (Up) } }
function Shot($name) { $s = [Windows.Forms.SystemInformation]::VirtualScreen; $b = New-Object Drawing.Bitmap $s.Width, $s.Height; [Drawing.Graphics]::FromImage($b).CopyFromScreen($s.Location, [Drawing.Point]::Empty, $s.Size); $b.Save("$pwd\shots\renew-$name.png") }
$A = [Windows.Automation.AutomationElement]; $Kind = [Windows.Automation.ControlType]
function Find($type, $name) { # in the windows of Claudi
  foreach ($p in Get-Process Claudi -ErrorAction SilentlyContinue) {
    foreach ($w in $A::RootElement.FindAll('Children', [Windows.Automation.PropertyCondition]::new($A::ProcessIdProperty, $p.Id))) {
      foreach ($e in $w.FindAll('Descendants', [Windows.Automation.PropertyCondition]::new($A::ControlTypeProperty, $type))) { if (-not $e.Current.IsOffscreen -and (-not $name -or $e.Current.Name -eq $name) -and -not ($type -eq $Kind::Edit -and $e.GetCurrentPropertyValue([Windows.Automation.ValuePattern]::IsReadOnlyProperty))) { return $e } } } }
}
Get-Process Claudi, SearchHost -ErrorAction SilentlyContinue | Stop-Process -Force; Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue
$serve = Start-Process node -ArgumentList "`"$here\serve.mjs`"", "`"$here`"", '8472' -PassThru -WindowStyle Hidden
New-Item -ItemType Directory -Force $data | Out-Null; [IO.File]::WriteAllText("$data\settings.json", '{"started":true,"met":true}')
try {
  News 0; Copy-Item "$here\Claudi-1.exe" $down -Force; $p = Start-Process $down -PassThru
  Is (Until 20 { Up }) 'installed from the downloads folder, and running'; Is ($p.WaitForExit(8000)) 'the downloaded one stepped aside'
  Is ((Build) -eq 1 -and (Test-Path $link)) 'in the Start menu' (Build); Is (Until 8 { (Get-ItemProperty $listed).DisplayVersion -like '*.1' }) 'in the list of installed apps'
  Start-Sleep 3; Remove-Item $down -ErrorAction SilentlyContinue; Is (-not (Test-Path $down)) 'the downloaded file is free'

  News 2; Is (Until 25 { (Told).told -eq 2 }) 'it tells that there is a new version'; Start-Sleep 1; Shot 'told'; Is ((Build) -eq 1) 'and waits for a word'
  [Threading.EventWaitHandle]::OpenExisting('Local\ClaudiOpen').Set() | Out-Null; $box = $null; Until 8 { $script:box = Find $Kind::Edit; $script:box } | Out-Null
  if ($box) { $box.SetFocus(); $box.GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern).SetValue('תעדכן את עצמך'); Start-Sleep -Milliseconds 300; [Windows.Forms.SendKeys]::SendWait('{ENTER}') }
  Is ($null -ne $box) 'a place to write'; Start-Sleep 1; Shot 'going'
  Is (Until 40 { (Build) -eq 2 -and (Log) -match 'build 2 is up' }) '«תעדכן את עצמך» brings version 2' (Build); Start-Sleep 2; Shot 'fresh'
  Is (@(Up).Count -eq 1) 'one copy runs' @(Up).Count; Is (Until 8 { @(Get-ChildItem (Split-Path $exe)).Count -eq 1 }) 'nothing is left beside it' ((Get-ChildItem (Split-Path $exe)).Name -join ' ')
  Is (Until 8 { (Get-ItemProperty $listed).DisplayVersion -like '*.2' }) 'the list of installed apps knows'
  $p = Start-Process $exe '--link "claudi://linked?code=x&state=y"' -PassThru; Is ($p.WaitForExit(8000) -and (Until 8 { (Log) -match 'an answer came back, and nobody waited' }) -and @(Up).Count -eq 1 -and -not (Test-Path "$data\link")) 'what the browser brings reaches the running one'

  Copy-Item "$here\Claudi-1.exe" $down -Force; $p = Start-Process $down -PassThru; $gone = $p.WaitForExit(10000); Start-Sleep 1; Is ($gone -and (Until 10 { (Build) -eq 2 -and @(Up).Count -eq 1 })) 'an older download opens the installed one' "$gone $(Build) $(@(Up).Count)"

  Is (Quit) 'it closes when asked'; $s = Told; $s | Add-Member alone $true -Force; [IO.File]::WriteAllText("$data\settings.json", ($s | ConvertTo-Json)); News 3; Start-Process $exe '--quiet'
  Is (Until 40 { (Log) -match 'build 3 closed by itself' -and (Up) -and (Build) -eq 2 }) 'a version that closes at once: the old one is back' (Build); Start-Sleep 3; Shot 'back'
  Start-Sleep 7; Is (([regex]::Matches((Log), 'build 3 closed')).Count -eq 1 -and (Told).bad -eq 3) 'and it is not tried again'
  if (Find $Kind::Edit) { [Windows.Forms.SendKeys]::SendWait('{ESC}') }; News 4
  Is (Until 75 { (Log) -match 'build 4 did not come up' -and (Up) -and (Build) -eq 2 }) 'a version that never comes up: the old one is back' (Build); Is (Until 8 { @(Up).Count -eq 1 }) 'one copy runs' @(Up).Count

  Start-Process $exe '--uninstall'; $go = $null; Until 10 { $script:go = Find $Kind::Button 'להסיר'; $script:go } | Out-Null; Start-Sleep 1; Shot 'leaving'; Is ($null -ne $go) 'the window that removes it'
  if ($go) { $go.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke() }
  Is (Until 25 { -not (Get-Process Claudi -ErrorAction SilentlyContinue) -and -not (Test-Path (Split-Path $exe)) -and -not (Test-Path $link) -and -not (Test-Path $listed) }) 'removed'
  Is (Test-Path "$data\settings.json") 'what it remembers stays, as nobody asked to delete it'; Is (Until 12 { -not (Get-ChildItem "$env:TEMP\claudi-gone-*" -ErrorAction SilentlyContinue) }) 'and no file is left behind'

  News 0; Start-Process $down; Is (Until 20 { (Up) -and (Build) -eq 1 }) 'installed again'; Start-Sleep 2

  # Hands for the Claude app: written in its settings beside another tool, spoken to the way Claude does, with Claudi open and with Claudi closed, and through an update
  $theirs = "$env:APPDATA\Claude\claude_desktop_config.json"; New-Item -ItemType Directory -Force (Split-Path $theirs) | Out-Null; Is (Quit) 'closed before joining'
  [IO.File]::WriteAllText($theirs, (@{ theme = 'dark'; mcpServers = @{ files = @{ command = 'npx' }; claudi = @{ command = $exe; args = @('--hands') } } } | ConvertTo-Json -Depth 5)); Start-Process $exe '--quiet'
  Is (Until 20 { Test-Path "$data\claude-app.json" }) 'a door for the Claude app' ((Get-ChildItem $data).Name -join ' '); $said = & node "$here\hands.mjs" $exe; $said; Is ($LASTEXITCODE -eq 0) 'it works as hands' ($said -join ' / ')
  Is (Quit) 'closed again'; $said = & node "$here\hands.mjs" $exe; Is ($LASTEXITCODE -eq 0 -and @(Up).Count -eq 1) 'a call from Claude opens a closed Claudi' ($said -join ' / '); Start-Sleep 1; Shot 'woken'; Is ($null -eq (Find $Kind::Edit)) 'and quietly'
  Is (Quit) 'closed for the update'; $info = [Diagnostics.ProcessStartInfo]::new($exe, '--hands'); $info.UseShellExecute = $false; $info.RedirectStandardInput = $true; $info.RedirectStandardOutput = $true; $held = [Diagnostics.Process]::Start($info); Start-Sleep 1
  News 2; Start-Process $exe '--quiet'; Is (Until 45 { (Build) -eq 2 -and @(Up | Where-Object Id -ne $held.Id).Count -eq 1 }) 'an update while Claude holds the old one' (Build); Is (-not $held.HasExited) 'and Claude keeps its line'; Start-Sleep 2

  $p = Start-Process $exe '--uninstall --quiet' -PassThru
  Is ($p.WaitForExit(20000) -and (Until 10 { -not (Get-Process Claudi -ErrorAction SilentlyContinue) -and -not (Test-Path (Split-Path $exe)) })) 'removed without a question'
  $left = [IO.File]::ReadAllText($theirs) | ConvertFrom-Json; Is ($null -eq $left.mcpServers.claudi -and $left.mcpServers.files.command -eq 'npx' -and $left.theme -eq 'dark') 'and out of the settings of Claude, with the rest as it was'
} finally { Get-Process Claudi -ErrorAction SilentlyContinue | Stop-Process -Force; Stop-Process $serve -ErrorAction SilentlyContinue; Log | Set-Content shots/renew.log -Encoding UTF8 }
"RENEW bad $bad"; if ($bad) { Log; exit 1 }
