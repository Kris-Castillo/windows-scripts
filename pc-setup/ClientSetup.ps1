<#
=====================================================================
  ClientSetup.ps1  -  New Windows laptop setup for client installs
=====================================================================
  HOW TO RUN
    Easiest: double-click ClientSetup.bat (keep it next to this file).
    Or from an admin PowerShell:
      powershell -ExecutionPolicy Bypass -File .\ClientSetup.ps1

  WHAT IT DOES (each step can be turned on/off in the CONFIG section)
    0. Asks which profile to use:  1 = Gaming   2 = Senior
    1. Makes sure winget works (built into Windows 10/11)
    2. Creates a System Restore point before changing anything
    3. Installs that profile's app list silently
    4. Asks for client-specific extras (pick from a menu)
    5. Gaming only: detects NVIDIA / AMD graphics and installs the vendor app
    6. Applies basic Windows settings (file extensions, power, time zone),
       blocks notifications in Chrome / Edge / Firefox, and disables startup apps
    7. Optionally renames the PC
    8. Optionally runs Windows Update
    9. Writes a log + summary to the Desktop
=====================================================================
#>

# ============================ CONFIG ================================
# Edit this section to match how you like to set up machines.

# ---------- PROFILES (shown as a menu when the script starts) ----------
# Core     = installed automatically for this profile (winget IDs).
# Optional = shown as a pick-list so you can add extras per client.
# Find more IDs with:  winget search <name>
$Profiles = [ordered]@{
    "1" = @{
        Name             = "Gaming"
        Description      = "Steam, Discord, graphics control panel (NVIDIA/AMD), keeps Xbox apps"
        Core             = [ordered]@{
            "Google Chrome"          = "Google.Chrome"
            "Steam"                  = "Valve.Steam"
            "Discord"                = "Discord.Discord"
            "7-Zip"                  = "7zip.7zip"
            "VLC Media Player"       = "VideoLAN.VLC"
        }
        Optional         = [ordered]@{
            "Epic Games Launcher"    = "EpicGames.EpicGamesLauncher"
            "OBS Studio"             = "OBSProject.OBSStudio"
            "Mozilla Firefox"        = "Mozilla.Firefox"
            "Zoom"                   = "Zoom.Zoom"
        }
        InstallGpuTools  = $true
        TaskbarAlignLeft = $false
        RemoveXboxApps   = $false    # gamers often use the Xbox app / Game Pass
        AddTeamsShortcut = $false
        AddAdobeShortcut = $false
    }
    "2" = @{
        Name             = "Senior"
        Description      = "Chrome, Firefox, Word/Excel (M365), Zoom, Adobe, simple layout"
        Core             = [ordered]@{
            "Google Chrome"          = "Google.Chrome"
            "Mozilla Firefox"        = "Mozilla.Firefox"
            "Microsoft 365"          = "Microsoft.Office"
            "Zoom"                   = "Zoom.Zoom"
            "Adobe Reader"           = "Adobe.Acrobat.Reader.64-bit"
            "Microsoft Teams"        = "Microsoft.Teams"
            "7-Zip"                  = "7zip.7zip"
            "VLC Media Player"       = "VideoLAN.VLC"
        }
        Optional         = [ordered]@{
            "Google Drive"           = "Google.GoogleDrive"
            "Dropbox"                = "Dropbox.Dropbox"
        }
        InstallGpuTools  = $false
        TaskbarAlignLeft = $true     # Start button on the left, like older Windows
        RemoveXboxApps   = $true
        AddTeamsShortcut = $true
        AddAdobeShortcut = $true
    }
}

# GPU tools for the Gaming profile. The script tries each ID in order and uses the first
# one winget knows about. If none work it tells you to download it from the vendor's site.
$NvidiaToolIds = @("Nvidia.NvidiaApp", "Nvidia.GeForceExperience")
$AmdToolIds    = @("AMD.AdrenalinEdition", "AMD.AMDSoftwareAdrenalinEdition")

