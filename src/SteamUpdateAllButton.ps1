<#
.SYNOPSIS
  Steam Update All Button: one button on Steam's Downloads page that starts all pending updates.

.DESCRIPTION
  Steam has no button to start all scheduled updates at once. This script loads such a button into
  the Steam client UI (update-all-button.js). It uses Steam's built-in developer interface
  (Chrome DevTools Protocol), which Steam enables when the empty file ".cef-enable-remote-debugging"
  exists in the Steam folder. The interface only listens on 127.0.0.1.

  Without parameters the script runs as an invisible background helper: it loads the button as
  soon as Steam is running and again after every Steam restart.

  The helper is started by a Windows Task Scheduler task of the current user (no admin rights
  needed): at logon, and once a minute as a watchdog. While the helper runs, the watchdog does
  nothing; if the helper has stopped for any reason, it is started again.

  https://github.com/DanteGE/steam-update-all-button

.PARAMETER Install
  Copies the files to %LOCALAPPDATA%\SteamUpdateAllButton, enables Steam's developer interface,
  registers the autostart task, registers an uninstall entry and starts the helper.

.PARAMETER Uninstall
  Removes everything: button, helper, autostart task, developer interface flag, uninstall entry and
  program folder.

.PARAMETER RunNow
  Does the same as a click on the button.

.PARAMETER Once
  Loads the button once and exits (for testing).

.PARAMETER NoRestart
  With -Install: do not offer to restart Steam.

.PARAMETER Wait
  Waits for Enter before closing (used by Install.cmd / Uninstall.cmd and the Windows uninstall entry).
#>
[CmdletBinding()]
param(
  [Alias('Einrichten')][switch]$Install,
  [Alias('Entfernen')][switch]$Uninstall,
  [Alias('JetztStarten')][switch]$RunNow,
  [Alias('Einmal')][switch]$Once,
  [switch]$NoRestart,
  [switch]$Wait,
  [int]$Port = 8080
)

$ErrorActionPreference = 'Stop'
$AppName       = 'Steam Update All Button'
$AppVersion    = '1.1.0'
$AppId         = 'SteamUpdateAllButton'
$AppUrl        = 'https://github.com/DanteGE/steam-update-all-button'
$ScriptName    = 'SteamUpdateAllButton.ps1'
$JsName        = 'update-all-button.js'
$SourceDir     = Split-Path -Parent $MyInvocation.MyCommand.Path
$AppDir        = Join-Path $env:LOCALAPPDATA $AppId
$AppScript     = Join-Path $AppDir $ScriptName
$LogPath       = Join-Path $AppDir 'helper.log'
$TaskName      = $AppName
$StartupLink   = Join-Path ([Environment]::GetFolderPath('Startup')) "$AppName.lnk"   # 1.0.0 / fallback
$UninstallKey  = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\$AppId"
$DebugFlagName = '.cef-enable-remote-debugging'
$JsPath        = Join-Path $SourceDir $JsName

# ------------------------------------------------------------------------- messages (EN / DE)
$German = (Get-Culture).TwoLetterISOLanguageName -eq 'de'
function Msg([string]$En, [string]$De) { if ($German) { $De } else { $En } }
function Say([string]$En, [string]$De, [string]$Color = 'Gray') { Write-Host (Msg $En $De) -ForegroundColor $Color }

function Finish([int]$Code = 0) {
  if ($Wait) { [void](Read-Host (Msg 'Press Enter to close' 'Zum Schließen Enter drücken')) }
  exit $Code
}

# ------------------------------------------------------------------------- helpers

function Write-Log([string]$Text) {
  try {
    if (-not (Test-Path $AppDir)) { return }
    if ((Test-Path $LogPath) -and (Get-Item $LogPath).Length -gt 256KB) { Remove-Item $LogPath -Force }
    Add-Content -Path $LogPath -Value ("{0:yyyy-MM-dd HH:mm:ss}  {1}" -f (Get-Date), $Text) -Encoding UTF8
  } catch { }
}