# ---------- UNATTENDED MODE ----------
# $true  = after you pick the profile the script never asks anything else, so you can walk away.
#          (No optional-apps menu, no PC rename; Windows Update runs automatically if enabled below.)
# $false = old behavior: also asks about optional apps, PC name, Windows Update and restart.
$Unattended                 = $true
$UnattendedRunWindowsUpdate = $true    # in unattended mode, run Windows Update automatically
$AutoRestartWhenDone        = $false   # $true = restart by itself after 60s (hides the DONE banner)

# Settings toggles ($true = do it, $false = skip)
$CreateRestorePoint   = $true
$ShowFileExtensions   = $true
$SetTimeZone          = $true
$TimeZoneId           = "Pacific Standard Time"
$SetPowerSettings     = $true
$ScreenOffMinutesAC   = 15       # plugged in
$SleepMinutesAC       = 60
$ScreenOffMinutesDC   = 5        # on battery
$SleepMinutesDC       = 15
$UpdateExistingApps   = $true    # winget upgrade --all
$AskToRenamePC        = $true
$AskToRunWinUpdate    = $true

# Desktop icons
$ShowThisPCOnDesktop  = $true    # adds the "This PC" icon
$AddSettingsShortcut  = $true    # adds a "Settings" shortcut
# (Teams / Adobe shortcuts, taskbar side and Xbox removal are set per profile above.)

# Browser notifications + startup apps (apply to BOTH profiles)
$BlockBrowserNotifications = $true   # blocks site notifications in Chrome, Edge and Firefox
$DisableStartupApps        = $true   # disables every startup entry (same as Task Manager > Startup > Disable)
# Startup entries whose name contains any of these words are left alone (security software).
# Add more words to keep other things, e.g. "Synaptics", "ELAN" (touchpad) or "Realtek" (audio).
$StartupKeep               = @("SecurityHealth", "Webroot", "WRSA")

# Bloatware removal
$RemoveBloatware      = $true
# Note: Xbox Identity Provider is NOT removed, so Minecraft / Store game sign-in keeps working.

# Edit these lists to match what you want gone. Wildcards (*) are allowed.
$BloatApps = @(
    "Microsoft.MicrosoftSolitaireCollection"
    "*CandyCrush*"
    "*Disney*"
    "*TikTok*"
    "*Facebook*"
    "*Instagram*"
    "*Netflix*"
    "*PrimeVideo*"
    "Clipchamp.Clipchamp"
    "Microsoft.BingNews"
    "Microsoft.BingWeather"
    "Microsoft.Getstarted"            # Tips
    "Microsoft.MixedReality.Portal"
    "Microsoft.MicrosoftOfficeHub"    # "Get Microsoft 365" promo app
    "Microsoft.549981C3F5F10"         # Cortana
    "Microsoft.WindowsFeedbackHub"
)
$XboxApps = @(
    "Microsoft.XboxApp"
    "Microsoft.GamingApp"
    "Microsoft.XboxGamingOverlay"
    "Microsoft.XboxGameOverlay"
    "Microsoft.XboxSpeechToTextOverlay"
    "Microsoft.Xbox.TV"
)
# ====================================================================


# ---------- Must run as Administrator (self-elevate if not) ----------
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
           ).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "Restarting as Administrator..." -ForegroundColor Yellow
    Start-Process powershell.exe "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
    exit
}

$ErrorActionPreference = "Continue"
$Desktop = [Environment]::GetFolderPath("Desktop")
$LogFile = Join-Path $Desktop ("SetupLog_{0}.txt" -f (Get-Date -Format "yyyy-MM-dd_HHmm"))
Start-Transcript -Path $LogFile | Out-Null

$Results = New-Object System.Collections.Generic.List[object]
function Add-Result($Step, $Status, $Note = "") {
    $Results.Add([pscustomobject]@{ Step = $Step; Status = $Status; Note = $Note })
}
function Section($Text) {
    Write-Host ""
    Write-Host "=== $Text ===" -ForegroundColor Cyan
}

Write-Host "New PC Setup - $env:COMPUTERNAME - $(Get-Date)" -ForegroundColor Green


# ---------- 0. Choose a profile ----------
Section "Choose a setup profile"
foreach ($k in $Profiles.Keys) {
    Write-Host ("  [{0}] {1,-8} - {2}" -f $k, $Profiles[$k].Name, $Profiles[$k].Description)
}
do {
    $choice = (Read-Host "Enter 1 or 2").Trim()
} until ($Profiles.Contains($choice))

$Chosen           = $Profiles[$choice]
$CoreApps         = $Chosen.Core
$OptionalApps     = $Chosen.Optional
$InstallGpuTools  = $Chosen.InstallGpuTools
$TaskbarAlignLeft = $Chosen.TaskbarAlignLeft
$RemoveXboxApps   = $Chosen.RemoveXboxApps
$AddTeamsShortcut = $Chosen.AddTeamsShortcut
$AddAdobeShortcut = $Chosen.AddAdobeShortcut
Write-Host "Using the $($Chosen.Name) profile." -ForegroundColor Green
Add-Result "Profile" "OK" $Chosen.Name


# ---------- 1. Make sure winget is available ----------
Section "Checking winget"
if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    Write-Host "winget not found, trying to register App Installer..." -ForegroundColor Yellow
    try {
        Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -ErrorAction Stop
        Start-Sleep -Seconds 5
    } catch {}
}
if (Get-Command winget -ErrorAction SilentlyContinue) {
    winget source update --disable-interactivity | Out-Null
    Write-Host "winget OK: $(winget --version)" -ForegroundColor Green
    $WingetOK = $true
} else {
    Write-Host "winget still unavailable. Update 'App Installer' from the Microsoft Store, then re-run." -ForegroundColor Red
    Add-Result "winget" "FAILED" "Update App Installer in Microsoft Store"
    $WingetOK = $false
}


# ---------- 2. Restore point ----------
if ($CreateRestorePoint) {
    Section "Creating restore point"
    try {
        Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop
        # Windows normally allows only one restore point per 24h; lift that limit
        New-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore" `
            -Name "SystemRestorePointCreationFrequency" -Value 0 -PropertyType DWord -Force | Out-Null
        Checkpoint-Computer -Description "Before client setup script" -RestorePointType "MODIFY_SETTINGS" -ErrorAction Stop
        Add-Result "Restore point" "OK"
    } catch {
        Add-Result "Restore point" "FAILED" $_.Exception.Message
    }
}