function Get-SteamDir {
  $p = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
  if (-not $p) { return $null }
  return [IO.Path]::GetFullPath($p.Replace('/', '\'))
}

function Get-SharedContextUrl {
  try {
    $targets = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/json/list" -TimeoutSec 3
  } catch { return $null }
  $t = $targets | Where-Object { $_.title -eq 'SharedJSContext' } | Select-Object -First 1
  if ($t) { return $t.webSocketDebuggerUrl }
  return $null
}

function Invoke-SteamJs([string]$WsUrl, [string]$Expression, [int]$TimeoutMs = 20000) {
  $ws  = New-Object System.Net.WebSockets.ClientWebSocket
  $cts = New-Object System.Threading.CancellationTokenSource $TimeoutMs
  try {
    $null = $ws.ConnectAsync([Uri]$WsUrl, $cts.Token).GetAwaiter().GetResult()
    $payload = @{
      id = 1; method = 'Runtime.evaluate'
      params = @{ expression = $Expression; awaitPromise = $true; returnByValue = $true }
    } | ConvertTo-Json -Compress -Depth 5
    $bytes = [Text.Encoding]::UTF8.GetBytes($payload)
    $seg   = New-Object 'System.ArraySegment[byte]' -ArgumentList (, $bytes)
    $null  = $ws.SendAsync($seg, [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $cts.Token).GetAwaiter().GetResult()
    $buf = New-Object byte[] 65536
    while ($true) {
      $ms = New-Object System.IO.MemoryStream
      do {
        $rseg = New-Object 'System.ArraySegment[byte]' -ArgumentList (, $buf)
        $r = $ws.ReceiveAsync($rseg, $cts.Token).GetAwaiter().GetResult()
        $ms.Write($buf, 0, $r.Count)
      } while (-not $r.EndOfMessage)
      $msg = [Text.Encoding]::UTF8.GetString($ms.ToArray()) | ConvertFrom-Json
      if ($msg.id -eq 1) { break }
    }
  } finally {
    $ws.Dispose(); $cts.Dispose()
  }
  if ($msg.error) { throw "DevTools: $($msg.error.message)" }
  if ($msg.result.exceptionDetails) {
    $d = $msg.result.exceptionDetails
    throw "JavaScript: $(if ($d.exception.description) { $d.exception.description } else { $d.text })"
  }
  return $msg.result.result.value
}

function Install-Button([string]$WsUrl) {
  $js = Get-Content -Path $JsPath -Raw -Encoding UTF8
  return Invoke-SteamJs $WsUrl $js
}

function Stop-Helpers {
  Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" |
    Where-Object {
      $_.ProcessId -ne $PID -and $_.CommandLine -like "*$ScriptName*" -and
      $_.CommandLine -notmatch '\s-(Install|Uninstall|RunNow|Once|Einrichten|Entfernen|JetztStarten|Einmal)\b'
    } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue; $_.ProcessId }
}

function Get-HelperCommand {
  $conhost = Join-Path $env:WINDIR 'System32\conhost.exe'
  $ps      = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
  # conhost --headless runs the console program without any visible window.
  return @{ File = $conhost; Args = "--headless `"$ps`" -NoProfile -ExecutionPolicy Bypass -File `"$AppScript`"" }
}

function Register-HelperTask([hashtable]$Cmd) {
  $user      = [Security.Principal.WindowsIdentity]::GetCurrent().Name
  $action    = New-ScheduledTaskAction -Execute $Cmd.File -Argument $Cmd.Args -WorkingDirectory $AppDir
  $atLogon   = New-ScheduledTaskTrigger -AtLogOn -User $user
  # Watchdog: fires every minute. While the helper runs, the new start is ignored
  # (MultipleInstances IgnoreNew, no process is created); if the helper has stopped, it starts again.
  $watchdog  = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 1)
  $watchdog.Repetition.StopAtDurationEnd = $false
  $settings  = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) `
                 -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -DontStopOnIdleEnd
  $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
  $task = New-ScheduledTask -Action $action -Trigger $atLogon, $watchdog -Settings $settings -Principal $principal `
            -Description "$AppName - starts the background helper at logon and restarts it if it stops. $AppUrl"
  $null = Register-ScheduledTask -TaskName $TaskName -TaskPath '\' -InputObject $task -Force
}

function Remove-HelperTask {
  try {
    $t = Get-ScheduledTask -TaskName $TaskName -TaskPath '\' -ErrorAction SilentlyContinue
    if (-not $t) { return $false }
    Stop-ScheduledTask -TaskName $TaskName -TaskPath '\' -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $TaskName -TaskPath '\' -Confirm:$false
    return $true
  } catch { return $false }
}

function New-StartupLink([hashtable]$Cmd) {
  $shell = New-Object -ComObject WScript.Shell
  $lnk = $shell.CreateShortcut($StartupLink)
  $lnk.TargetPath = $Cmd.File
  $lnk.Arguments = $Cmd.Args
  $lnk.WorkingDirectory = $AppDir
  $lnk.WindowStyle = 7
  $lnk.Description = "$AppName - $AppUrl"
  $lnk.Save()
}

function Test-SteamRunning { [bool](Get-Process steam -ErrorAction SilentlyContinue) }

function Restart-Steam([string]$SteamDir) {
  $exe = Join-Path $SteamDir 'steam.exe'
  Say 'Restarting Steam ...' 'Steam wird neu gestartet ...'
  & $exe -shutdown
  for ($i = 0; $i -lt 60 -and (Test-SteamRunning); $i++) { Start-Sleep -Seconds 1 }
  Start-Sleep -Seconds 2
  Start-Process $exe
  for ($i = 0; $i -lt 45; $i++) {
    Start-Sleep -Seconds 2
    if (Get-SharedContextUrl) { return $true }
  }
  return $false
}

# ========================================================================= -Install
if ($Install) {
  Say "$AppName $AppVersion - Installation" "$AppName $AppVersion - Installation" 'Cyan'

  $steam = Get-SteamDir
  if (-not $steam -or -not (Test-Path (Join-Path $steam 'steam.exe'))) {
    Say 'Steam was not found on this PC (registry HKCU\Software\Valve\Steam).' 'Steam wurde auf diesem PC nicht gefunden (Registry HKCU\Software\Valve\Steam).' 'Red'
    Finish 1
  }

  try {
    $null = Remove-HelperTask   # so the watchdog does not restart the old helper during the update
    $null = Stop-Helpers

    # 1. Copy program files
    New-Item -ItemType Directory -Path $AppDir -Force | Out-Null
    if ((Resolve-Path $SourceDir).Path -ne (Resolve-Path $AppDir).Path) {
      Copy-Item -Path (Join-Path $SourceDir $ScriptName), (Join-Path $SourceDir $JsName) -Destination $AppDir -Force
    }
    Get-ChildItem $AppDir -File | Unblock-File -ErrorAction SilentlyContinue
    Say "  Program folder:      $AppDir" "  Programmordner:      $AppDir"

    # 2. Enable Steam's developer interface
    $flag = Join-Path $steam $DebugFlagName
    if (-not (Test-Path $flag)) {
      try {
        New-Item -ItemType File -Path $flag -ErrorAction Stop | Out-Null
      } catch {
        Say "  Could not create $flag (no write access to the Steam folder). Run Install.cmd as administrator." "  $flag konnte nicht angelegt werden (keine Schreibrechte im Steam-Ordner). Install.cmd als Administrator ausführen." 'Red'
        Finish 1
      }
    }
    Say "  Developer interface: $flag" "  Debug-Schnittstelle: $flag"

    # 3. Autostart + watchdog (Task Scheduler); fallback: link in the Startup folder
    $cmd = Get-HelperCommand
    $useTask = $true
    try {
      Register-HelperTask $cmd
      if (Test-Path $StartupLink) { Remove-Item $StartupLink -Force }   # replaced by the task (1.0.0)
      Say "  Autostart:           Task Scheduler '$TaskName' (at logon; restarts the helper if it stops)" "  Autostart:           Aufgabenplanung '$TaskName' (bei Anmeldung; startet den Helfer neu, falls er stoppt)"
    } catch {
      $useTask = $false
      Write-Log "Task Scheduler not available, using the Startup folder: $($_.Exception.Message)"
      New-StartupLink $cmd
      Say "  Autostart:           $StartupLink (Task Scheduler not available, no automatic restart)" "  Autostart:           $StartupLink (Aufgabenplanung nicht verfügbar, kein automatischer Neustart)" 'Yellow'
    }

    # 4. Entry in Windows "Installed apps"
    New-Item -Path $UninstallKey -Force | Out-Null
    $ps = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $props = @{
      DisplayName     = $AppName
      DisplayVersion  = $AppVersion
      Publisher       = 'DanteGE'
      URLInfoAbout    = $AppUrl
      InstallLocation = $AppDir
      DisplayIcon     = (Join-Path $steam 'steam.exe') + ',0'
      UninstallString = "`"$ps`" -NoProfile -ExecutionPolicy Bypass -File `"$AppScript`" -Uninstall -Wait"
    }
    foreach ($k in $props.Keys) { New-ItemProperty -Path $UninstallKey -Name $k -Value $props[$k] -PropertyType String -Force | Out-Null }
    foreach ($k in 'NoModify', 'NoRepair') { New-ItemProperty -Path $UninstallKey -Name $k -Value 1 -PropertyType DWord -Force | Out-Null }
    Say '  Uninstall entry:     Settings > Apps > Installed apps' '  Deinstallation:      Einstellungen > Apps > Installierte Apps'

    # 5. Start the background helper
    Write-Log "Installed $AppVersion."
    if ($useTask) {
      Start-ScheduledTask -TaskName $TaskName -TaskPath '\'
    } else {
      Start-Process -FilePath $cmd.File -ArgumentList $cmd.Args -WindowStyle Hidden
    }
  } catch {
    Say "Installation failed: $($_.Exception.Message)" "Installation fehlgeschlagen: $($_.Exception.Message)" 'Red'
    Finish 1
  }

  Write-Host ''
  if (Get-SharedContextUrl) {
    Say 'Done. The button appears on the Downloads page within a few seconds.' 'Fertig. Der Button erscheint in wenigen Sekunden auf der Download-Seite.' 'Green'
  } elseif (Test-SteamRunning) {
    if ($NoRestart) {
      Say 'Done. Restart Steam once, then the button appears on the Downloads page.' 'Fertig. Steam einmal neu starten, danach erscheint der Button auf der Download-Seite.' 'Green'
    } else {
      $answer = Read-Host (Msg 'Steam must be restarted once. Restart now? Running downloads continue afterwards. [Y/n]' 'Steam muss einmal neu gestartet werden. Jetzt neu starten? Laufende Downloads gehen danach weiter. [J/n]')
      if ($answer -match '^(|y|yes|j|ja)$') {
        if (Restart-Steam $steam) {
          Say 'Done. The button appears on the Downloads page within a few seconds.' 'Fertig. Der Button erscheint in wenigen Sekunden auf der Download-Seite.' 'Green'
        } else {
          Say 'Steam was restarted, but the developer interface did not respond. See README > Troubleshooting.' 'Steam wurde neu gestartet, aber die Debug-Schnittstelle antwortet nicht. Siehe README > Fehlerbehebung.' 'Yellow'
        }
      } else {
        Say 'Done. Restart Steam later, then the button appears.' 'Fertig. Steam später neu starten, dann erscheint der Button.' 'Green'
      }
    }
  } else {
    Say 'Done. Start Steam, the button appears on the Downloads page.' 'Fertig. Steam starten, der Button erscheint auf der Download-Seite.' 'Green'
  }
  Finish 0
}

# ========================================================================= -Uninstall
if ($Uninstall) {
  Say "$AppName - Uninstall" "$AppName - Deinstallation" 'Cyan'
  Set-Location $env:TEMP   # so the program folder can be deleted

  # Order matters: task first (else the watchdog restarts the helper), then the helper (else it
  # loads the button again), then the button.
  if (Remove-HelperTask) { Say '  Autostart task removed.' '  Autostart-Aufgabe entfernt.' }
  $stopped = @(Stop-Helpers)
  if ($stopped.Count) { Say '  Background helper stopped.' '  Hintergrund-Helfer beendet.' }
  if (Test-Path $StartupLink) { Remove-Item $StartupLink -Force; Say '  Startup entry removed.' '  Autostart entfernt.' }
  $url = Get-SharedContextUrl
  if ($url) {
    try { $null = Invoke-SteamJs $url "window.__steamUpdateAllButton && window.__steamUpdateAllButton.stop(); 'ok'" } catch { }
    Say '  Button removed from Steam.' '  Button aus Steam entfernt.'
  }
  $steam = Get-SteamDir
  if ($steam) {
    $flag = Join-Path $steam $DebugFlagName
    if (Test-Path $flag) {
      try {
        Remove-Item $flag -Force
        Say '  Developer interface disabled (takes effect at the next Steam start).' '  Debug-Schnittstelle deaktiviert (wirksam ab dem nächsten Steam-Start).'
      } catch {
        Say "  Could not delete $flag - please delete it manually." "  $flag konnte nicht gelöscht werden - bitte von Hand löschen." 'Yellow'
      }
    }
  }
  if (Test-Path $UninstallKey) { Remove-Item $UninstallKey -Recurse -Force }
  if (Test-Path $AppDir) {
    try { Remove-Item $AppDir -Recurse -Force; Say '  Program folder removed.' '  Programmordner entfernt.' } catch { }
  }
  Write-Host ''
  Say 'Uninstalled.' 'Deinstalliert.' 'Green'
  Finish 0
}

# ========================================================================= -Once / -RunNow
if ($Once -or $RunNow) {
  $url = Get-SharedContextUrl
  if (-not $url) {
    Say "Steam's developer interface is not reachable (port $Port). Is Steam running and was it restarted after the installation?" "Steams Debug-Schnittstelle ist nicht erreichbar (Port $Port). Läuft Steam, und wurde es nach der Installation neu gestartet?" 'Red'
    Finish 1
  }
  Write-Host ("Button: " + (Install-Button $url))
  if ($RunNow) {
    $n = Invoke-SteamJs $url 'window.__steamUpdateAllButton.startAll()'
    Say "$n update(s) moved to the download queue." "$n Update(s) in die Warteschlange verschoben."
  }
  Finish 0
}

# ========================================================================= background helper
$mutex = New-Object System.Threading.Mutex($false, "Local\$AppId")
try {
  if (-not $mutex.WaitOne(0)) { exit 0 }   # already running
} catch [System.Threading.AbandonedMutexException] { }

Write-Log "Helper started (PID $PID)."
$lastState = ''
while ($true) {
  $state = ''
  try {
    $url = Get-SharedContextUrl
    if ($url) {
      $res = Install-Button $url
      $state = "steam:$res"
      if ($res -like 'installed-*') { Write-Log "Button loaded ($res)." }
    } else {
      $state = 'no-steam'
    }
  } catch {
    $state = "error:$($_.Exception.Message)"
  }
  if ($state -ne $lastState -and $state -like 'error:*') { Write-Log $state }
  $lastState = $state
  Start-Sleep -Seconds 10
}