# ---------- 3 & 4. Pick and install apps ----------
function Install-App($Name, $Id) {
    Write-Host "Installing $Name ($Id)..." -NoNewline
    $already = winget list --id $Id --exact --accept-source-agreements 2>$null | Select-String $Id
    if ($already) {
        Write-Host " already installed" -ForegroundColor DarkGray
        Add-Result $Name "SKIPPED" "Already installed"
        return
    }
    winget install --id $Id --exact --silent --accept-package-agreements --accept-source-agreements `
        --disable-interactivity | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Write-Host " done" -ForegroundColor Green
        Add-Result $Name "OK"
    } else {
        Write-Host " failed (code $LASTEXITCODE)" -ForegroundColor Red
        Add-Result $Name "FAILED" "winget exit code $LASTEXITCODE"
    }
}

if ($WingetOK) {
    $names = @($OptionalApps.Keys)
    if ($Unattended) {
        $pick = ""    # no menu: install only the profile's core apps
    } else {
        Section "Optional apps for this client"
        for ($i = 0; $i -lt $names.Count; $i++) { Write-Host ("  [{0}] {1}" -f ($i + 1), $names[$i]) }
        $pick = Read-Host "Enter numbers separated by commas (e.g. 1,3,5), 'all', or press Enter for none"
    }

    $ToInstall = [ordered]@{}
    foreach ($k in $CoreApps.Keys) { $ToInstall[$k] = $CoreApps[$k] }
    if ($pick -eq "all") {
        foreach ($k in $names) { $ToInstall[$k] = $OptionalApps[$k] }
    } elseif ($pick) {
        foreach ($n in ($pick -split "[,\s]+")) {
            if ($n -match '^\d+$' -and [int]$n -ge 1 -and [int]$n -le $names.Count) {
                $k = $names[[int]$n - 1]; $ToInstall[$k] = $OptionalApps[$k]
            }
        }
    }

    Section "Installing apps"
    foreach ($k in $ToInstall.Keys) { Install-App $k $ToInstall[$k] }

    # Gaming profile: install the graphics vendor's control app for whatever GPU is present
    if ($InstallGpuTools) {
        Section "Graphics control panel"
        function Install-GpuTool($Label, $Ids) {
            foreach ($id in $Ids) {
                winget show --id $id --exact --accept-source-agreements --disable-interactivity 2>$null | Out-Null
                if ($LASTEXITCODE -eq 0) { Install-App $Label $id; return }
            }
            Write-Host "$Label not found in winget - download it from the vendor's website." -ForegroundColor Red
            Add-Result $Label "FAILED" "Not found in winget; install manually from the vendor's site"
        }
        $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
        Write-Host ("Detected graphics: " + ($gpus -join "; "))
        $anyGpu = $false
        if ($gpus -match "NVIDIA")          { Install-GpuTool "NVIDIA app" $NvidiaToolIds; $anyGpu = $true }
        if ($gpus -match "AMD|Radeon")      { Install-GpuTool "AMD Software"  $AmdToolIds;  $anyGpu = $true }
        if (-not $anyGpu) {
            Write-Host "No NVIDIA or AMD graphics detected - skipping." -ForegroundColor DarkGray
            Add-Result "Graphics control panel" "SKIPPED" "No NVIDIA/AMD GPU detected"
        }
    }

    if ($UpdateExistingApps) {
        Section "Updating preinstalled apps"
        winget upgrade --all --silent --accept-package-agreements --accept-source-agreements `
            --disable-interactivity | Out-Null
        Add-Result "Update existing apps" "DONE" "See log for details"
    }
}


# ---------- 4b. Remove bloatware ----------
if ($RemoveBloatware) {
    Section "Removing bloatware"
    $targets = @($BloatApps)
    if ($RemoveXboxApps) { $targets += $XboxApps }
    $provisioned = Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue
    $removed = 0
    foreach ($pattern in $targets) {
        foreach ($p in (Get-AppxPackage -AllUsers -Name $pattern -ErrorAction SilentlyContinue)) {
            try {
                Remove-AppxPackage -Package $p.PackageFullName -AllUsers -ErrorAction Stop
                Write-Host "Removed $($p.Name)" -ForegroundColor Green
                $removed++
            } catch {
                Write-Host "Could not remove $($p.Name)" -ForegroundColor DarkYellow
            }
        }
        # Also remove it from the Windows image so it doesn't return for new user accounts
        $provisioned | Where-Object { $_.DisplayName -like $pattern } | ForEach-Object {
            Remove-AppxProvisionedPackage -Online -PackageName $_.PackageName -ErrorAction SilentlyContinue | Out-Null
        }
    }
    Add-Result "Bloatware removal" "OK" "$removed app(s) removed"
}


# ---------- 5. Windows settings ----------
Section "Applying Windows settings"
$Adv = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"

if ($ShowFileExtensions) {
    Set-ItemProperty -Path $Adv -Name "HideFileExt" -Value 0
    Add-Result "Show file extensions" "OK"
}
if ($TaskbarAlignLeft) {
    Set-ItemProperty -Path $Adv -Name "TaskbarAl" -Value 0 -ErrorAction SilentlyContinue
    Add-Result "Taskbar aligned left" "OK"
}
if ($SetTimeZone) {
    try {
        Set-TimeZone -Id $TimeZoneId -ErrorAction Stop
        w32tm /resync /force 2>$null | Out-Null
        Add-Result "Time zone" "OK" $TimeZoneId
    } catch { Add-Result "Time zone" "FAILED" $_.Exception.Message }
}
if ($SetPowerSettings) {
    powercfg /change monitor-timeout-ac $ScreenOffMinutesAC
    powercfg /change standby-timeout-ac $SleepMinutesAC
    powercfg /change monitor-timeout-dc $ScreenOffMinutesDC
    powercfg /change standby-timeout-dc $SleepMinutesDC
    Add-Result "Power settings" "OK" "AC: screen $ScreenOffMinutesAC / sleep $SleepMinutesAC min; Battery: $ScreenOffMinutesDC / $SleepMinutesDC min"
}
if ($ShowThisPCOnDesktop) {
    $key = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel"
    if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }
    Set-ItemProperty -Path $key -Name "{20D04FE0-3AEA-1069-A2D8-08002B30309D}" -Value 0 -Type DWord
    Add-Result "This PC on desktop" "OK"
}
if ($AddSettingsShortcut) {
    try {
        $shell = New-Object -ComObject WScript.Shell
        $lnk = $shell.CreateShortcut((Join-Path $Desktop "Settings.lnk"))
        $lnk.TargetPath   = "explorer.exe"
        $lnk.Arguments    = "ms-settings:"
        $lnk.IconLocation = "$env:SystemRoot\ImmersiveControlPanel\SystemSettings.exe,0"
        $lnk.Save()
        Add-Result "Settings shortcut" "OK"
    } catch { Add-Result "Settings shortcut" "FAILED" $_.Exception.Message }
}
if ($AddTeamsShortcut) {
    try {
        # Teams is a Store-style app, so look up its launch ID instead of a file path
        $teams = $null
        foreach ($try in 1..5) {
            $teams = Get-StartApps | Where-Object { $_.Name -eq "Microsoft Teams" } | Select-Object -First 1
            if ($teams) { break }
            Start-Sleep -Seconds 3
        }
        if ($teams) {
            $shell = New-Object -ComObject WScript.Shell
            $lnk = $shell.CreateShortcut((Join-Path $Desktop "Microsoft Teams.lnk"))
            $lnk.TargetPath = "explorer.exe"
            $lnk.Arguments  = "shell:AppsFolder\$($teams.AppID)"
            $lnk.Save()
            Add-Result "Teams desktop shortcut" "OK"
        } else {
            Add-Result "Teams desktop shortcut" "FAILED" "Teams not found in Start apps (did the install fail?)"
        }
    } catch { Add-Result "Teams desktop shortcut" "FAILED" $_.Exception.Message }
}
if ($AddAdobeShortcut) {
    try {
        $shell = New-Object -ComObject WScript.Shell
        $lnkPath = Join-Path $Desktop "Adobe Acrobat.lnk"
        # Adobe's installer is a regular program, so look for the exe in the usual locations
        $exe = @(
            "$env:ProgramFiles\Adobe\Acrobat DC\Acrobat\Acrobat.exe",
            "${env:ProgramFiles(x86)}\Adobe\Acrobat DC\Acrobat\Acrobat.exe",
            "$env:ProgramFiles\Adobe\Acrobat Reader DC\Reader\AcroRd32.exe",
            "${env:ProgramFiles(x86)}\Adobe\Acrobat Reader DC\Reader\AcroRd32.exe"
        ) | Where-Object { Test-Path $_ } | Select-Object -First 1

        if ($exe) {
            $lnk = $shell.CreateShortcut($lnkPath)
            $lnk.TargetPath = $exe
            $lnk.Save()
            Add-Result "Adobe desktop shortcut" "OK"
        } else {
            # Fall back to the Start menu entry
            $adobe = Get-StartApps | Where-Object { $_.Name -like "*Acrobat*" } | Select-Object -First 1
            if ($adobe) {
                $lnk = $shell.CreateShortcut($lnkPath)
                $lnk.TargetPath = "explorer.exe"
                $lnk.Arguments  = "shell:AppsFolder\$($adobe.AppID)"
                $lnk.Save()
                Add-Result "Adobe desktop shortcut" "OK"
            } else {
                Add-Result "Adobe desktop shortcut" "FAILED" "Adobe not found (did the install fail?)"
            }
        }
    } catch { Add-Result "Adobe desktop shortcut" "FAILED" $_.Exception.Message }
}

# ---------- Block browser notifications ----------
if ($BlockBrowserNotifications) {
    Section "Blocking browser notifications"
    # Browser policies apply to every user on this PC and override sites the user already allowed.
    $browserPolicies = @(
        @{ Name = "Chrome";  Path = "HKLM:\SOFTWARE\Policies\Google\Chrome"
           Settings = @{ DefaultNotificationsSetting = 2; BackgroundModeEnabled = 0 } },
        @{ Name = "Edge";    Path = "HKLM:\SOFTWARE\Policies\Microsoft\Edge"
           Settings = @{ DefaultNotificationsSetting = 2; BackgroundModeEnabled = 0; StartupBoostEnabled = 0 } },
        @{ Name = "Firefox"; Path = "HKLM:\SOFTWARE\Policies\Mozilla\Firefox\Permissions\Notifications"
           Settings = @{ BlockNewRequests = 1 } }
    )
    foreach ($b in $browserPolicies) {
        try {
            if (-not (Test-Path $b.Path)) { New-Item -Path $b.Path -Force | Out-Null }
            foreach ($v in $b.Settings.GetEnumerator()) {
                Set-ItemProperty -Path $b.Path -Name $v.Key -Value $v.Value -Type DWord
            }
            Write-Host "$($b.Name): notifications blocked" -ForegroundColor Green
            Add-Result "$($b.Name) notifications blocked" "OK"
        } catch { Add-Result "$($b.Name) notifications blocked" "FAILED" $_.Exception.Message }
    }
}


# ---------- Disable all startup apps ----------
if ($DisableStartupApps) {
    Section "Disabling startup apps"
    # Task Manager's Disable button just writes a flag under StartupApproved: first byte 03 = disabled.
    # Nothing is deleted, so you can re-enable any item later in Task Manager > Startup apps.
    $disabledFlag = [byte[]](3,0,0,0,0,0,0,0,0,0,0,0)
    $SA = "Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved"
    $disabled = New-Object System.Collections.Generic.List[string]

    function Disable-StartupItem($ApprovedKey, $Name) {
        foreach ($keep in $StartupKeep) { if ($Name -like "*$keep*") { Write-Host "Keeping $Name" -ForegroundColor DarkGray; return } }
        if (-not (Test-Path $ApprovedKey)) { New-Item -Path $ApprovedKey -Force | Out-Null }
        Set-ItemProperty -Path $ApprovedKey -Name $Name -Value $disabledFlag -Type Binary
        Write-Host "Disabled startup item: $Name" -ForegroundColor Green
        $disabled.Add($Name)
    }

    try {
        # 1) Run keys (per-user, all users, 32-bit apps)
        $runKeys = @(
            @{ Run = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run";             Approved = "HKCU:\$SA\Run" },
            @{ Run = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run";             Approved = "HKLM:\$SA\Run" },
            @{ Run = "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run"; Approved = "HKLM:\$SA\Run32" }
        )
        foreach ($rk in $runKeys) {
            if (Test-Path $rk.Run) {
                foreach ($name in (Get-Item $rk.Run).Property) { Disable-StartupItem $rk.Approved $name }
            }
        }
        # 2) Startup folders (per-user and all users)
        $folders = @(
            @{ Dir = [Environment]::GetFolderPath("Startup");       Approved = "HKCU:\$SA\StartupFolder" },
            @{ Dir = [Environment]::GetFolderPath("CommonStartup"); Approved = "HKLM:\$SA\StartupFolder" }
        )
        foreach ($f in $folders) {
            if ($f.Dir -and (Test-Path $f.Dir)) {
                Get-ChildItem -Path $f.Dir -File -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -ne "desktop.ini" } |
                    ForEach-Object { Disable-StartupItem $f.Approved $_.Name }
            }
        }
        Add-Result "Startup apps disabled" "OK" "$($disabled.Count) item(s); restart to apply"
        if ($disabled.Count) { $StartupChanged = $true }
    } catch { Add-Result "Startup apps disabled" "FAILED" $_.Exception.Message }
}

# Restart Explorer so the visual changes show up right away
Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue


# ---------- 6. Rename PC ----------
$NeedsRestart = [bool]$StartupChanged   # startup changes only take effect after a restart
if ($AskToRenamePC -and -not $Unattended) {
    Section "Computer name"
    Write-Host "Current name: $env:COMPUTERNAME"
    $newName = Read-Host "New name (letters/numbers/hyphens, max 15) or Enter to keep"
    if ($newName) {
        try {
            Rename-Computer -NewName $newName -Force -ErrorAction Stop
            Add-Result "Rename PC" "OK" "$newName (after restart)"
            $NeedsRestart = $true
        } catch { Add-Result "Rename PC" "FAILED" $_.Exception.Message }
    }
}


# ---------- 7. Windows Update ----------
if ($AskToRunWinUpdate) {
    Section "Windows Update"
    if ($Unattended) {
        $ans = if ($UnattendedRunWindowsUpdate) { "y" } else { "n" }
        Write-Host "Unattended: Windows Update = $ans"
    } else {
        $ans = Read-Host "Run Windows Update now? This can take a while (y/N)"
    }
    if ($ans -match '^[yY]') {
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            if (-not (Get-PackageProvider -Name NuGet -ListAvailable -ErrorAction SilentlyContinue)) {
                Install-PackageProvider -Name NuGet -Force -Scope AllUsers | Out-Null
            }
            if (-not (Get-Module -ListAvailable PSWindowsUpdate)) {
                Install-Module PSWindowsUpdate -Force -Scope AllUsers -AllowClobber
            }
            Import-Module PSWindowsUpdate
            Install-WindowsUpdate -MicrosoftUpdate -AcceptAll -IgnoreReboot -Verbose
            Add-Result "Windows Update" "DONE" "Restart may be required"
            $NeedsRestart = $true
        } catch {
            Add-Result "Windows Update" "FAILED" $_.Exception.Message
        }
    }
}


# ---------- 8. Summary ----------
Section "SUMMARY"
$Results | Format-Table -AutoSize | Out-String | Write-Host
$failed = @($Results | Where-Object Status -eq "FAILED")
if ($failed.Count) { Write-Host "$($failed.Count) item(s) failed - check the log." -ForegroundColor Red }
else { Write-Host "Everything completed." -ForegroundColor Green }
Write-Host "Log saved to: $LogFile"

Stop-Transcript | Out-Null

# ---------- Big closing banner ----------
$Banner = @'


   #######     ######    ##    ##   ########
   ##    ##   ##    ##   ###   ##   ##
   ##    ##   ##    ##   ####  ##   ##
   ##    ##   ##    ##   ## ## ##   ######
   ##    ##   ##    ##   ##  ####   ##
   ##    ##   ##    ##   ##   ###   ##
   #######     ######    ##    ##   ########


'@

if ($failed.Count) {
    Write-Host $Banner -ForegroundColor Yellow
    Write-Host "   Finished with $($failed.Count) issue(s). Check the log on the Desktop." -ForegroundColor Yellow
} else {
    Write-Host $Banner -ForegroundColor Green
    Write-Host "   Setup complete. Everything installed successfully." -ForegroundColor Green
}
Write-Host ""

if ($NeedsRestart) {
    if ($Unattended) {
        if ($AutoRestartWhenDone) {
            Write-Host "Restarting in 60 seconds (close this window or run 'shutdown /a' to cancel)..." -ForegroundColor Yellow
            shutdown /r /t 60
        } else {
            Write-Host "   >> A restart is needed to finish. Restart the PC when you're back. <<" -ForegroundColor Yellow
        }
    } else {
        $r = Read-Host "A restart is needed. Restart now? (y/N)"
        if ($r -match '^[yY]') { Restart-Computer -Force }
    }
}
Read-Host "Press Enter to close"   # last line; nothing is waiting on this
