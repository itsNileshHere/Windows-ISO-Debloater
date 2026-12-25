# Windows ISO Debloater
# Author: itsNileshHere
# Date: 2023-11-21
# Description: A simple PSscript to modify windows iso file. For more info check README.md

param(
    [switch]$noPrompt,
    [string]$isoPath = "",
    [string]$winEdition = "",
    [string]$outputISO = "",
    [ValidateSet("yes", "no")]$useDISM = "",
    [ValidateSet("yes", "no")]$AppxRemove = "",
    [ValidateSet("yes", "no")]$CapabilitiesRemove = "",
    [ValidateSet("yes", "no")]$OnedriveRemove = "",
    [ValidateSet("yes", "no")]$EDGERemove = "",
    [ValidateSet("yes", "no")]$AIRemove = "",
    [ValidateSet("yes", "no")]$TPMBypass = "",
    [ValidateSet("yes", "no")]$UserFoldersEnable = "",
    [ValidateSet("yes", "no")]$DriverIntegrate = "",
    [ValidateSet("yes", "no")]$ESDConvert = "",
    [ValidateSet("yes", "no")]$useOscdimg = ""
)

# If -noPrompt is used, ensure required parameters are provided
if ($noPrompt) {
    $missing = @("isoPath","winEdition","outputISO") | Where-Object { [string]::IsNullOrWhiteSpace((Get-Variable $_).Value) }
    if ($missing) { Write-Error "When using -noPrompt, these parameters are required: $($missing -join ', ')"; Exit 1 }
}

# Disable Pause if -noprompt is used
if ($noPrompt) { function Pause { } }

# Administrator Privileges
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "This script must be run as Administrator. Re-launching with elevated privileges..." -ForegroundColor Yellow

    # Resolve relative paths before relaunching
    if ($isoPath -and -not [System.IO.Path]::IsPathRooted($isoPath)) {
        $isoPath = Join-Path -Path $PSScriptRoot -ChildPath $isoPath | Resolve-Path -ErrorAction SilentlyContinue
        if (-not $isoPath) {
            $isoPath = Join-Path -Path (Get-Location).Path -ChildPath $PSBoundParameters['isoPath']
            if (Test-Path $isoPath) {
                $isoPath = (Get-Item $isoPath).FullName
            }
        }
    }
    if ($outputISO -and -not [System.IO.Path]::IsPathRooted($outputISO)) {
        $outputISO = Join-Path -Path (Get-Location).Path -ChildPath $outputISO
        $outputISO = [System.IO.Path]::GetFullPath($outputISO)
    }

    $params = @()
    $PSBoundParameters.GetEnumerator() | ForEach-Object {
        if ($_.Value -is [switch] -and $_.Value) { $params += "-$($_.Key)" }
        elseif ($_.Value -is [string] -and $_.Value) {
            # Use resolved paths for isoPath and outputISO
            if ($_.Key -eq 'isoPath' -and $isoPath) { $params += "-$($_.Key)", "`"$isoPath`"" }
            elseif ($_.Key -eq 'outputISO' -and $outputISO) { $params += "-$($_.Key)", "`"$outputISO`"" }
            else { $params += "-$($_.Key)", "`"$($_.Value)`"" }
        }
    }
    $argss = "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Path)`" $($params -join ' ')"
    if (Get-Command wt -ErrorAction SilentlyContinue) { Start-Process wt "PowerShell $argss" -Verb RunAs }
    else { Start-Process PowerShell $argss -Verb RunAs }
    Exit
}
Clear-Host
try { & chcp.com 65001 >$null 2>&1 } catch {}
try {
    [Console]::InputEncoding = [System.Text.Encoding]::UTF8
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    $OutputEncoding = [System.Text.Encoding]::UTF8
} catch {}
$PSDefaultParameterValues['Out-File:Encoding'] = 'utf8'
$PSDefaultParameterValues['*:Encoding'] = 'utf8'

$asciiArt = @"
 _       ___           __                      _________ ____     ____       __    __            __
| |     / (_)___  ____/ /___ _      _______   /  _/ ___// __ \   / __ \___  / /_  / /___  ____ _/ /____  _____
| | /| / / / __ \/ __  / __ \ | /| / / ___/   / / \__ \/ / / /  / / / / _ \/ __ \/ / __ \/ __ `/ __/ _ \/ ___/
| |/ |/ / / / / / /_/ / /_/ / |/ |/ (__  )  _/ / ___/ / /_/ /  / /_/ /  __/ /_/ / / /_/ / /_/ / /_/  __/ /
|__/|__/_/_/ /_/\__,_/\____/|__/|__/____/  /___//____/\____/  /_____/\___/_.___/_/\____/\__,_/\__/\___/_/
                                                                                        -By itsNileshHere
"@

Write-Host $asciiArt -ForegroundColor Cyan
Write-Host "Starting Windows ISO Debloater Script..." -ForegroundColor Green
$bullet = [char]0x2022
Write-Host "`nImportant Notes:" -ForegroundColor Yellow
Write-Host "  $bullet " -ForegroundColor DarkCyan -NoNewline; Write-Host " Some prompts will appear during the process." -ForegroundColor Gray
Write-Host "  $bullet " -ForegroundColor DarkCyan -NoNewline; Write-Host " Administrative privileges are required to run this script." -ForegroundColor Gray
Write-Host "  $bullet " -ForegroundColor DarkCyan -NoNewline; Write-Host " Review the script beforehand to understand its actions." -ForegroundColor Gray
Write-Host "  $bullet " -ForegroundColor DarkCyan -NoNewline; Write-Host " To whitelist a package, open the script and comment out the corresponding Packagename." -ForegroundColor Gray
Write-Host "  $bullet " -ForegroundColor DarkCyan -NoNewline; Write-Host " Select the ISO to proceed." -ForegroundColor Gray
$scriptDirectory = "$PSScriptRoot"
$logFilePath = Join-Path -Path $scriptDirectory -ChildPath 'script_log.txt'         # Log File Path
$transcript = "$env:TEMP\transcript_$(Get-Random).txt"                              # Start Transcript
Start-Transcript $transcript -Append -ErrorAction SilentlyContinue 2>&1 | Out-Null

# Get system information
$osInfo = Get-WmiObject -Class Win32_OperatingSystem
$logEntry = @"
$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') - Script started
- Launched As: $((Get-CimInstance Win32_Process -Filter "ProcessId = $PID").CommandLine)
- Windows Version: $($osInfo.Caption) $($osInfo.Version) (Build $($osInfo.BuildNumber))
- System Architecture: $($osInfo.OSArchitecture)
- Install Date: $([Management.ManagementDateTimeConverter]::ToDateTime($osInfo.InstallDate).ToString())
- System Language: $((Get-Culture).DisplayName)
- Default Language: $((Get-UICulture).DisplayName)
- Windows Directory: $($env:windir)`n
"@

# Initialize log file
$logEntry | Out-File -FilePath $logFilePath -Append

# Function to write logs
function Write-Log {
    [CmdletBinding()]
    param ([Parameter(ValueFromPipeline=$true)][object]$InputObj, [string]$msg, [switch]$Raw, [string]$Sep = " || ")
    process {
        $content = if ($msg) { $msg } elseif ($null -ne $InputObj) { if ($InputObj -is [string]) { $InputObj } else { $InputObj | Out-String } } else { return }
        if (-not $Raw -and ($content = $content.Trim())) {
            $lines = @($content -split '\n' | Where-Object { $t = $_.Trim(); $t -and -not ($t -match '^\[=*\s*(\d+(?:\.\d+)?)%\s*=*\s*\]$' -and [double]$matches[1] -lt 100) })
            if ($lines.Count -eq 0) { return }
            $cut = $lines | Where-Object { $_ -match '^\s*\+\s*(CategoryInfo|FullyQualifiedErrorId)\s*:' } | Select-Object -First 1
            if ($cut) { $lines = $lines[0..($lines.IndexOf($cut) - 1)] }
            if ($lines.Count -gt 1) {
                $processedLines = foreach ($line in $lines) {
                    $trimmed = $line.Trim()
                    if ($trimmed -match '^At\s+(.+)') { "At $($matches[1])" }
                    elseif ($trimmed -match '^\s*\+\s*~+') { continue }  # Skip underline line
                    elseif ($trimmed -match '^\s*\+\s*(.+)') { "+ " + ($matches[1] -replace '\s{2,}', ' ') }
                    elseif ($trimmed -match '^\s*\+?\s*(\w+\w+)\s*:\s*(.+)') { "$($matches[1]): $($matches[2])" }
                    elseif ($trimmed -notmatch '^-{4,}' -and $trimmed) { $trimmed -replace '\s{2,}', ' ' }
                }
                $content = $processedLines -join $Sep
            } else { $content = $content -replace '\s{2,}', ' ' }
        }
        if ($content) { Add-Content -Path "$logFilePath" -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') - $content" }
    }
}

# Function to invoke DISM commands if powershell fails
function Invoke-DismFailsafe {
    param([scriptblock]$PS, [scriptblock]$Dism)
    if ($useDISM -ieq "yes") {
        & $Dism 2>&1 | Write-Log
    } else {
        try { & $PS 2>&1 | Write-Log } catch { & $Dism 2>&1 | Write-Log }
    }
}

# Minimal modern CLI output helper
$script:uiInteractive = $true
try { $script:uiInteractive = -not [Console]::IsOutputRedirected } catch { $script:uiInteractive = $false }
$script:barFull = [char]0x2588
$script:barEmpty = [char]0x2591
$script:uiGlyphs = @{
    ok = @{ Char = [string][char]0x2713; Color = 'Green' }
    fail = @{ Char = [string][char]0x2717; Color = 'Red' }
    warn = @{ Char = '!'; Color = 'Yellow' }
    skip = @{ Char = [string][char]0x00B7; Color = 'DarkGray' }
    step = @{ Char = [string][char]0x203A; Color = 'Cyan' }
    '?' = @{ Char = '?'; Color = 'Yellow' }
    '..' = @{ Char = [string][char]0x00BB; Color = 'DarkGray' }
    info = @{ Char = [string][char]0x2022; Color = 'DarkCyan' }
}

function Write-Status {
    param([string]$Tag, [string]$Text, [string]$Color = 'Gray', [switch]$NoNewline)
    $glyph = if ($script:uiGlyphs.ContainsKey($Tag)) { $script:uiGlyphs[$Tag] } else { $script:uiGlyphs['info'] }
    if ($Tag -eq '?') {
        try { if (-not [Console]::IsInputRedirected) { $Host.UI.RawUI.FlushInputBuffer() } } catch {}
        $Color = 'White'
    }
    elseif ($Tag -eq 'step') { Write-Host "" }
    Write-Host ("  {0}  " -f $glyph.Char) -ForegroundColor $glyph.Color -NoNewline
    Write-Host $Text -ForegroundColor $Color -NoNewline:$NoNewline
}

# Confirmation Function
function Get-Confirmation {
    param([string]$Question, [bool]$DefaultValue = $true, [string]$Description = "")
    $defaultText = if ($DefaultValue) { "Y" } else { "N" }
    $optionsText = if ($DefaultValue) { "Y/n" } else { "y/N" }
    $cursor = [char]0x203A
    do {
        Write-Status '?' $Question -NoNewline
        if ($Description) { Write-Host "  - $Description" -ForegroundColor DarkGray -NoNewline }
        Write-Host "  [$optionsText] $cursor " -ForegroundColor Yellow -NoNewline
        $answer = Read-Host
        if ([string]::IsNullOrWhiteSpace($answer)) {
            Write-Status 'skip' "Using default: $defaultText" -Color DarkGray
            return $DefaultValue
        }
        $answer = $answer.ToUpper()
        if ($answer -eq 'Y') { return $true }
        if ($answer -eq 'N') { return $false }
        Write-Status 'warn' "Please enter 'Y', 'N', or press Enter for default ($defaultText)." -Color Yellow
    } while ($true)
}

# Parameter Value Validation Function
function Get-ParameterValue {
    param( [string]$ParameterValue, [bool]$DefaultValue, [string]$Question, [string]$Description )
    if ($ParameterValue -ne "") { return $ParameterValue -eq "yes" }
    if ($noPrompt) { return $DefaultValue }
    # If neither noPrompt nor param was provided, prompt the user
    return Get-Confirmation -Question $Question -DefaultValue $DefaultValue -Description $Description
}

# Cleanup Function
function Remove-TempFiles {
    if ($script:bootJob) {
        $null = Wait-Job -Job $script:bootJob
        $jobRes = Receive-Job -Job $script:bootJob -ErrorAction SilentlyContinue | Select-Object -Last 1
        if ($jobRes -and $jobRes.Logs) { $jobRes.Logs | Write-Log }
        Remove-Job -Job $script:bootJob -Force -ErrorAction SilentlyContinue
        $script:bootJob = $null
    }
    $widTempRoot = "$env:SystemDrive\WIDTemp"
    $widMountRoot = Join-Path $widTempRoot "mountdir"
    $mountedDirs = @(
        try { Get-WindowsImage -Mounted -ErrorAction Stop | Where-Object { $_.Path -like "$widMountRoot\*" } | ForEach-Object { $_.Path.TrimEnd('\') } }
        catch { Write-Log -msg "Get-WindowsImage -Mounted failed during cleanup: $_" }
        @($installMountDir, (Join-Path $widMountRoot "bootWIM")) | Where-Object { $_ -and (Test-Path (Join-Path $_ "Windows")) } | ForEach-Object { $_.TrimEnd('\') }
    ) | Where-Object { $_ } | Sort-Object -Unique

    $stillMounted = $false
    foreach ($mntDir in $mountedDirs) {
        Write-Log -msg "Discarding mounted image before cleanup: $mntDir"
        Invoke-DismFailsafe { Dismount-WindowsImage -Path $mntDir -Discard -ErrorAction Stop } { & dism.exe /unmount-image "/mountdir:$mntDir" /discard }
        if (Test-Path (Join-Path $mntDir "Windows")) { $stillMounted = $true }
    }
    if ($stillMounted) {
        Write-Log -msg "Warning: image still mounted; skipping temp directory deletion"
        Invoke-DismFailsafe { Clear-WindowsCorruptMountPoint } { & dism.exe /Cleanup-Mountpoints }
    }
    elseif (Test-Path $widTempRoot) {
        Remove-Item -Path $widTempRoot -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
    }

    Stop-Transcript 2>&1 | Write-Log
    if ($transcript -and (Test-Path $transcript)) {
        $content = Get-Content $transcript | Where-Object { $_ -notmatch "^(Windows PowerShell transcript|Start time:|Username:|RunAs User:|Configuration|Host Application:|Process ID:|PS[A-Z]|BuildVersion:|CLRVersion:|WSManStackVersion:|SerializationVersion:|Transcript started|PS C:\\|^\*{10,}|End time:)" -and $_.Trim() }
        Add-Content $logFilePath -Value ("`nTerminal Snapshot - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')`n" + ($content -join "`n"))
        Remove-Item $transcript -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
    }
}

# Set Ownership Permissions
function Set-Ownership {
    param([string]$Path, [string[]]$Registry)
    if ($Path) {
        try {
            $FullPath = [System.IO.Path]::GetFullPath($Path)
            if (-not (Test-Path -Path $FullPath)) { return $true }
            $IsFolder = (Get-Item $FullPath).PSIsContainer

            # Try ACL method
            try {
                $Acl = Get-Acl $FullPath
                $Acl.SetOwner([System.Security.Principal.NTAccount]"Administrators")
                $CurrentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
                $AccessRule = New-Object System.Security.AccessControl.FileSystemAccessRule($CurrentUser, "FullControl", $(if ($IsFolder) {"ContainerInherit,ObjectInherit"} else {"None"}), "None", "Allow")
                $Acl.SetAccessRule($AccessRule)
                Set-Acl -Path $FullPath -AclObject $Acl

                if ($IsFolder) { Get-ChildItem -Path $FullPath -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
                        try { $ChildAcl = Get-Acl $_.FullName
                            $ChildAcl.SetOwner([System.Security.Principal.NTAccount]"Administrators")
                            $ChildAcl.SetAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($CurrentUser, "FullControl", "Allow")))
                            Set-Acl -Path $_.FullName -AclObject $ChildAcl
                        }
                        catch {}
                    }
                }
                Write-Log -msg "[ACL] Set ownership for: $FullPath"
                return $true
            }

            # Fallback to icals
            catch { Write-Log -msg "ACL method failed for: $FullPath"
                try {
                    & icacls.exe "$FullPath" /setowner "Administrators" /T /C 2>&1 | Out-Null
                    & icacls.exe "$FullPath" /grant "${CurrentUser}:(F)" /T /C 2>&1 | Out-Null
                    & icacls.exe "$FullPath" /grant "Administrators:(F)" /T /C 2>&1 | Out-Null
                    Write-Log -msg "[icacls] Set ownership for: $FullPath"
                    return $true
                }
                catch { Write-Log -msg "icacls fallback failed for: $FullPath - $($_.Exception.Message)"; return $false }
            }
        }
        catch { Write-Log -msg "Failed to own path: $Path - $($_.Exception.Message)"; return $false }
    }
    if ($Registry) {
        try {
            $sid = (New-Object System.Security.Principal.NTAccount("BUILTIN\Administrators")).Translate([System.Security.Principal.SecurityIdentifier])
            $rule = New-Object System.Security.AccessControl.RegistryAccessRule("Administrators", "FullControl", "ContainerInherit", "None", "Allow")
            foreach ($keyPath in $Registry) {
                $key = $null
                try {
                    $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($keyPath, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree, [System.Security.AccessControl.RegistryRights]::TakeOwnership)
                    if ($key) {
                        $acl = $key.GetAccessControl()
                        $acl.SetOwner($sid)
                        $key.SetAccessControl($acl)
                        $key.Close()
                        $key.Dispose()
                        $key = $null
                        $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($keyPath, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree, [System.Security.AccessControl.RegistryRights]::ChangePermissions)
                        if ($key) {
                            $acl = $key.GetAccessControl()
                            $acl.SetAccessRule($rule)
                            $key.SetAccessControl($acl)
                            Write-Log -msg "Set ownership for registry: $keyPath"
                        }
                    } else { Write-Log -msg "Unable to open reg-key: $keyPath" }
                }
                catch { Write-Log -msg "Failed to own reg-key: $keyPath - $($_.Exception.Message)" }
                finally {
                    if ($key) { $key.Close(); $key.Dispose(); $key = $null }
                }
            }
            return $true
        } catch { Write-Log -msg "Failed to own reg-key: $($_.Exception.Message)"; return $false }
    }
    return $false
}

# Force Remove Function
function Set-OwnAndRemove {
    param([Parameter(Mandatory=$true)][string]$Path)
    try {
        $FullPath = [System.IO.Path]::GetFullPath($Path)
        if (-not (Test-Path -Path $FullPath)) { return $true }
        try {
            $ownershipResult = Set-Ownership -Path $Path
            if (-not $ownershipResult) { throw "ACL method failed" }
            Remove-Item -Path $FullPath -Force -Recurse -ErrorAction Stop
            Write-Log -msg "Removed with ACL: $FullPath"
            return $true
        } catch {
            Write-Log -msg "ACL method failed for: $FullPath"
            try {
                $IsFolder = (Get-Item $FullPath -ErrorAction Stop).PSIsContainer
                $CurrentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
                if($IsFolder) { takeown /F "$FullPath" /R /D Y 2>&1 | Write-Log }
                else { takeown /F "$FullPath" /A 2>&1 | Write-Log }
                foreach ($Perm in @("*S-1-5-32-544:F", "System:F", "Administrators:F", "$CurrentUser`:F")) {
                    try {
                        if($IsFolder) { icacls "$FullPath" /grant:R "$Perm" /T /C 2>&1 | Write-Log }
                        else { icacls "$FullPath" /grant:R "$Perm" 2>&1 | Write-Log }
                        if ($LASTEXITCODE -eq 0) { break }
                    } catch { continue }
                }
                Remove-Item -Path $FullPath -Force -Recurse -ErrorAction Stop
                Write-Log -msg "Removed with icacls: $FullPath"
                return $true
            } catch { Write-Log -msg "Failed to remove: $FullPath - $($_.Exception.Message)"; return $false }
        }
    } catch { Write-Log -msg "Error processing path: $Path - $($_.Exception.Message)"; return $false }
}

# Function to check internet connection
function Test-InternetConnection {
    param (
        [int]$maxAttempts = 3,
        [int]$retryDelay = 5,
        [string]$hostname = "1.1.1.1", # Cloudflare DNS
        [int]$port = 53,
        [int]$timeout = 5000
    )
    for ($attempt = 1; $attempt -le $maxAttempts; $attempt++) {
        try {
            $client = [Net.Sockets.TcpClient]::new()
            if ($client.ConnectAsync($hostname, $port).Wait($timeout)) {
                $client.Close(); return $true
            }
            $client.Close()
        } catch {}
        Write-Status 'warn' "No internet connection, retrying in ${retryDelay}s..." -Color DarkGray
        Start-Sleep -Seconds $retryDelay
    }
    Write-Status 'fail' "No internet connection after $maxAttempts attempts." -Color Red
    Write-Status 'info' "Check your connection and try again." -Color DarkGray

    while ($true) {
        Write-Host ""
        Write-Status '?' "Press 't' to try again or 'q' to quit: " -NoNewline
        $internetChoice = Read-Host
        switch ($internetChoice.ToLower()) {
            't' { return Test-InternetConnection @PSBoundParameters }
            'q' {
                Remove-TempFiles
                Exit
            }
            default { Write-Status 'warn' "Enter 't' or 'q'." -Color Yellow }
        }
    }
}

# Image Info Function
function Get-WimDetails {
    param (
        [string]$ImagePath,
        [int]$ImageIndex = 1,
        [Parameter(Mandatory = $true)][string]$MountPath
    )
    try {
        $buildNumber = $null
        $langCode = $null

        # Primary: structured UTF-16 WIM metadata via Get-WindowsImage
        if ($ImagePath -and (Test-Path -Path $ImagePath)) {
            try {
                $imgInfo = Get-WindowsImage -ImagePath $ImagePath -Index $ImageIndex -ErrorAction Stop
                if ($imgInfo) {
                    if ($imgInfo.Build -and [int]$imgInfo.Build -gt 0) {
                        $buildNumber = [int]$imgInfo.Build
                    }
                    if ($imgInfo.Languages -and $imgInfo.Languages.Count -gt 0) {
                        $defIdx = if ($null -ne $imgInfo.DefaultLanguageIndex -and $imgInfo.DefaultLanguageIndex -ge 0 -and $imgInfo.DefaultLanguageIndex -lt $imgInfo.Languages.Count) { [int]$imgInfo.DefaultLanguageIndex } else { 0 }
                        $candidate = [string]$imgInfo.Languages[$defIdx]
                        if ($candidate -match '^[a-z]{2,3}(-[A-Za-z0-9]{2,4}){0,2}$') {
                            $langCode = $candidate
                        }
                    }
                    Write-Log -msg "Get-WindowsImage metadata: Build=$buildNumber, Language=$langCode"
                }
            }
            catch {
                Write-Log -msg "Get-WindowsImage metadata lookup failed, falling back: $_"
            }
        }

        # Fallback for build number: mounted ntoskrnl.exe version info
        if (-not $buildNumber) {
            $kernelPath = Join-Path -Path $MountPath -ChildPath "Windows\System32\ntoskrnl.exe"
            if (Test-Path -Path $kernelPath) {
                $kernelVersion = (Get-Item $kernelPath -ErrorAction SilentlyContinue).VersionInfo
                if ($kernelVersion -and $kernelVersion.ProductBuildPart -gt 0) {
                    $buildNumber = [int]$kernelVersion.ProductBuildPart
                }
            }
        }

        # Fallback for language/build: DISM /Get-Intl /English
        if (-not $buildNumber -or -not $langCode) {
            $out = & dism.exe "/Image:$MountPath" /Get-Intl /English 2>&1 | Out-String
            Write-Log -msg "DISM Output for Get-WimDetails:`n$out"
            if (-not $buildNumber) {
                $buildMatch = [regex]::Match($out, "(?i)Image Version\s*:\s*\d+\.\d+\.(\d+)\.\d+")
                if ($buildMatch.Success) { $buildNumber = [int]$buildMatch.Groups[1].Value }
            }
            if (-not $langCode) {
                $langMatch = [regex]::Match($out, "(?i)Default\s+system\s+UI\s+language\s*:\s*([a-z]{2,3}(?:-[A-Za-z0-9]{2,4}){1,2})")
                if ($langMatch.Success) { $langCode = $langMatch.Groups[1].Value }
            }
        }

        # Final fallback for language: offline SYSTEM hive Default/InstallLanguage LCID
        if (-not $langCode) {
            $sysHive = Join-Path -Path $MountPath -ChildPath "Windows\System32\config\SYSTEM"
            if (Test-Path -Path $sysHive) {
                $hiveLoaded = $false
                try {
                    & reg.exe load HKLM\zINTL_SYSTEM "$sysHive" 2>&1 | Out-Null
                    if ($LASTEXITCODE -eq 0) {
                        $hiveLoaded = $true
                        $nlsKey = Get-ItemProperty -Path "Registry::HKLM\zINTL_SYSTEM\ControlSet001\Control\Nls\Language" -ErrorAction SilentlyContinue
                        $lcidHex = if ($nlsKey.InstallLanguage) { $nlsKey.InstallLanguage } else { $nlsKey.Default }
                        if ($lcidHex) {
                            $langCode = [System.Globalization.CultureInfo]::GetCultureInfo([Convert]::ToInt32([string]$lcidHex, 16)).Name
                            Write-Log -msg "Resolved language from offline SYSTEM hive LCID $lcidHex : $langCode"
                        }
                    }
                }
                catch { Write-Log -msg "Offline SYSTEM hive language fallback failed: $_" }
                finally {
                    if ($hiveLoaded) {
                        [GC]::Collect()
                        [GC]::WaitForPendingFinalizers()
                        & reg.exe unload HKLM\zINTL_SYSTEM 2>&1 | Out-Null
                    }
                }
            }
        }

        [PSCustomObject]@{
            BuildNumber = $buildNumber
            Language = $langCode
        }
    }
    catch {
        Write-Host "Failed to get WIM info: $($_.Exception.Message)" -ForegroundColor Red
        return $null
    }
}

# Get Image Index Function
function Get-ImageIndex {
    param ( [Parameter(Mandatory = $true)][string]$ImagePath )
    try {
        $rawImages = @(Get-WindowsImage -ImagePath $ImagePath -ErrorAction Stop)
        if ($rawImages.Count -gt 0) {
            $images = @($rawImages | ForEach-Object {
                $imgName = if ([string]::IsNullOrWhiteSpace($_.ImageName) -or $_.ImageName -eq "<undefined>") { "Windows Image $($_.ImageIndex)" } else { $_.ImageName }
                [PSCustomObject]@{
                    Index = [int]$_.ImageIndex
                    ImageName = $imgName
                    ImageDescription = [string]$_.ImageDescription
                }
            })
            Write-Log -msg "Get-WindowsImage retrieved $($images.Count) image(s) from $ImagePath"
            return $images
        }
    }
    catch {
        Write-Log -msg "Get-WindowsImage failed, falling back to dism.exe: $_"
    }

    try {
        $out = @(& dism.exe /get-wiminfo "/wimfile:$ImagePath" /english 2>$null)
        Write-Log -msg "DISM Output for Get-ImageIndex:`n$($out -join "`n")"
        if ($LASTEXITCODE -ne 0 -or $out.Count -eq 0) { throw "DISM failed to read image file: $ImagePath" }
        $images = @()
        $indexPattern = '^\s*Index\s*:\s*(\d+)\s*$'
        $namePattern = '^\s*Name\s*:\s*(.+)$'
        for ($i = 0; $i -lt $out.Count; $i++) {
            if ($out[$i] -match $indexPattern) {
                $index = [int]$matches[1]
                for ($j = $i + 1; $j -lt [Math]::Min($i + 5, $out.Count); $j++) {
                    if ($out[$j] -match $namePattern) {
                        $name = $matches[1].Trim()
                        if ([string]::IsNullOrWhiteSpace($name) -or $name -eq "<undefined>") {
                            $name = "Windows Image $index"
                        }
                        $images += [PSCustomObject]@{
                            Index = $index
                            ImageName = $name
                            ImageDescription = ""
                        }
                        break
                    }
                }
            }
        }
        return $images
    }
    catch {
        Write-Log -msg "Failed to get image information: $($_.Exception.Message)"
        return $null
    }
}

# Ensure WIM XML metadata required by Windows Setup is populated
function Ensure-WimImageMetadata {
    param (
        [Parameter(Mandatory = $true)][string]$WimPath,
        [int]$ImageIndex = 1,
        [string]$FallbackName = "Windows"
    )
    if (-not ('WimMetadataHelper' -as [type])) {
        Add-Type -ReferencedAssemblies 'System.Xml' -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
using System.Xml;

public static class WimMetadataHelper {
    private const uint WIM_GENERIC_READ = 0x80000000;
    private const uint WIM_GENERIC_WRITE = 0x40000000;
    private const uint WIM_OPEN_EXISTING = 3;

    [DllImport("wimgapi.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr WIMCreateFile(string wimPath, uint desiredAccess, uint creationDisposition, uint flagsAndAttributes, uint compressionType, out uint creationResult);

    [DllImport("wimgapi.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool WIMSetTemporaryPath(IntPtr hWim, string tempPath);

    [DllImport("wimgapi.dll", SetLastError = true)]
    private static extern IntPtr WIMLoadImage(IntPtr hWim, uint imageIndex);

    [DllImport("wimgapi.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool WIMGetImageInformation(IntPtr hImage, out IntPtr pvImageInfo, out uint cbImageInfo);

    [DllImport("wimgapi.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool WIMSetImageInformation(IntPtr hImage, byte[] pvImageInfo, uint cbImageInfo);

    [DllImport("wimgapi.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool WIMCloseHandle(IntPtr hObject);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr LocalFree(IntPtr hMem);

    private static bool IsBlankOrUndefined(string val) {
        return string.IsNullOrWhiteSpace(val) || val.Trim().Equals("<undefined>", StringComparison.OrdinalIgnoreCase);
    }

    private static bool EnsureElement(XmlDocument doc, XmlElement root, string tagName, string value) {
        XmlElement elem = root[tagName];
        if (elem == null) {
            elem = doc.CreateElement(tagName);
            elem.InnerText = value;
            root.AppendChild(elem);
            return true;
        }
        if (IsBlankOrUndefined(elem.InnerText)) {
            elem.InnerText = value;
            return true;
        }
        return false;
    }

    public static bool EnsureRequiredFields(string wimPath, uint imageIndex, string fallbackName, string tempDir, out string summary) {
        summary = "";
        IntPtr hWim = IntPtr.Zero;
        IntPtr hImage = IntPtr.Zero;
        IntPtr pInfo = IntPtr.Zero;
        try {
            uint created;
            hWim = WIMCreateFile(wimPath, WIM_GENERIC_READ | WIM_GENERIC_WRITE, WIM_OPEN_EXISTING, 0, 0, out created);
            if (hWim == IntPtr.Zero) {
                throw new InvalidOperationException("WIMCreateFile failed. Win32 error: " + Marshal.GetLastWin32Error());
            }
            if (!WIMSetTemporaryPath(hWim, tempDir)) {
                throw new InvalidOperationException("WIMSetTemporaryPath failed. Win32 error: " + Marshal.GetLastWin32Error());
            }
            hImage = WIMLoadImage(hWim, imageIndex);
            if (hImage == IntPtr.Zero) {
                throw new InvalidOperationException("WIMLoadImage failed. Win32 error: " + Marshal.GetLastWin32Error());
            }
            uint cbInfo;
            if (!WIMGetImageInformation(hImage, out pInfo, out cbInfo) || pInfo == IntPtr.Zero || cbInfo == 0) {
                throw new InvalidOperationException("WIMGetImageInformation failed. Win32 error: " + Marshal.GetLastWin32Error());
            }
            byte[] raw = new byte[cbInfo];
            Marshal.Copy(pInfo, raw, 0, (int)cbInfo);
            bool hasBom = raw.Length >= 2 && raw[0] == 0xFF && raw[1] == 0xFE;
            string xmlText = Encoding.Unicode.GetString(raw).TrimStart('\uFEFF').TrimEnd('\0');

            XmlDocument doc = new XmlDocument();
            doc.PreserveWhitespace = true;
            doc.LoadXml(xmlText);
            XmlElement root = doc.DocumentElement;
            if (root == null) throw new InvalidOperationException("WIM image XML has no root element.");

            string name = (root["NAME"] != null && !IsBlankOrUndefined(root["NAME"].InnerText)) ? root["NAME"].InnerText.Trim() : fallbackName;
            string desc = (root["DESCRIPTION"] != null && !IsBlankOrUndefined(root["DESCRIPTION"].InnerText)) ? root["DESCRIPTION"].InnerText.Trim() : name;
            string editionId = null;
            XmlNode editionNode = root.SelectSingleNode("WINDOWS/EDITIONID");
            if (editionNode != null && !IsBlankOrUndefined(editionNode.InnerText)) {
                editionId = editionNode.InnerText.Trim();
            }

            bool changed = false;
            changed |= EnsureElement(doc, root, "NAME", name);
            changed |= EnsureElement(doc, root, "DESCRIPTION", desc);
            changed |= EnsureElement(doc, root, "DISPLAYNAME", name);
            changed |= EnsureElement(doc, root, "DISPLAYDESCRIPTION", desc);
            if (!string.IsNullOrEmpty(editionId)) {
                changed |= EnsureElement(doc, root, "FLAGS", editionId);
            }

            if (!changed) {
                summary = "WIM metadata already complete";
                return false;
            }

            StringBuilder sb = new StringBuilder();
            XmlWriterSettings settings = new XmlWriterSettings { OmitXmlDeclaration = true, Indent = false };
            using (XmlWriter writer = XmlWriter.Create(sb, settings)) {
                doc.Save(writer);
            }
            string updated = (hasBom ? "\uFEFF" : "") + sb.ToString() + "\0";
            byte[] outBytes = Encoding.Unicode.GetBytes(updated);
            if (!WIMSetImageInformation(hImage, outBytes, (uint)outBytes.Length)) {
                throw new InvalidOperationException("WIMSetImageInformation failed. Win32 error: " + Marshal.GetLastWin32Error());
            }
            summary = "Updated missing WIM metadata (NAME='" + name + "', DESCRIPTION='" + desc + "', FLAGS='" + (editionId ?? "") + "')";
            return true;
        }
        finally {
            if (pInfo != IntPtr.Zero) LocalFree(pInfo);
            if (hImage != IntPtr.Zero) WIMCloseHandle(hImage);
            if (hWim != IntPtr.Zero) WIMCloseHandle(hWim);
        }
    }
}
'@
    }
    $summary = ""
    $tempDir = Join-Path -Path $env:TEMP -ChildPath ("wid_wimmeta_" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
    try {
        $updated = [WimMetadataHelper]::EnsureRequiredFields($WimPath, [uint32]$ImageIndex, $FallbackName, $tempDir, [ref]$summary)
        Write-Log -msg $summary
        return $updated
    }
    finally {
        Remove-Item -Path $tempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# Oscdimg Path
$OscdimgPath = "$env:SystemDrive\Program Files (x86)\Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg"
$Oscdimg = Join-Path -Path $OscdimgPath -ChildPath 'oscdimg.exe'

# Autounattend.xml Path
$autounattendXmlPath = Join-Path -Path $scriptDirectory -ChildPath "Autounattend.xml"

# Download Autounattend.xml if not exists
if (-not (Test-Path $autounattendXmlPath)) {
    $ProgressPreference = 'SilentlyContinue'
    try { Invoke-WebRequest "https://itsnileshhere.github.io/Windows-ISO-Debloater/autounattend.xml" -OutFile $autounattendXmlPath -UseBasicParsing }
    catch { Write-Log -msg "Warning: Unable to download Autounattend.xml" }
    finally { $ProgressPreference = 'Continue' }
}

# Mount ISO Dialog
function Select-ISOFile {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.InitialDirectory = [Environment]::GetFolderPath("Desktop")
    $dialog.Filter = "ISO files (*.iso)|*.iso"
    $dialog.Title = "Select Windows ISO File"

    if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        return $dialog.FileName
    } else {
        return $null
    }
}

if ($isoPath) {$isoFilePath = $isoPath}     # If ISO path is provided as parameter
else {$isoFilePath = Select-ISOFile}        # Prompt user to select ISO file
if ($null -eq $isoFilePath) {
    Write-Status 'fail' "No ISO file selected. Exiting." -Color Red
    Write-Log -msg "No file selected"
    Pause
    Exit
}

Write-Status 'step' "Source ISO" -Color White
Write-Status 'info' "$isoFilePath"
Write-Log -msg "ISO Path: $isoFilePath"

# Mounting ISO File
$mountResult = Mount-DiskImage -ImagePath "$isoFilePath" -PassThru
if ($mountResult) {
    $sourceDriveLetter = ($mountResult | Get-Volume).DriveLetter
    if ($sourceDriveLetter) {
        Write-Log -msg "Mounted ISO file to drive: $sourceDriveLetter`:"
    }
}
else {
    Write-Status 'fail' "Failed to mount ISO file." -Color Red
    Write-Log -msg "Failed to mount the ISO file."
    Pause
    Exit
}

$sourceDrive = "${sourceDriveLetter}:\"                             # Source Drive of ISO
$destinationPath = "$env:SystemDrive\WIDTemp\winlite"               # Destination Path
$installMountDir = "$env:SystemDrive\WIDTemp\mountdir\installWIM"   # Mount Directory

# Clean previous mounts and temp directory to avoid stale file pollution
Invoke-DismFailsafe { Clear-WindowsCorruptMountPoint } { & dism.exe /Cleanup-Mountpoints }
if (Test-Path $destinationPath) {
    Write-Status 'info' "Cleaning previous temp files..." -Color DarkGray
    Write-Log -msg "Cleaning existing destination directory: $destinationPath"
    Remove-Item -Path $destinationPath -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
}
if (Test-Path $installMountDir) {
    Remove-Item -Path $installMountDir -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
}

# Copy Files
Write-Status 'info' "Copying $sourceDrive -> $destinationPath" -Color DarkGray
Write-Log -msg "Copying files from $sourceDrive to $destinationPath"
try {
    if (-not (Test-Path $destinationPath)) { New-Item -ItemType Directory -Path $destinationPath -Force -EA Stop | Out-Null }
    Write-Log -msg "Starting file copy operation..."

    # Using Robocopy to copy files
    $robocopyOutput = & robocopy.exe $sourceDrive $destinationPath /E /PURGE /COPY:DAT /R:3 /W:5 /MT:8 /NFL /NDL /NP 2>&1
    $robocopyExitCode = $LASTEXITCODE
    $robocopyOutput | Write-Log
    if ($robocopyExitCode -le 7) {
        Write-Status 'ok' "ISO files copied" -Color Green
        Write-Log -msg "Copy completed (Exit: $robocopyExitCode)"
        Write-Log -msg "Removing read-only attributes..."
        Get-ChildItem -Path $destinationPath -Recurse | ForEach-Object { $_.Attributes = $_.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly) } | Out-Null
    }
    else { throw "Robocopy failed: $robocopyExitCode" }
} catch { Write-Log -msg "Copy failed: $($_.Exception.Message)"; throw }

try { Dismount-DiskImage -ImagePath $isoFilePath -EA Stop | Out-Null}
catch { Write-Log -msg "Dismount failed: $($_.Exception.Message)" }

# Check files availability
$installWimPath = Join-Path $destinationPath "sources\install.wim"
$installEsdPath = Join-Path $destinationPath "sources\install.esd"
New-Item -ItemType Directory -Path $installMountDir 2>&1 | Write-Log

# Handling install.wim and install.esd
if (-not (Test-Path $installWimPath)) {
    Write-Status 'info' "install.wim not found; checking for install.esd..." -Color DarkGray
    if (Test-Path $installEsdPath) {
        Write-Status 'step' "Select edition (install.esd)" -Color White
        Write-Log -msg "install.esd found. Converting..."
        try {
            # Get image info from install.esd
            $esdInfo = Get-ImageIndex -ImagePath $installEsdPath
            if (-not $esdInfo) {
                Write-Status 'fail' "Could not read image info from install.esd" -Color Red
                Remove-TempFiles
                Pause
                Exit
            }
            # Print image details from install.esd
            foreach ($image in $esdInfo) {
                Write-Host ("    {0,2}. {1}" -f $image.Index, $image.ImageName)
            }
            # If winEdition is specified, find the index; else prompt user
            if ($winEdition) {
                $matchedImage = $esdInfo | Where-Object { $_.ImageName -ieq $winEdition }
                if ($matchedImage) { $sourceIndex = $matchedImage.Index }
                else { $sourceIndex = 1 }
            }
            else {
                Write-Host ""
                Write-Status '?' "Enter the index to convert and mount: " -NoNewline
                $sourceIndex = Read-Host
            }
            # Check if the index is valid, print selected "ImageIndex - ImageName"
            $selectedImage = $esdInfo | Where-Object { $_.Index -eq [int]$sourceIndex }
            if ($selectedImage) {
                Write-Status 'info' "Converting and mounting #$sourceIndex $($selectedImage.ImageName)..." -Color DarkGray
                Write-Log -msg "Converting and Mounting image: $sourceIndex. $($selectedImage.ImageName)"
            }

            # Convert ESD to WIM
            $script:esdExportExit = 0
            Invoke-DismFailsafe {
                Export-WindowsImage -SourceImagePath $installEsdPath -SourceIndex $sourceIndex -DestinationImagePath $installWimPath -CompressionType Maximum -CheckIntegrity -ErrorAction Stop
            } {
                & dism.exe /Export-Image "/SourceImageFile:$installEsdPath" "/SourceIndex:$sourceIndex" "/DestinationImageFile:$installWimPath" /Compress:max /CheckIntegrity
                $script:esdExportExit = $LASTEXITCODE
            }
            if ($script:esdExportExit -ne 0 -or -not (Test-Path -Path $installWimPath -PathType Leaf) -or -not (Get-ImageIndex -ImagePath $installWimPath)) {
                throw "ESD to WIM export failed (exit $script:esdExportExit); preserving $installEsdPath"
            }
            # Remove the ESD file only after conversion is verified
            Remove-Item $installEsdPath -Force
            # Mount the converted WIM with SourceIndex 1
            Invoke-DismFailsafe { Mount-WindowsImage -ImagePath $installWimPath -Index 1 -Path $installMountDir -ErrorAction Stop } { & dism.exe /mount-image "/imagefile:$installWimPath" /index:1 "/mountdir:$installMountDir" }
            $sourceIndex = 1  # After conversion, the new WIM will have only one image
        }
        catch {
            Write-Status 'fail' "Failed to convert or mount ESD: $_" -Color Red
            Write-Log -msg "Failed to mount image: $_"
            Pause
            Exit
        }
    }
    else {
        Write-Status 'fail' "Neither install.wim nor install.esd found." -Color Red
        Write-Log -msg "Neither install.wim nor install.esd found"
        Pause
        Exit
    }
}
else {
    Write-Status 'step' "Select edition (install.wim)" -Color White
    Write-Log -msg "Getting image info"
    try {
        # Get image info from install.wim
        $wimInfo = Get-ImageIndex -ImagePath $installWimPath
        if (-not $wimInfo) {
            Write-Status 'fail' "Could not read image info from install.wim" -Color Red
            Remove-TempFiles
            Pause
            Exit
        }
        # Print image details from install.wim
        foreach ($image in $wimInfo) {
            Write-Host ("    {0,2}. {1}" -f $image.Index, $image.ImageName)
        }
        # If winEdition is specified, find the index; else prompt user
        if ($winEdition) {
            $matchedImage = $wimInfo | Where-Object { $_.ImageName -ieq $winEdition }
            if ($matchedImage) { $sourceIndex = $matchedImage.Index }
            else { $sourceIndex = 1 }
        }
        else {
            Write-Host ""
            Write-Status '?' "Enter the index to mount: " -NoNewline
            $sourceIndex = Read-Host
        }
        # Check if the index is valid, print selected "ImageIndex - ImageName"
        $selectedImage = $wimInfo | Where-Object { $_.Index -eq [int]$sourceIndex }
        if ($selectedImage) {
            Write-Status 'info' "Mounting #$sourceIndex $($selectedImage.ImageName)..." -Color DarkGray
            Write-Log -msg "Mounting image: $sourceIndex. $($selectedImage.ImageName)"
        }

        Invoke-DismFailsafe {Mount-WindowsImage -ImagePath $installWimPath -Index $sourceIndex -Path $installMountDir} {dism /mount-image /imagefile:$installWimPath /index:$sourceIndex /mountdir:$installMountDir}
    }
    catch {
        Write-Status 'fail' "Failed to mount image: $_" -Color Red
        Write-Log -msg "Failed to mount image: $_"
        Pause
        Exit
    }
}

# Check if wim-mount was successful
if (-not (Test-Path "$installMountDir\Windows")) {
    Write-Status 'fail' "Image mount verification failed." -Color Red
    Write-Log -msg "Mounted image not found. Exiting"
    Remove-TempFiles
    Pause
    Exit
}

# Resolve Image Info
$WimDetails = Get-WimDetails -ImagePath $installWimPath -ImageIndex ([int]$sourceIndex) -MountPath $installMountDir
if (-not $WimDetails -or -not $WimDetails.BuildNumber -or -not $WimDetails.Language) {
    Write-Status 'fail' "Could not read build/language from mounted image." -Color Red
    Remove-TempFiles
    Pause
    Exit
}
$langCode = $WimDetails.Language; Write-Log -msg "Detected Language: $langCode"
$buildNumber = [int]$WimDetails.BuildNumber; Write-Log -msg "Detected Build Number: $buildNumber"
Write-Status 'ok' "Mounted build $buildNumber ($langCode)" -Color Green

Write-Host
$DoAppxRemove = Get-ParameterValue -ParameterValue $AppxRemove -DefaultValue $true -Question "Remove unnecessary packages?" -Description "Recommended: Removes bloatware apps"
$DoCapabilitiesRemove = Get-ParameterValue -ParameterValue $CapabilitiesRemove -DefaultValue $true -Question "Remove unnecessary features?" -Description "Recommended: Removes optional Windows features"
$DoOnedriveRemove = Get-ParameterValue -ParameterValue $OnedriveRemove -DefaultValue $true -Question "Remove OneDrive?" -Description "Optional: Completely removes OneDrive"
$DoEDGERemove = Get-ParameterValue -ParameterValue $EDGERemove -DefaultValue $true -Question "Remove Microsoft Edge?" -Description "Optional: Removes Edge components (Breaks Widgets)"
$DoAIRemove = Get-ParameterValue -ParameterValue $AIRemove -DefaultValue $true -Question "Remove AI Components?" -Description "Optional: Removes everything related to AI"
$DoTPMBypass = Get-ParameterValue -ParameterValue $TPMBypass -DefaultValue $false -Question "Bypass TPM check?" -Description "Only if needed for older hardware"
$DoUserFoldersEnable = Get-ParameterValue -ParameterValue $UserFoldersEnable -DefaultValue $true -Question "Enable user folders?" -Description "Recommended: Enables Desktop, Documents, etc."
$DoDriverIntegrate = Get-ParameterValue -ParameterValue $DriverIntegrate -DefaultValue $false -Question "Integrate Intel RST/VMD drivers?" -Description "Optional: Helps with Intel VMD storage controllers"
$DoESDConvert = Get-ParameterValue -ParameterValue $ESDConvert -DefaultValue $false -Question "Compress the ISO?" -Description "Recommended but slow: Reduces ISO file size"
$DoUseOscdimg = Get-ParameterValue -ParameterValue $useOscdimg -DefaultValue $true -Question "Use Oscdimg for ISO creation?" -Description "Recommended: Oscdimg is more reliable"

# Start boot.wim Index 2 servicing in parallel with install.wim servicing (separate WIM, mountdir, scratchdir, LogPath, x* hives)
$script:bootJob = $null
$bootWimPath = Join-Path $destinationPath "sources\boot.wim"
$hasBootIndex2 = (Test-Path -Path $bootWimPath -PathType Leaf) -and [bool](@(Get-ImageIndex -ImagePath $bootWimPath) | Where-Object { $_ -and $_.Index -eq 2 })
$bootBuild = 0
if ($hasBootIndex2) {
    if ($useDISM -ine "yes") {
        try { $bootBuild = [int](Get-WindowsImage -ImagePath $bootWimPath -Index 2 -ErrorAction Stop).Build }
        catch { Write-Log -msg "Get-WindowsImage boot.wim build lookup failed: $_" }
    }
    if ($bootBuild -le 0) {
        $bootInfo = & dism.exe /get-wiminfo "/wimfile:$bootWimPath" /index:2 /english 2>&1 | Out-String
        if ($LASTEXITCODE -eq 0 -and $bootInfo -match '(?m)^\s*Version\s*:\s*\d+\.\d+\.(\d+)(?:\.\d+)?\s*$') {
            $bootBuild = [int]$matches[1]
        }
    }
    Write-Log -msg "boot.wim index 2 detected build: $bootBuild"
}

$needClassicSetup = $hasBootIndex2 -and ($bootBuild -ge 26040)
if ($hasBootIndex2 -and ($DoTPMBypass -or $needClassicSetup)) {
    $bootMountDir = "$env:SystemDrive\WIDTemp\mountdir\bootWIM"
    $bootScratchDir = "$env:SystemDrive\WIDTemp\boot_scratch"
    $bootDismLog = "$env:SystemDrive\WIDTemp\boot_dism.log"
    Write-Status 'info' "Starting boot.wim servicing in background..." -Color DarkGray
    Write-Log -msg "Starting parallel boot.wim job (TPMBypass=$DoTPMBypass, ClassicSetup=$needClassicSetup, Build=$bootBuild)"
    $script:bootJob = Start-Job -ArgumentList $bootWimPath, $bootMountDir, $bootScratchDir, $bootDismLog, $DoTPMBypass, $needClassicSetup, $bootBuild, $useDISM -ScriptBlock {
        param($wimPath, $mountDir, $scratchDir, $dismLog, $doTpm, $doClassic, $bBuild, $forceDism)
        $logs = New-Object 'System.Collections.Generic.List[string]'
        $bootSysHive = Join-Path $mountDir "Windows\System32\config\SYSTEM"
        $bootMounted = $false
        $bootCommitted = $false
        $bootErr = ""
        $bootStatus = if ($doTpm -and $doClassic) { "TPM Bypass & Classic Setup configured" } elseif ($doTpm) { "TPM Bypass Successful" } else { "Classic Setup configured" }
        $loadedHives = New-Object 'System.Collections.Generic.List[string]'
        try {
            $ProgressPreference = 'SilentlyContinue'
            New-Item -ItemType Directory -Path $mountDir -Force | Out-Null
            New-Item -ItemType Directory -Path $scratchDir -Force | Out-Null
            $dismLogArgs = @("/LogPath:$dismLog", "/ScratchDir:$scratchDir")
            $psLogParams = @{ LogPath = $dismLog; ScratchDirectory = $scratchDir; ErrorAction = 'Stop' }
            $mountDismArgs = @("/mount-image", "/imagefile:$wimPath", "/index:2", "/mountdir:$mountDir") + $dismLogArgs
            if ($forceDism -ieq "yes") {
                [void]$logs.Add((& dism.exe @mountDismArgs 2>&1 | Out-String).Trim())
            } else {
                try { [void]$logs.Add((Mount-WindowsImage -ImagePath $wimPath -Index 2 -Path $mountDir @psLogParams 2>&1 | Out-String).Trim()) }
                catch { [void]$logs.Add((& dism.exe @mountDismArgs 2>&1 | Out-String).Trim()) }
            }
            if (-not (Test-Path -Path $bootSysHive -PathType Leaf)) { throw "Failed to mount boot.wim index 2" }
            $bootMounted = $true

            $hiveMap = @(@{ Name = 'HKLM\xSYSTEM'; Path = $bootSysHive })
            if ($doTpm) {
                $hiveMap += @(
                    @{ Name = 'HKLM\xDEFAULT'; Path = (Join-Path $mountDir "Windows\System32\config\default") },
                    @{ Name = 'HKLM\xNTUSER'; Path = (Join-Path $mountDir "Users\Default\ntuser.dat") },
                    @{ Name = 'HKLM\xSOFTWARE'; Path = (Join-Path $mountDir "Windows\System32\config\SOFTWARE") }
                )
            }
            foreach ($hive in $hiveMap) {
                [void]$logs.Add((& reg.exe load $hive.Name $hive.Path 2>&1 | Out-String).Trim())
                if ($LASTEXITCODE -ne 0) { throw "Failed to load $($hive.Name) (exit $LASTEXITCODE)" }
                $null = $loadedHives.Add($hive.Name)
            }

            if ($doTpm) {
                $tpmCmds = @(
                    @("add", "HKLM\xSYSTEM\Setup\LabConfig", "/v", "BypassTPMCheck", "/t", "REG_DWORD", "/d", "1", "/f"),
                    @("add", "HKLM\xSYSTEM\Setup\LabConfig", "/v", "BypassSecureBootCheck", "/t", "REG_DWORD", "/d", "1", "/f"),
                    @("add", "HKLM\xSYSTEM\Setup\LabConfig", "/v", "BypassStorageCheck", "/t", "REG_DWORD", "/d", "1", "/f"),
                    @("add", "HKLM\xSYSTEM\Setup\LabConfig", "/v", "BypassCPUCheck", "/t", "REG_DWORD", "/d", "1", "/f"),
                    @("add", "HKLM\xSYSTEM\Setup\LabConfig", "/v", "BypassRAMCheck", "/t", "REG_DWORD", "/d", "1", "/f"),
                    @("add", "HKLM\xSYSTEM\Setup\LabConfig", "/v", "BypassDiskCheck", "/t", "REG_DWORD", "/d", "1", "/f"),
                    @("add", "HKLM\xSYSTEM\Setup\MoSetup", "/v", "AllowUpgradesWithUnsupportedTPMOrCPU", "/t", "REG_DWORD", "/d", "1", "/f"),
                    @("add", "HKLM\xDEFAULT\Control Panel\UnsupportedHardwareNotificationCache", "/v", "SV1", "/t", "REG_DWORD", "/d", "0", "/f"),
                    @("add", "HKLM\xDEFAULT\Control Panel\UnsupportedHardwareNotificationCache", "/v", "SV2", "/t", "REG_DWORD", "/d", "0", "/f"),
                    @("add", "HKLM\xSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System", "/v", "HideUnsupportedHardwareNotifications", "/t", "REG_DWORD", "/d", "1", "/f"),
                    @("add", "HKLM\xSOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\HwReqChk", "/v", "HwReqChkVars", "/t", "REG_MULTI_SZ", "/d", "SQ_SecureBootCapable=TRUE\0SQ_SecureBootEnabled=TRUE\0SQ_TpmVersion=2\0SQ_RamMB=8192", "/f"),
                    @("add", "HKLM\xNTUSER\Software\Microsoft\PCHC", "/v", "UpgradeEligibility", "/t", "REG_DWORD", "/d", "1", "/f")
                )
                foreach ($cmd in $tpmCmds) {
                    [void]$logs.Add((& reg.exe @cmd 2>&1 | Out-String).Trim())
                }
            }

            if ($doClassic -and (Test-Path -Path (Join-Path $mountDir "sources\setup.exe") -PathType Leaf)) {
                [void]$logs.Add((& reg.exe add "HKLM\xSYSTEM\Setup" /v "CmdLine" /t REG_SZ /d "X:\sources\setup.exe" /f 2>&1 | Out-String).Trim())
                [void]$logs.Add("Configured classic Setup (CmdLine=X:\sources\setup.exe) for boot.wim build $bBuild")
            }

            [GC]::Collect()
            [GC]::WaitForPendingFinalizers()
            while ($loadedHives.Count -gt 0) {
                $hiveName = $loadedHives[$loadedHives.Count - 1]
                [void]$logs.Add((& reg.exe unload $hiveName 2>&1 | Out-String).Trim())
                if ($LASTEXITCODE -ne 0) { throw "Failed to unload $hiveName (exit $LASTEXITCODE)" }
                $loadedHives.RemoveAt($loadedHives.Count - 1)
            }

            $commitDismArgs = @("/unmount-image", "/mountdir:$mountDir", "/commit") + $dismLogArgs
            if ($forceDism -ieq "yes") {
                [void]$logs.Add((& dism.exe @commitDismArgs 2>&1 | Out-String).Trim())
            } else {
                try { [void]$logs.Add((Dismount-WindowsImage -Path $mountDir -Save @psLogParams 2>&1 | Out-String).Trim()) }
                catch { [void]$logs.Add((& dism.exe @commitDismArgs 2>&1 | Out-String).Trim()) }
            }
            if (Test-Path -Path $bootSysHive -PathType Leaf) { throw "boot.wim commit did not dismount $mountDir" }
            $bootCommitted = $true
        }
        catch {
            $bootErr = "$_"
            [void]$logs.Add("boot.wim job error: $_")
        }
        finally {
            if ($loadedHives.Count -gt 0) {
                [GC]::Collect()
                [GC]::WaitForPendingFinalizers()
                while ($loadedHives.Count -gt 0) {
                    [void]$logs.Add((& reg.exe unload $loadedHives[$loadedHives.Count - 1] 2>&1 | Out-String).Trim())
                    $loadedHives.RemoveAt($loadedHives.Count - 1)
                }
            }
            if ($bootMounted -and -not $bootCommitted) {
                $discardDismArgs = @("/unmount-image", "/mountdir:$mountDir", "/discard") + $dismLogArgs
                if ($forceDism -ieq "yes") {
                    [void]$logs.Add((& dism.exe @discardDismArgs 2>&1 | Out-String).Trim())
                } else {
                    try { [void]$logs.Add((Dismount-WindowsImage -Path $mountDir -Discard @psLogParams 2>&1 | Out-String).Trim()) }
                    catch { [void]$logs.Add((& dism.exe @discardDismArgs 2>&1 | Out-String).Trim()) }
                }
            }
            if (-not (Test-Path -Path $bootSysHive -PathType Leaf)) {
                Remove-Item -Path $mountDir -Recurse -Force -ErrorAction SilentlyContinue | Out-Null
            }
            Remove-Item -Path $scratchDir -Recurse -Force -ErrorAction SilentlyContinue | Out-Null
        }
        [PSCustomObject]@{ Ok = $bootCommitted; Status = $bootStatus; Logs = @($logs | Where-Object { $_ }); Error = $bootErr; DismLog = $dismLog }
    }
}

# Comment out the package don't wanna remove
$appxPatternsToRemove = @(
    "Microsoft.Microsoft3DViewer*",             # 3DViewer
    "Microsoft.WindowsAlarms*",                 # Alarms
    "Microsoft.BingNews*",                      # Bing News
    "Microsoft.BingSearch*",                    # Bing Search
    "Microsoft.BingWeather*",                   # Bing Weather (Removing Breaks Widgets)
    "Windows.CBSPreview*",                      # CBS Preview
    "Clipchamp.Clipchamp*",                     # Clipchamp
    "Microsoft.549981C3F5F10*",                 # Cortana
    "MicrosoftWindows.CrossDevice*",            # CrossDevice
    "Microsoft.Windows.DevHome*",               # DevHome
    "MicrosoftCorporationII.MicrosoftFamily*",  # Family
    "Microsoft.WindowsFeedbackHub*",            # FeedbackHub
    "Microsoft.GetHelp*",                       # GetHelp
    "Microsoft.Getstarted*",                    # GetStarted
    "Microsoft.WindowsCommunicationsapps*",     # Mail
    "Microsoft.WindowsMaps*",                   # Maps
    "Microsoft.MixedReality.Portal*",           # MixedReality
    "Microsoft.ZuneMusic*",                     # Music
    "Microsoft.MicrosoftOfficeHub*",            # OfficeHub
    "Microsoft.Office.OneNote*",                # OneNote
    "Microsoft.OutlookForWindows*",             # Outlook
    "Microsoft.MSPaint*",                       # Paint3D(Windows10)
    "Microsoft.People*",                        # People
    "Microsoft.Windows.PeopleExperienceHost*",  # PeopleExperienceHost
    "Microsoft.YourPhone*",                     # Phone
    "Microsoft.PowerAutomateDesktop*",          # PowerAutomate
    "MicrosoftCorporationII.QuickAssist*",      # QuickAssist
    "Microsoft.SkypeApp*",                      # Skype
    "Microsoft.MicrosoftStickyNotes*",          # Sticky Notes
    "Microsoft.MicrosoftSolitaireCollection*",  # SolitaireCollection
    # "Microsoft.WindowsSoundRecorder*",          # SoundRecorder
    "MicrosoftTeams*",                          # Teams_old
    "MSTeams*",                                 # Teams
    "Microsoft.Windows.Teams*",                 # Teams
    "Microsoft.Todos*",                         # Todos
    "Microsoft.ZuneVideo*",                     # Video
    "Microsoft.Wallet*",                        # Wallet
    "Microsoft.GamingApp*",                     # Xbox
    "Microsoft.XboxApp*",                       # Xbox(Win10)
    "Microsoft.XboxGameOverlay*",               # XboxGameOverlay
    "Microsoft.XboxGamingOverlay*",             # XboxGamingOverlay
    # "Microsoft.XboxIdentityProvider*",          # Xbox Identity Provider (Removing Breaks some Xbox Games)
    "Microsoft.XboxSpeechToTextOverlay*",       # XboxSpeechToTextOverlay
    "Microsoft.Xbox.TCUI*"                      # XboxTitleCallableUI
    # "Microsoft.SecHealthUI*"                    # Windows Security (Caution)
)

$capabilitiesToRemove = @(
    "Browser.InternetExplorer*",
    "Internet-Explorer*",
    "App.StepsRecorder*",
    "Language.Handwriting~~~$langCode*",
    "Language.OCR~~~$langCode*",
    "Language.Speech~~~$langCode*",
    "Language.TextToSpeech~~~$langCode*",
    "Microsoft.Windows.WordPad*",
    "MathRecognizer*",
    "Microsoft.Windows.PowerShell.ISE*",
    # "Hello.Face*",                                # Removing Breaks Windows-Hello
    "Media.WindowsMediaPlayer*"
)

$windowsPackagesToRemove = @(
    "Microsoft-Windows-InternetExplorer-Optional-Package*",
    "Microsoft-Windows-LanguageFeatures-Handwriting-$langCode-Package*",
    "Microsoft-Windows-LanguageFeatures-OCR-$langCode-Package*",
    "Microsoft-Windows-LanguageFeatures-Speech-$langCode-Package*",
    "Microsoft-Windows-LanguageFeatures-TextToSpeech-$langCode-Package*",
    "Microsoft-Windows-Wallpaper-Content-Extended-FoD-Package*",
    "Microsoft-Windows-WordPad-FoD-Package*",
    "Microsoft-Windows-MediaPlayer-Package*",
    "Microsoft-Windows-TabletPCMath-Package*",
    # "Microsoft-Windows-Hello-Face-Package",       # Removing Breaks Windows-Hello
    "Microsoft-Windows-StepsRecorder-Package*"
)

function Get-ImageInventory {
    param(
        [Parameter(Mandatory = $true)][string]$MountPath,
        [Parameter(Mandatory = $true)][ValidateSet('AppX', 'Capability', 'WindowsPackage')][string]$PackageType
    )
    if ($useDISM -ine "yes") {
        try {
            switch ($PackageType) {
                'AppX' { return @(Get-ProvisionedAppxPackage -Path $MountPath -ErrorAction Stop | ForEach-Object { [string]$_.PackageName } | Where-Object { $_ }) }
                'Capability' { return @(Get-WindowsCapability -Path $MountPath -ErrorAction Stop | Where-Object { $_.State -ne 'NotPresent' } | ForEach-Object { [string]$_.Name } | Where-Object { $_ }) }
                'WindowsPackage' { return @(Get-WindowsPackage -Path $MountPath -ErrorAction Stop | ForEach-Object { [string]$_.PackageName } | Where-Object { $_ }) }
            }
        }
        catch {
            Write-Log -msg "Get-$PackageType failed, falling back to dism.exe: $_"
        }
    }

    $results = New-Object 'System.Collections.Generic.List[string]'
    if ($PackageType -eq 'Capability') {
        $output = @(& dism.exe "/image:$MountPath" /Get-Capabilities /english 2>$null)
        $pendingName = $null
        foreach ($line in $output) {
            if ($line -match '^\s*Capability Identity\s*:\s*(.+)$') { $pendingName = $matches[1].Trim() }
            elseif ($pendingName -and $line -match '^\s*State\s*:\s*(.+)$') {
                if ($matches[1].Trim() -notmatch '^Not\s*Present$') { [void]$results.Add($pendingName) }
                $pendingName = $null
            }
        }
        if ($pendingName) { [void]$results.Add($pendingName) }
    }
    else {
        $dismVerb = if ($PackageType -eq 'AppX') { '/Get-ProvisionedAppxPackages' } else { '/Get-Packages' }
        $namePattern = if ($PackageType -eq 'AppX') { '^\s*PackageName\s*:\s*(.+)$' } else { '^\s*Package Identity\s*:\s*(.+)$' }
        foreach ($line in @(& dism.exe "/image:$MountPath" $dismVerb /english 2>$null)) {
            if ($line -match $namePattern) { [void]$results.Add($matches[1].Trim()) }
        }
    }
    return $results.ToArray()
}

function Invoke-DismBatchRemove {
    param(
        [Parameter(Mandatory = $true)][string]$MountPath,
        [Parameter(Mandatory = $true)][ValidateSet('Capability', 'WindowsPackage')][string]$PackageType,
        [Parameter(Mandatory = $true)][string[]]$Names
    )
    $results = New-Object 'System.Collections.Hashtable' ([System.StringComparer]::OrdinalIgnoreCase)
    if (-not $Names -or $Names.Count -eq 0) { return $results }
    $isCapability = ($PackageType -eq 'Capability')
    $removeVerb = if ($isCapability) { '/Remove-Capability' } else { '/Remove-Package' }
    $nameFlag = if ($isCapability) { '/CapabilityName:' } else { '/PackageName:' }

    # Process up to 20 items per DISM call (stays well under Windows' 32 KB command-line limit)
    for ($start = 0; $start -lt $Names.Count; $start += 20) {
        $end = [Math]::Min($start + 19, $Names.Count - 1)
        $batch = @($Names[$start..$end])
        $batchSucceeded = $false

        if ($batch.Count -gt 1) {
            $dismArgs = @("/image:$MountPath", $removeVerb) + @($batch | ForEach-Object { "$nameFlag$_" })
            if (-not $isCapability) { $dismArgs += '/NoRestart' }
            $dismArgs += '/english'
            $progressLabel = "$PackageType ($($batch.Count) items)"
            $maxLabelLen = $progressLabel.Length
            $lastPct = -1
            $printedProgress = $false
            if (-not $script:uiInteractive) { Write-Status '..' "Removing $progressLabel..." -Color DarkGray }
            & dism.exe @dismArgs 2>&1 | ForEach-Object {
                $line = "$_"
                if ($script:uiInteractive) {
                    if ($line -match 'Processing\s+(\d+)\s+of\s+(\d+)') {
                        $progressLabel = "$PackageType [$($matches[1])/$($matches[2])]"
                        if ($progressLabel.Length -gt $maxLabelLen) { $maxLabelLen = $progressLabel.Length }
                        $lastPct = -1
                    }
                    elseif ($line -match '(\d+(?:\.\d+)?)%') {
                        $pct = [Math]::Min(100, [int][Math]::Floor([double]$matches[1]))
                        if ($pct -ne $lastPct) {
                            $lastPct = $pct
                            $printedProgress = $true
                            $filled = [int][Math]::Round(($pct / 100) * 16)
                            $bar = ([string]$script:barFull * $filled) + ([string]$script:barEmpty * (16 - $filled))
                            Write-Host ("`r  {0}  {1}  {2}  {3,3}%   " -f [char]0x00BB, $progressLabel, $bar, $pct) -ForegroundColor Cyan -NoNewline
                        }
                    }
                }
                $line | Write-Log
            }
            if ($script:uiInteractive -and $printedProgress) { Write-Host ("`r" + (' ' * ($maxLabelLen + 34)) + "`r") -NoNewline }
            if ($LASTEXITCODE -eq 0 -or $LASTEXITCODE -eq 3010) {
                $batchSucceeded = $true
                foreach ($itemName in $batch) { $results[$itemName] = $true }
            }
            else {
                Write-Log -msg "Batch $removeVerb failed (exit $LASTEXITCODE); falling back per item for $($batch.Count) item(s)"
            }
        }

        if (-not $batchSucceeded) {
            foreach ($itemName in $batch) {
                $script:pkgRemoveExit = 0
                try {
                    if ($isCapability) {
                        Invoke-DismFailsafe { Remove-WindowsCapability -Path $MountPath -Name $itemName -ErrorAction Stop } { & dism.exe "/image:$MountPath" /Remove-Capability "/CapabilityName:$itemName" /english; $script:pkgRemoveExit = $LASTEXITCODE }
                    }
                    else {
                        Invoke-DismFailsafe { Remove-WindowsPackage -Path $MountPath -PackageName $itemName -NoRestart -ErrorAction Stop } { & dism.exe "/image:$MountPath" /Remove-Package "/PackageName:$itemName" /NoRestart /english; $script:pkgRemoveExit = $LASTEXITCODE }
                    }
                    $removed = ($script:pkgRemoveExit -eq 0 -or $script:pkgRemoveExit -eq 3010)
                    $results[$itemName] = $removed
                    if (-not $removed) { Write-Log -msg "Removing $PackageType $itemName failed (exit $script:pkgRemoveExit)" }
                }
                catch {
                    $results[$itemName] = $false
                    Write-Log -msg "Removing $PackageType $itemName failed: $_"
                }
            }
        }
    }
    return $results
}

function Remove-Packages {
    param( [string[]]$Patterns, [string]$SectionTitle, [string]$PackageType, [string]$MountPath, [int]$StartIndex = 1, [int]$TotalCount, [int]$StatusColumn )

    if ($SectionTitle) { Write-Status 'step' $SectionTitle.TrimEnd(':') -Color White; Write-Log -msg $SectionTitle }

    $inventory = @()
    try {
        $inventory = @(Get-ImageInventory -MountPath $MountPath -PackageType $PackageType)
    }
    catch {
        Write-Log -msg "Failed to enumerate $PackageType list: $_"
    }

    # Match all patterns once against cached inventory and deduplicate exact names
    $seenNames = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $uniqueMatches = New-Object 'System.Collections.Generic.List[string]'
    $matchesByPattern = @()
    foreach ($pattern in $Patterns) {
        $patternItems = New-Object 'System.Collections.Generic.List[string]'
        foreach ($itemName in @($inventory | Where-Object { $_ -like $pattern })) {
            if ($seenNames.Add($itemName)) {
                [void]$uniqueMatches.Add($itemName)
                [void]$patternItems.Add($itemName)
            }
        }
        $matchesByPattern += ,$patternItems.ToArray()
    }

    $results = New-Object 'System.Collections.Hashtable' ([System.StringComparer]::OrdinalIgnoreCase)
    if ($uniqueMatches.Count -gt 0) {
        if ($PackageType -eq 'AppX') {
            $idx = 0
            $total = $uniqueMatches.Count
            if (-not $script:uiInteractive) { Write-Status '..' "Removing $total AppX item(s)..." -Color DarkGray }
            foreach ($appName in $uniqueMatches) {
                $idx++
                if ($script:uiInteractive) {
                    $filled = [int][Math]::Round(($idx / $total) * 16)
                    $bar = ([string]$script:barFull * $filled) + ([string]$script:barEmpty * (16 - $filled))
                    $shortName = ($appName -split '_')[0]
                    if ($shortName.Length -gt 32) { $shortName = $shortName.Substring(0, 29) + '...' }
                    Write-Host ("`r  {0}  AppX  {1}  [{2}/{3}] {4,-32}" -f [char]0x00BB, $bar, $idx, $total, $shortName) -ForegroundColor Cyan -NoNewline
                }
                $script:pkgRemoveExit = 0
                try {
                    Invoke-DismFailsafe { Remove-ProvisionedAppxPackage -Path $MountPath -PackageName $appName -ErrorAction Stop } { & dism.exe "/image:$MountPath" /Remove-ProvisionedAppxPackage "/PackageName:$appName" /english; $script:pkgRemoveExit = $LASTEXITCODE }
                    $removed = ($script:pkgRemoveExit -eq 0 -or $script:pkgRemoveExit -eq 3010)
                    $results[$appName] = $removed
                    if (-not $removed) { Write-Log -msg "Removing AppX package $appName failed (exit $script:pkgRemoveExit)" }
                }
                catch {
                    $results[$appName] = $false
                    Write-Log -msg "Removing AppX package $appName failed: $_"
                }
            }
            if ($script:uiInteractive) { Write-Host ("`r" + (' ' * 76) + "`r") -NoNewline }
        }
        else {
            Write-Log -msg "Batch removing $($uniqueMatches.Count) $PackageType item(s)"
            $results = Invoke-DismBatchRemove -MountPath $MountPath -PackageType $PackageType -Names $uniqueMatches.ToArray()
        }
    }

    for ($i = 0; $i -lt $Patterns.Count; $i++) {
        $displayName = $Patterns[$i].TrimEnd('*')
        $removedCount = 0
        $failedCount = 0
        foreach ($itemName in @($matchesByPattern[$i])) {
            if ($results[$itemName]) { $removedCount++ } else { $failedCount++ }
        }
        if ($removedCount -gt 0) { Write-Status 'ok' $displayName -Color Gray }
        elseif ($failedCount -gt 0) { Write-Status 'fail' "$displayName  (failed)" -Color Red }
        else { Write-Status 'skip' $displayName -Color DarkGray }
    }
}

$allPatterns = $appxPatternsToRemove + $capabilitiesToRemove + $windowsPackagesToRemove
$maxLength = ($allPatterns | ForEach-Object { $_.TrimEnd('*').Length } | Measure-Object -Maximum).Maximum
$statusColumn = $maxLength + 18

# Remove AppX Packages
if ($DoAppxRemove) {
    Remove-Packages -Patterns $appxPatternsToRemove -SectionTitle "Removing provisioned Packages:" -PackageType "AppX" -MountPath $installMountDir -TotalCount $appxPatternsToRemove.Count -StatusColumn $statusColumn
} else {
    Write-Log -msg "Skipped Package Removal"
}

# Remove Capabilities and Windows Packages
if ($DoCapabilitiesRemove) {
    $capabilitiesAndPackagesTotal = $capabilitiesToRemove.Count + $windowsPackagesToRemove.Count
    Remove-Packages -Patterns $capabilitiesToRemove -SectionTitle "Removing Unnecessary Windows Features:" -PackageType "Capability" -MountPath $installMountDir -TotalCount $capabilitiesAndPackagesTotal -StatusColumn $statusColumn
    Remove-Packages -Patterns $windowsPackagesToRemove -SectionTitle "" -PackageType "WindowsPackage" -MountPath $installMountDir -StartIndex ($capabilitiesToRemove.Count + 1) -TotalCount $capabilitiesAndPackagesTotal -StatusColumn $statusColumn
} else {
    Write-Log -msg "Skipped Features Removal"
}

# # Remove Recall (Have conflict with Explorer)
# Write-Host "`nRemoving Recall..."
# Write-Log -msg "Removing Recall"
# dism /image:$installMountDir /Disable-Feature /FeatureName:'Recall' /Remove 2>&1 | Write-Log
# Write-Host "Done"

# # Remove OutlookPWA
# Write-Host "`nRemoving Outlook..." -ForegroundColor Cyan
# Write-Log -msg "Removing OutlookPWA"
# Get-ChildItem "$installMountDir\Windows\WinSxS\amd64_microsoft-windows-outlookpwa*" -Directory | ForEach-Object { Set-OwnAndRemove -Path $_.FullName } 2>&1 | Write-Log
# Write-Host "Done" -ForegroundColor Green

# Setting Permissions
function Enable-Privilege {
    param([ValidateSet('SeAssignPrimaryTokenPrivilege', 'SeAuditPrivilege', 'SeBackupPrivilege', 'SeChangeNotifyPrivilege', 'SeCreateGlobalPrivilege', 'SeCreatePagefilePrivilege', 'SeCreatePermanentPrivilege', 'SeCreateSymbolicLinkPrivilege', 'SeCreateTokenPrivilege', 'SeDebugPrivilege', 'SeEnableDelegationPrivilege', 'SeImpersonatePrivilege', 'SeIncreaseBasePriorityPrivilege', 'SeIncreaseQuotaPrivilege', 'SeIncreaseWorkingSetPrivilege', 'SeLoadDriverPrivilege', 'SeLockMemoryPrivilege', 'SeMachineAccountPrivilege', 'SeManageVolumePrivilege', 'SeProfileSingleProcessPrivilege', 'SeRelabelPrivilege', 'SeRemoteShutdownPrivilege', 'SeRestorePrivilege', 'SeSecurityPrivilege', 'SeShutdownPrivilege', 'SeSyncAgentPrivilege', 'SeSystemEnvironmentPrivilege', 'SeSystemProfilePrivilege', 'SeSystemtimePrivilege', 'SeTakeOwnershipPrivilege', 'SeTcbPrivilege', 'SeTimeZonePrivilege', 'SeTrustedCredManAccessPrivilege', 'SeUndockPrivilege', 'SeUnsolicitedInputPrivilege')]$Privilege, $ProcessId = $pid, [Switch]$Disable)
    $def = @'
    using System;using System.Runtime.InteropServices;public class AdjPriv{[DllImport("advapi32.dll",ExactSpelling=true,SetLastError=true)]internal static extern bool AdjustTokenPrivileges(IntPtr htok,bool disall,ref TokPriv1Luid newst,int len,IntPtr prev,IntPtr relen);[DllImport("advapi32.dll",ExactSpelling=true,SetLastError=true)]internal static extern bool OpenProcessToken(IntPtr h,int acc,ref IntPtr phtok);[DllImport("advapi32.dll",SetLastError=true)]internal static extern bool LookupPrivilegeValue(string host,string name,ref long pluid);[StructLayout(LayoutKind.Sequential,Pack=1)]internal struct TokPriv1Luid{public int Count;public long Luid;public int Attr;}public static bool EnablePrivilege(long processHandle,string privilege,bool disable){var tp=new TokPriv1Luid();tp.Count=1;tp.Attr=disable?0:2;IntPtr htok=IntPtr.Zero;if(!OpenProcessToken(new IntPtr(processHandle),0x28,ref htok))return false;if(!LookupPrivilegeValue(null,privilege,ref tp.Luid))return false;return AdjustTokenPrivileges(htok,false,ref tp,0,IntPtr.Zero,IntPtr.Zero);}}
'@
    (Add-Type $def -PassThru -EA SilentlyContinue)[0]::EnablePrivilege((Get-Process -id $ProcessId).Handle, $Privilege, $Disable)
}
Enable-Privilege SeTakeOwnershipPrivilege | Out-Null

# Remove OneDrive
if ($DoOnedriveRemove) {
    Write-Status 'step' "OneDrive" -Color White
    Write-Log -msg "Defining OneDrive Setup file paths"
    # $oneDriveSetupPath1 = Join-Path -Path $installMountDir -ChildPath 'Windows\System32\OneDriveSetup.exe'
    $oneDriveSetupPath2 = Join-Path -Path $installMountDir -ChildPath 'Windows\SysWOW64\OneDriveSetup.exe'
    # $oneDriveSetupPath3 = (Join-Path -Path $installMountDir -ChildPath 'Windows\WinSxS\*microsoft-windows-onedrive-setup*\OneDriveSetup.exe' | Get-Item -ErrorAction SilentlyContinue).FullName
    # $oneDriveSetupPath4 = (Get-ChildItem "$installMountDir\Windows\WinSxS\amd64_microsoft-windows-onedrive-setup*" -Directory).FullName
    $oneDriveShortcut = Join-Path -Path $installMountDir -ChildPath 'Users\Default\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\OneDrive.lnk'

    Write-Log -msg "Removing OneDrive"
    # Set-OwnAndRemove -Path $oneDriveSetupPath1 | Out-Null
    Set-OwnAndRemove -Path $oneDriveSetupPath2 | Out-Null
    # $oneDriveSetupPath3 | Where-Object { $_ } | ForEach-Object { Set-OwnAndRemove -Path $_ } 2>&1 | Write-Log
    # $oneDriveSetupPath4 | Where-Object { $_ } | ForEach-Object { Set-OwnAndRemove -Path $_ } 2>&1 | Write-Log
    Set-OwnAndRemove -Path $oneDriveShortcut | Out-Null

    Write-Status 'ok' "OneDrive removed" -Color Gray
    Write-Log -msg "OneDrive removed successfully"
} else {
    Write-Log -msg "OneDrive removal skipped"
}

# Remove EDGE
if ($DoEDGERemove) {
    Write-Status 'step' "Microsoft Edge" -Color White
    Write-Log -msg "Removing EDGE"

    # Remove Edge using DISM
    Write-Status '..' "Running DISM /Remove-Edge..." -Color DarkGray
    Write-Log -msg "Executing DISM - Remove-Edge"
    dism /image:"$installMountDir" /Remove-Edge 2>&1 | Write-Log

    # Edge Patterns
    $EDGEpatterns = @(
        "Microsoft.MicrosoftEdge.Stable*",
        "Microsoft.MicrosoftEdgeDevToolsClient*",
        "Microsoft.Win32WebViewHost*",
        "MicrosoftWindows.Client.WebExperience*"        # Removing Breaks Widgets
    )

    # Remove Edge Packages (enumerate once after /Remove-Edge)
    $edgeAppX = @(Get-ImageInventory -MountPath $installMountDir -PackageType 'AppX')
    $removedEdgeSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($pattern in $EDGEpatterns) {
        foreach ($pkgName in @($edgeAppX | Where-Object { $_ -like $pattern })) {
            if ($removedEdgeSet.Add($pkgName)) {
                Invoke-DismFailsafe { Remove-ProvisionedAppxPackage -Path $installMountDir -PackageName $pkgName -ErrorAction Stop } { & dism.exe "/image:$installMountDir" /Remove-ProvisionedAppxPackage "/PackageName:$pkgName" /english }
            }
        }
    }

    # Remove WebView2 if not already removed
    $edgeCaps = @(Get-ImageInventory -MountPath $installMountDir -PackageType 'Capability' | Where-Object { $_ -like "Edge.Webview2.Platform*" })
    if ($edgeCaps.Count -gt 0) {
        $null = Invoke-DismBatchRemove -MountPath $installMountDir -PackageType 'Capability' -Names $edgeCaps
    }
    $edgePkgs = @(Get-ImageInventory -MountPath $installMountDir -PackageType 'WindowsPackage' | Where-Object { $_ -like "Microsoft-Edge-WebView-FOD-Package*" })
    if ($edgePkgs.Count -gt 0) {
        $null = Invoke-DismBatchRemove -MountPath $installMountDir -PackageType 'WindowsPackage' -Names $edgePkgs
    }

    # Modifying reg keys
    Write-Status '..' "Applying Edge registry tweaks..." -Color DarkGray
    Write-Log -msg "Registry tweaks for EDGE"
    try {
        reg load HKLM\zSOFTWARE "$installMountDir\Windows\System32\config\SOFTWARE" 2>&1 | Write-Log
        reg load HKLM\zSYSTEM "$installMountDir\Windows\System32\config\SYSTEM" 2>&1 | Write-Log
        reg load HKLM\zNTUSER "$installMountDir\Users\Default\ntuser.dat" 2>&1 | Write-Log
        reg load HKLM\zDEFAULT "$installMountDir\Windows\System32\config\default" 2>&1 | Write-Log

        # Registry operations
        reg delete "HKLM\zSOFTWARE\Microsoft\EdgeUpdate" /f 2>&1 | Write-Log
        reg delete "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Microsoft Edge" /f 2>&1 | Write-Log
        reg delete "HKLM\zDEFAULT\Software\Microsoft\EdgeUpdate" /f 2>&1 | Write-Log
        reg delete "HKLM\zNTUSER\Software\Microsoft\EdgeUpdate" /f 2>&1 | Write-Log
        reg delete "HKLM\zSOFTWARE\Microsoft\Active Setup\Installed Components\{9459C573-B17A-45AE-9F64-1857B5D58CEE}" /f 2>&1 | Write-Log
        reg delete "HKLM\zSOFTWARE\WOW6432Node\Microsoft\Edge" /f 2>&1 | Write-Log
        reg delete "HKLM\zSOFTWARE\WOW6432Node\Microsoft\EdgeUpdate" /f 2>&1 | Write-Log
        reg delete "HKLM\zSYSTEM\CurrentControlSet\Services\edgeupdate" /f 2>&1 | Write-Log
        reg delete "HKLM\zSYSTEM\ControlSet001\Services\edgeupdate" /f 2>&1 | Write-Log
        reg delete "HKLM\zSYSTEM\CurrentControlSet\Services\edgeupdatem" /f 2>&1 | Write-Log
        reg delete "HKLM\zSYSTEM\ControlSet001\Services\edgeupdatem" /f 2>&1 | Write-Log
        reg delete "HKLM\zSOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Microsoft Edge" /f 2>&1 | Write-Log
        reg delete "HKLM\zSOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Microsoft Edge Update" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Microsoft\MicrosoftEdge\Main" /v "AllowPrelaunch" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Policies\Microsoft\MicrosoftEdge\Main" /v "AllowPrelaunch" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
        reg add "HKLM\zNTUSER\Software\Microsoft\MicrosoftEdge\Main" /v "AllowPrelaunch" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
        reg add "HKLM\zNTUSER\Software\Policies\Microsoft\MicrosoftEdge\Main" /v "AllowPrelaunch" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Microsoft\MicrosoftEdge\TabPreloader" /v "AllowTabPreloading" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Policies\Microsoft\MicrosoftEdge\TabPreloader" /v "AllowTabPreloading" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
        reg add "HKLM\zNTUSER\Software\Microsoft\MicrosoftEdge\TabPreloader" /v "AllowTabPreloading" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
        reg add "HKLM\zNTUSER\Software\Policies\Microsoft\MicrosoftEdge\TabPreloader" /v "AllowTabPreloading" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Policies\Microsoft\EdgeUpdate" /v "UpdateDefault" /t REG_DWORD /d "0" /f 2>&1 | Write-Log

        # Disable Edge updates and installation
        $registryKeys = @(
            "HKLM\zSOFTWARE\Microsoft\EdgeUpdate",
            "HKLM\zSOFTWARE\Policies\Microsoft\EdgeUpdate",
            "HKLM\zSOFTWARE\WOW6432Node\Microsoft\EdgeUpdate",
            "HKLM\zNTUSER\Software\Microsoft\EdgeUpdate",
            "HKLM\zNTUSER\Software\Policies\Microsoft\EdgeUpdate"
        )
        foreach ($key in $registryKeys) {
            reg add "$key" /v "DoNotUpdateToEdgeWithChromium" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "$key" /v "UpdaterExperimentationAndConfigurationServiceControl" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "$key" /v "InstallDefault" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
        }
    }
    catch {
        Write-Log -msg "Error modifying registry: $_"
    }
    finally {
        # Always unload registry hives regardless of errors
        reg unload HKLM\zSOFTWARE 2>&1 | Write-Log
        reg unload HKLM\zSYSTEM 2>&1 | Write-Log
        reg unload HKLM\zNTUSER 2>&1 | Write-Log
        reg unload HKLM\zDEFAULT 2>&1 | Write-Log
    }

    # Remove EDGE files
    Write-Status '..' "Removing Edge files and tasks..." -Color DarkGray
    Write-Log -msg "Removing EDGE related files"
    @(
        "$installMountDir\Program Files\Microsoft\Edge",
        "$installMountDir\Program Files\Microsoft\EdgeCore",
        "$installMountDir\Program Files\Microsoft\EdgeUpdate",
        "$installMountDir\Program Files\Microsoft\EdgeWebView",
        "$installMountDir\Program Files (x86)\Microsoft\Edge",
        "$installMountDir\Program Files (x86)\Microsoft\EdgeCore",
        "$installMountDir\Program Files (x86)\Microsoft\EdgeUpdate",
        "$installMountDir\Program Files (x86)\Microsoft\EdgeWebView",
        "$installMountDir\ProgramData\Microsoft\EdgeUpdate"
    ) | ForEach-Object { Set-OwnAndRemove -Path $_ | Out-Null }
    Get-ChildItem "$installMountDir\ProgramData\Microsoft\Windows\AppRepository\Packages\Microsoft.MicrosoftEdge.Stable*" -Directory | ForEach-Object { Set-OwnAndRemove -Path $_.FullName } 2>&1 | Write-Log
    Get-ChildItem "$installMountDir\ProgramData\Microsoft\Windows\AppRepository\Packages\Microsoft.MicrosoftEdgeDevToolsClient*" -Directory | ForEach-Object { Set-OwnAndRemove -Path $_.FullName } 2>&1 | Write-Log
    # Get-ChildItem "$installMountDir\Windows\WinSxS\*microsoft-edge-webview*" -Directory | ForEach-Object { Set-OwnAndRemove -Path $_.FullName } 2>&1 | Write-Log
    Set-OwnAndRemove -Path (Join-Path -Path $installMountDir -ChildPath 'Windows\System32\Microsoft-Edge-WebView') | Out-Null
    # Get-Item (Join-Path -Path $installMountDir -ChildPath 'Windows\SystemApps\Microsoft.Win32WebViewHost*') -ErrorAction SilentlyContinue | ForEach-Object { Set-OwnAndRemove -Path $_.FullName | Out-Null }

    # Removing EDGE-Task
    Get-ChildItem -Path "$installMountDir\Windows\System32\Tasks\MicrosoftEdge*" | Where-Object { $_ } | ForEach-Object { Set-OwnAndRemove -Path $_ } 2>&1 | Write-Log

    # For Windows 10 (Legacy EDGE)
    if ($buildNumber -lt 22000) {
        Get-ChildItem -Path "$installMountDir\Windows\SystemApps\Microsoft.MicrosoftEdge*" | Where-Object { $_ } | ForEach-Object { Set-OwnAndRemove -Path $_ } 2>&1 | Write-Log
    }

    Write-Status 'ok' "Edge removed" -Color Gray
    Write-Log -msg "Microsoft Edge removal completed"
} else {
    Write-Log -msg "Edge removal cancelled"
}

# Remove AI components
if ($buildNumber -ge 22000) {
    if ($DoAIRemove) {
        Write-Status 'step' "AI Components" -Color White
        Write-Log -msg "Removing AI components"

        # Remove AI Packages
        $AIpatterns = @(
            "Microsoft.Windows.Copilot*",
            "Microsoft.Copilot*",
            "MicrosoftWindows.Client.AIX*",
            "MicrosoftWindows.Client.CoPilot*",
            "MicrosoftWindows.Client.CoreAI*",
            "Microsoft.Windows.Ai.Copilot.Provider*",
            "Microsoft.Edge.GameAssist*",
            "Microsoft.Office.ActionsServer*",
            "Microsoft.WritingAssistant*",
            "aimgr*",
            "MicrosoftWindows.*.Voiess*",
            "MicrosoftWindows.*.Speion*",
            "MicrosoftWindows.*.Livtop*",
            "MicrosoftWindows.*.Filons*",
            "WindowsWorkload.Data.Analysis*",
            "WindowsWorkload.Manager.*",
            "WindowsWorkload.PSOnnxRuntime*",
            "WindowsWorkload.PSTokenizer*",
            "WindowsWorkload.QueryBlockList.*",
            "WindowsWorkload.QueryProcessor*",
            "WindowsWorkload.SemanticText*",
            "WindowsWorkload.Data.ContentExtraction*",
            "WindowsWorkload.ScrRegDetection*",
            "WindowsWorkload.TextRecognition*",
            "WindowsWorkload.Data.ImageSearch*",
            "WindowsWorkload.ImageContentModeration*",
            "WindowsWorkload.ImageSearch*",
            "WindowsWorkload.PSTokenizerShared*",
            "WindowsWorkload.ImageTextSearch*",
            "WindowsWorkload.SettingsModel*",
            "WindowsWorkload.Data.PhiSilica*",
            "WindowsWorkload.EP.Qualcomm*",
            "WindowsWorkload.ImageDescription*",
            "WindowsWorkload.ImageLLMAdapter*",
            "WindowsWorkload.LanguageModel*",
            "WindowsWorkload.SessionManager*",
            "WindowsWorkload.TextContentModeration*",
            "WindowsWorkload.WinMLShared*",
            "WindowsWorkload.Data.SettingsModel*",
            "MicrosoftCorporationII.WinML.Qualcomm*",
            "WindowsWorkload.EP.Intel.OpenVINO*",
            "WindowsWorkload.OnnxRuntime*",
            "WindowsWorkload.Data.ImageCreation*",
            "WindowsWorkload.Data.ImageProcessing*",
            "WindowsWorkload.Data.ImageTransform*",
            "WindowsWorkload.Data.Vision*",
            "WindowsWorkload.FaceAnalysis*",
            "WindowsWorkload.ImageGenerator*",
            "WindowsWorkload.ImageObjectExtractor*",
            "WindowsWorkload.ImageObjectRemover*",
            "WindowsWorkload.ImageScaler*",
            "WindowsWorkload.ImageSegmentation*",
            "WindowsWorkload.Parallax*"
        )
        Write-Status '..' "Removing provisioned AI packages..." -ForegroundColor DarkGray
        Write-Log -msg "Removing Provisioned AI packages"
        try {
            $allProvisionedAi = @(Get-ProvisionedAppxPackage -Path $installMountDir -ErrorAction Stop)
            $removedAiSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($pattern in $AIpatterns) {
                $matchedPackages = @($allProvisionedAi | Where-Object { $_.PackageName -like $pattern })
                foreach ($package in $matchedPackages) {
                    if ($removedAiSet.Add($package.PackageName)) {
                        Invoke-DismFailsafe { Remove-ProvisionedAppxPackage -Path $installMountDir -PackageName $package.PackageName } { & dism.exe "/image:$installMountDir" /Remove-ProvisionedAppxPackage "/PackageName:$($package.PackageName)" }
                    }
                }
            }
        }
        catch {
            Write-Log -msg "Error enumerating provisioned AI packages: $_"
        }

        # Removing hidden CBS packages
        Write-Status '..' "Removing hidden CBS AI packages..." -ForegroundColor DarkGray
        Write-Log -msg "Removing hidden CBS AI packages"
        try {
            reg load HKLM\zCBS_SOFTWARE "$installMountDir\Windows\System32\config\SOFTWARE" 2>&1 | Write-Log
            $cbsPackagePath = "HKLM\zCBS_SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\Packages"
            reg query $cbsPackagePath 2>$null | Where-Object { $_ -and $_ -ne $cbsPackagePath } | ForEach-Object {
                $pkgName = Split-Path $_.Trim() -Leaf
                if ($pkgName -match 'AIX|Recall|Copilot|CoreAI') {
                    reg add "$cbsPackagePath\$pkgName" /v "Visibility" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
                    reg add "$cbsPackagePath\$pkgName" /v "DefVis" /t REG_DWORD /d "2" /f 2>&1 | Write-Log
                    reg delete "$cbsPackagePath\$pkgName\Owners" /f 2>&1 | Write-Log
                    reg delete "$cbsPackagePath\$pkgName\Updates" /f 2>&1 | Write-Log
                    Write-Log -msg "Unhid CBS package: $pkgName"
                }
            }
            reg unload HKLM\zCBS_SOFTWARE 2>&1 | Write-Log
            $pkgIds = @()
            try {
                $pkgIds = @(Get-WindowsPackage -Path $installMountDir -ErrorAction Stop |
                    Where-Object { $_.PackageName -match 'AIX|Recall|Copilot|CoreAI' } |
                    Select-Object -ExpandProperty PackageName)
            }
            catch {
                Write-Log -msg "Get-WindowsPackage failed for CBS AI cleanup, falling back to dism.exe: $_"
                $packages = & dism.exe "/image:$installMountDir" /Get-Packages /english 2>$null
                $pkgIds = @($packages | ForEach-Object {
                    if ($_ -match "^\s*Package Identity\s*:\s*(.+)$") {
                        $id = $matches[1].Trim()
                        if ($id -match 'AIX|Recall|Copilot|CoreAI') { $id }
                    }
                })
            }
            if ($pkgIds.Count -gt 0) {
                $aiPkgRes = Invoke-DismBatchRemove -MountPath $installMountDir -PackageType 'WindowsPackage' -Names $pkgIds
                foreach ($pkgId in $pkgIds) {
                    if ($aiPkgRes[$pkgId]) { Write-Log -msg "Removed CBS AI package: $pkgId" }
                    else { Write-Log -msg "Failed to remove CBS AI package: $pkgId" }
                }
            }
        }
        catch { Write-Log -msg "CBS AI package removal error: $_" }
        finally { reg unload HKLM\zCBS_SOFTWARE 2>&1 | Out-Null }   # If try block fails

        # Modifying reg keys
        Write-Status '..' "Applying AI registry policies..." -ForegroundColor DarkGray
        Write-Log -msg "Registry tweaks for RemoveAI"
        try {
            reg load HKLM\zSOFTWARE "$installMountDir\Windows\System32\config\SOFTWARE" 2>&1 | Write-Log
            reg load HKLM\zSYSTEM "$installMountDir\Windows\System32\config\SYSTEM" 2>&1 | Write-Log
            reg load HKLM\zNTUSER "$installMountDir\Users\Default\ntuser.dat" 2>&1 | Write-Log

            # Registry operations
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Explorer" /v "DisableSearchBoxSuggestions" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Disable AI in Notepad
            reg add "HKLM\zSOFTWARE\Policies\WindowsNotepad" /v "DisableAIFeatures" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Disable AI in Paint
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint" /v "DisableCocreator" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # DisableImageCreator=1 crashes mspaint.exe on builds before 26200.8328
            $imgBuild = $buildNumber
            $imgUbr = 0
            $ntVerPath = "Registry::HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion"
            if (Test-Path -Path $ntVerPath) {
                $ntVer = Get-ItemProperty -Path $ntVerPath -ErrorAction SilentlyContinue
                $parsedBuild = 0
                $parsedUbr = 0
                if ($ntVer -and $null -ne $ntVer.CurrentBuild -and [int]::TryParse([string]$ntVer.CurrentBuild, [ref]$parsedBuild)) {
                    $imgBuild = $parsedBuild
                }
                if ($ntVer -and $null -ne $ntVer.UBR -and [int]::TryParse([string]$ntVer.UBR, [ref]$parsedUbr)) {
                    $imgUbr = $parsedUbr
                }
            }
            if (($imgBuild -gt 26200) -or ($imgBuild -eq 26200 -and $imgUbr -ge 8328)) {
                reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint" /v "DisableImageCreator" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            } else {
                Write-Log -msg "Skipped Paint DisableImageCreator policy on build $imgBuild.$imgUbr to prevent Paint launch crash"
            }
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint" /v "DisableGenerativeFill" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint" /v "DisableGenerativeErase" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint" /v "DisableRemoveBackground" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Disable AI in other apps
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\AppPrivacy" /v "LetAppsAccessSystemAIModels" /t REG_DWORD /d "2" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\AppPrivacy" /v "LetAppsAccessGenerativeAI" /t REG_DWORD /d "2" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\AppPrivacy" /v "LetAppsAccessForegroundText" /t REG_DWORD /d "2" /f 2>&1 | Write-Log
            # Disable AI access
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\generativeAI" /v "Value" /t REG_SZ /d "Deny" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\systemAIModels" /v "Value" /t REG_SZ /d "Deny" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\Capabilities\systemAIModels" /v "RecordUsageData" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\systemAIModels" /v "Value" /t REG_SZ /d "Deny" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone\Microsoft.Copilot_8wekyb3d8bbwe" /v "Value" /t REG_SZ /d "Deny" /f 2>&1 | Write-Log
            # Disable AI in Edge
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "HubsSidebarEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "CopilotPageContext" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "CopilotCDPPageContext" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "EdgeHistoryAISearchEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "ComposeInlineEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "GenAILocalFoundationalModelSettings" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "BuiltInAIAPIsEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "AIGenThemesEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "DevToolsGenAiSettings" /t REG_DWORD /d "2" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "ShareBrowsingHistoryWithCopilotSearchAllowed" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "AllowBrowsingWithCopilot" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "CopilotNewTabPageEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "M365LinksAutoOpenCopilotEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "CopilotAddressBarSuggestionsEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            # Disable AI in Search
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "DisableClickToDo" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Disable WSAIFabricSvc Service on first logon
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce" /v "DisableWSAIFabricSvc" /t REG_SZ /d 'reg add "HKLM\SYSTEM\CurrentControlSet\Services\WSAIFabricSvc" /v "Start" /t REG_DWORD /d "4" /f' 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce" /v "StopWSAIFabricSvc" /t REG_SZ /d "net stop WSAIFabricSvc" 2>&1 | Write-Log
            # Hide AI components from Settings
            $aiSettingsSlugs = @('aicomponents', 'appactions', 'a9', 'agenttools', 'clicktodo', 'personalization-copilot', 'personalization-textinput-copilot-hardwarekey', 'privacy-systemaimodels', 'recall', 'recall-advanced')
            $explorerPolPath = "Registry::HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer"
            $existingVis = $null
            if (Test-Path -Path $explorerPolPath) {
                $explorerPol = Get-ItemProperty -Path $explorerPolPath -Name "SettingsPageVisibility" -ErrorAction SilentlyContinue
                if ($explorerPol) { $existingVis = [string]$explorerPol.SettingsPageVisibility }
            }
            if ($existingVis -and $existingVis -match '(?i)showonly:') {
                Write-Log -msg "SettingsPageVisibility uses showonly:; skipping AI hide list"
            } else {
                $existingSlugs = @()
                if ($existingVis) {
                    $existingSlugs = @(($existingVis -replace '(?i)^\s*hide:\s*', '').Split(';', [System.StringSplitOptions]::RemoveEmptyEntries) | ForEach-Object { $_.Trim() })
                }
                $mergedSlugs = New-Object 'System.Collections.Generic.List[string]'
                $seenSlugs = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
                foreach ($slug in ($existingSlugs + $aiSettingsSlugs)) {
                    if ($slug -and $seenSlugs.Add($slug)) { $mergedSlugs.Add($slug) }
                }
                $newVis = "hide:" + ($mergedSlugs -join ';') + ";"
                reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v "SettingsPageVisibility" /t REG_SZ /d "$newVis" /f 2>&1 | Write-Log
            }
            # Disable AI from Explorer
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\WindowsCopilot" /v "AllowCopilotRuntime" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "ShowCopilotButton" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "TaskbarCompanion" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband\AuxilliaryPins" /v "CopilotPWAPin" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband\AuxilliaryPins" /v "RecallPin" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\SettingSync\WindowsSettingHandlers" /v "A9HomeContentEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            # Disable Input Insights, Voice Activation, and Click to Do
            reg add "HKLM\zNTUSER\Software\Microsoft\input\Settings" /v "InsightsEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Speech_OneCore\Settings\VoiceActivation\UserPreferenceForAllApps" /v "AgentActivationEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\CPSS\Store\InkingAndTypingPersonalization" /v "Value" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\Shell\ClickToDo" /v "DisableClickToDo" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Disable Copilot hardware key binding
            Set-Ownership -Registry @("zNTUSER\Software\Microsoft\Windows\Shell\BrandedKey") | Out-Null
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\Shell\BrandedKey" /v "BrandedKeyChoiceType" /t REG_SZ /d "Search" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\Shell\BrandedKey" /v "AppAumid" /t REG_SZ /d " " /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\CopilotKey" /v "SetCopilotHardwareKey" /t REG_SZ /d " " /f 2>&1 | Write-Log
            # Prevent Copilot PWA from auto-reinstalling
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\AutoInstalledPWAs" /v "CopilotPWAPreinstallCompleted" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Block Copilot background access
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications\Microsoft.Copilot_8wekyb3d8bbwe" /v "Disabled" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications\Microsoft.Copilot_8wekyb3d8bbwe" /v "DisabledByUser" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications\Microsoft.Copilot_8wekyb3d8bbwe" /v "SleepDisabled" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Remove Ask Copilot from right-click context menu
            reg add "HKLM\zNTUSER\SOFTWARE\Microsoft\Windows\CurrentVersion\Shell Extensions\Blocked" /v "{CB3B0003-8088-4EDE-8769-8B354AB2FF8C}" /t REG_SZ /d "Ask Copilot" /f 2>&1 | Write-Log
            # Prevent Copilot from auto-opening on large screens and pin screen
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Notifications\Settings" /v "AutoOpenCopilotLargeScreens" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\CloudContent" /v "DisableCopilotPinScreen" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Prevent Copilot Appx from reinstalling via store policy
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Appx\RemoveDefaultMicrosoftStorePackages" /v "Enabled" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Appx\RemoveDefaultMicrosoftStorePackages\Microsoft.Copilot_8wekyb3d8bbwe" /v "RemovePackage" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Disable Copilot in Microsoft Office apps
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\office\16.0\common\ai\training\general" /v "disabletraining" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\office\16.0\common" /v "copilotdevicecodetabpreinstall" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\office\16.0\common" /v "copilotdevicefileuploadenabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\office\16.0\common" /v "copilotdevicereadenabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\office\16.0\common" /v "copilotdevicesearchenabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\office\16.0\common" /v "copilotdevicewriteenabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Office\16.0\Word\Options" /v "EnableCopilot" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Office\16.0\Excel\Options" /v "EnableCopilot" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Office\16.0\OneNote\Options\Copilot" /v "CopilotEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Office\16.0\OneNote\Options\Copilot" /v "CopilotNotebooksEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Office\16.0\OneNote\Options\Copilot" /v "CopilotSkittleEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Office\16.0\PowerPoint\Options" /v "Enable Copilot in Settings" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\office\16.0\common\privacy" /v "controllerconnectedservicesenabled" /t REG_DWORD /d "2" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\office\16.0\common\privacy" /v "usercontentdisabled" /t REG_DWORD /d "2" /f 2>&1 | Write-Log
            # Disable Copilot and Recall system-wide
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsCopilot" /v "TurnOffWindowsCopilot" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "DisableAIDataAnalysis" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "AllowRecallEnablement" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "AllowRecallExport" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "TurnOffSavingSnapshots" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "DisableSettingsAgent" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "DisableAgentConnectors" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "DisableAgentWorkspaces" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "DisableRemoteAgentConnectors" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\Shell\Copilot\BingChat" /v "IsUserEligible" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\Shell\Copilot" /v "IsCopilotAvailable" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\Shell\Copilot" /v "CopilotDisabledReason" /t REG_SZ /d "FeatureIsDisabled" /f 2>&1 | Write-Log
            # Disable Copilot and Recall for New Users
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsCopilot" /v "TurnOffWindowsCopilot" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "DisableAIDataAnalysis" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "AllowRecallEnablement" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "AllowRecallExport" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "TurnOffSavingSnapshots" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "DisableSettingsAgent" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "DisableClickToDo" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "DisableAgentConnectors" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "DisableAgentWorkspaces" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "DisableRemoteAgentConnectors" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "ShowCopilotButton" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Shell Extensions\Blocked" /v "{CB3B0003-8088-4EDE-8769-8B354AB2FF8C}" /t REG_SZ /d "Ask Copilot" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\Shell\Copilot\BingChat" /v "IsUserEligible" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\Shell\Copilot" /v "IsCopilotAvailable" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\Shell\Copilot" /v "CopilotDisabledReason" /t REG_SZ /d "FeatureIsDisabled" /f 2>&1 | Write-Log
            # Remove AI scheduled tasks
            $aiTaskTreeRelPaths = @(
                "Microsoft\Windows\WindowsAI",
                "Microsoft\Office\Office Actions Server"
            )
            $taskCacheTasksRel = "zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tasks"
            $taskCacheTreeRel = "zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree"
            $ownRegKeys = @($taskCacheTasksRel) + @($aiTaskTreeRelPaths | ForEach-Object { "$taskCacheTreeRel\$_" })
            Set-Ownership -Registry $ownRegKeys | Out-Null

            $taskIdsToDelete = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
            $subTreeRelKeys = New-Object 'System.Collections.Generic.List[string]'
            foreach ($relPath in $aiTaskTreeRelPaths) {
                $psTreePath = "Registry::HKLM\$taskCacheTreeRel\$relPath"
                if (Test-Path -Path $psTreePath) {
                    $rootItem = $null
                    $childItems = $null
                    $treeKeys = @()
                    try {
                        $rootItem = Get-Item -Path $psTreePath -ErrorAction SilentlyContinue
                        $childItems = @(Get-ChildItem -Path $psTreePath -Recurse -ErrorAction SilentlyContinue | Where-Object { $_ })
                        if ($rootItem) { $treeKeys += $rootItem }
                        $treeKeys += $childItems
                        foreach ($tk in $treeKeys) {
                            if (-not $tk) { continue }
                            $relKey = $tk.Name -replace '^HKEY_LOCAL_MACHINE\\', ''
                            if ($relKey -and -not $subTreeRelKeys.Contains($relKey)) {
                                $subTreeRelKeys.Add($relKey)
                            }
                            $tid = $tk.GetValue("Id")
                            if ($tid -and ([string]$tid -match '^\{[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\}$')) {
                                [void]$taskIdsToDelete.Add([string]$tid)
                            }
                        }
                    }
                    finally {
                        foreach ($tk in $treeKeys) {
                            if ($tk -and ($tk -is [Microsoft.Win32.RegistryKey])) { $tk.Close(); $tk.Dispose() }
                        }
                        $tk = $null; $rootItem = $null; $childItems = $null; $treeKeys = $null
                    }
                }
            }
            [GC]::Collect()
            [GC]::WaitForPendingFinalizers()

            $deleteOwnKeys = @($subTreeRelKeys) + @($taskIdsToDelete | ForEach-Object { "$taskCacheTasksRel\$_" })
            if ($deleteOwnKeys.Count -gt 0) {
                Set-Ownership -Registry $deleteOwnKeys | Out-Null
            }

            foreach ($tid in $taskIdsToDelete) {
                reg delete "HKLM\$taskCacheTasksRel\$tid" /f 2>&1 | Write-Log
            }
            foreach ($relPath in $aiTaskTreeRelPaths) {
                reg delete "HKLM\$taskCacheTreeRel\$relPath" /f 2>&1 | Write-Log
                $taskFilePath = Join-Path -Path $installMountDir -ChildPath "Windows\System32\Tasks\$relPath"
                if (Test-Path -Path $taskFilePath) {
                    Set-OwnAndRemove -Path $taskFilePath | Out-Null
                }
            }
            # Disable Recall on first logon
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce" /v "DisableRecall" /t REG_SZ /d "dism.exe /online /disable-feature /FeatureName:recall" /f 2>&1 | Write-Log
        }
        catch {
            Write-Log -msg "Error modifying registry: $_"
        }
        finally {
            # Release any PowerShell registry provider handles before unloading hives
            [GC]::Collect()
            [GC]::WaitForPendingFinalizers()
            reg unload HKLM\zSOFTWARE 2>&1 | Write-Log
            reg unload HKLM\zSYSTEM 2>&1 | Write-Log
            reg unload HKLM\zNTUSER 2>&1 | Write-Log
        }
        Write-Status 'ok' "AI components removed" -Color Gray
        Write-Log -msg "AI Components removal completed"
    } else {
        Write-Log -msg "AI Components removal skipped"
    }
}

# Registry Tweaks
Write-Status 'step' "Registry Tweaks" -Color White
Write-Log -msg "Loading registry"
reg load HKLM\zCOMPONENTS "$installMountDir\Windows\System32\config\COMPONENTS" 2>&1 | Write-Log
reg load HKLM\zDEFAULT "$installMountDir\Windows\System32\config\default" 2>&1 | Write-Log
reg load HKLM\zNTUSER "$installMountDir\Users\Default\ntuser.dat" 2>&1 | Write-Log
reg load HKLM\zSOFTWARE "$installMountDir\Windows\System32\config\SOFTWARE" 2>&1 | Write-Log
reg load HKLM\zSYSTEM "$installMountDir\Windows\System32\config\SYSTEM" 2>&1 | Write-Log

# Setting Permissions
Set-Ownership -Registry @("zSOFTWARE\Microsoft\Windows\CurrentVersion\Communications", "zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tasks", "zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree\Microsoft\Windows", "zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree\Microsoft\Windows\WindowsAI", "zSOFTWARE\Microsoft\WindowsRuntime\Server\Windows.Gaming.GameBar.Internal.PresenceWriterServer") | Out-Null

Write-Log -msg "Performing Registry Tweaks"

# Disable Sponsored Apps
Write-Log -msg "Disabling Sponsored Apps"
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v "OemPreInstalledAppsEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v "PreInstalledAppsEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v "SilentInstalledAppsEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\CloudContent" /v "DisableWindowsConsumerFeatures" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Microsoft\PolicyManager\current\device\Start" /v "ConfigureStartPins" /t REG_SZ /d '{\"pinnedList\": [{}]}' /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v "SubscribedContentEnabled" /t REG_SZ /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v "SubscribedContentEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v "SubscribedContent-310093Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v "SubscribedContent-338388Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v "SubscribedContent-338389Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v "SubscribedContent-338393Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v "SubscribedContent-353694Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v "SubscribedContent-353696Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v "SubscribedContent-338387Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v "ContentDeliveryAllowed" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v "PreInstalledAppsEverEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v "SoftLandingEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v "SystemPaneSuggestionsEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v "FeatureManagementEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v "SubscribedContent-353698Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg delete "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\Subscriptions" /f 2>&1 | Write-Log
reg delete "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SuggestedApps" /f 2>&1 | Write-Log
Write-Status 'ok' "Sponsored apps disabled" -Color Gray

# Disable Telemetry
Write-Log -msg "Disabling Telemetry"
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\DataCollection" /v "AllowTelemetry" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Personalization\Settings" /v "AcceptedPrivacyPolicy" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Privacy" /v "TailoredExperiencesWithDiagnosticDataEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy" /v "HasAccepted" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\InputPersonalization" /v "RestrictImplicitInkCollection" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\InputPersonalization" /v "RestrictImplicitTextCollection" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\InputPersonalization\TrainedDataStore" /v "HarvestContacts" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" /v "Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zSYSTEM\ControlSet001\Services\dmwappushservice" /v "Start" /t REG_DWORD /d "4" /f 2>&1 | Write-Log
Write-Status 'ok' "Telemetry disabled" -Color Gray

# Disable Mouse Acceleration
Write-Log -msg "Disabling Mouse Acceleration"
reg add "HKLM\zNTUSER\Control Panel\Mouse" /v "MouseSpeed" /t REG_SZ /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Control Panel\Mouse" /v "MouseThreshold1" /t REG_SZ /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Control Panel\Mouse" /v "MouseThreshold2" /t REG_SZ /d "0" /f 2>&1 | Write-Log
Write-Status 'ok' "Mouse acceleration disabled" -Color Gray

# Disable Meet Now icon
Write-Log -msg "Disabling Meet"
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v "HideSCAMeetNow" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v "AllowOnlineTips" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
Write-Status 'ok' "Meet Now disabled" -Color Gray

# Disable Ads and Stuffs
Write-Log -msg "Disabling Ads and Stuffs"
# Disable ad tailoring
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" /v "Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
# Disable cloud-based content
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\CloudContent" /v "DisableConsumerAccountStateContent" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\CloudContent" /v "DisableCloudOptimizedContent" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
# Disable Start Menu Suggestions
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "Start_IrisRecommendations" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
# Disable News and Interest
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Windows Feeds" /v "EnableFeeds" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
if ($buildNumber -gt 0 -and $buildNumber -lt 22000) {
    # Disable Windows 10 Search Highlights without forcing TraySearchBoxVisible
    reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Feeds\DSB" /v "ShowDynamicContent" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
    reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\SearchSettings" /v "IsDynamicSearchBoxEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
}
elseif ($buildNumber -ge 22000 -and $DoEDGERemove) {
    # Policy CSP AllowNewsAndInterests applies to Windows 11 21H2+ only; enforce when WebExperience is removed
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Dsh" /v "AllowNewsAndInterests" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
}
# Silence suggested, startup app, and account health toast notifications
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings\Windows.SystemToast.Suggested" /v "Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings\Windows.SystemToast.StartupApp" /v "Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings\Windows.SystemToast.AccountHealth" /v "Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
# Remove Spotlight icon from Desktop
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel" /v "{2cc5ca98-6485-489a-920e-b3e88a6ccce3}" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
# Disable Cortana
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Windows Search" /v "AllowCortana" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
# Changes MenuShowDelay from 400 to 200
reg add "HKLM\zNTUSER\Control Panel\Desktop" /v "MenuShowDelay" /t REG_SZ /d "200" /f 2>&1 | Write-Log
# Disable everytime MRT download through Win Update
reg add "HKLM\zSOFTWARE\Policies\Microsoft\MRT" /v "DontOfferThroughWUAU" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
# Disable Teams Auto installation
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Teams" /v "DisableInstallation" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
# Disable Outlook
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Windows Mail" /v "PreventRun" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
Write-Status 'ok' "Ads, feeds, and suggested toasts disabled" -Color Gray

# Disable Bitlocker
Write-Log -msg "Disabling Bitlocker Encryption"
reg add "HKLM\zSYSTEM\ControlSet001\Control\BitLocker" /v "PreventDeviceEncryption" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
Write-Status 'ok' "BitLocker auto-encryption disabled" -Color Gray

# Disable ACPI WPBT execution and Reserved Storage
Write-Log -msg "Disabling WPBT execution and Reserved Storage"
reg add "HKLM\zSYSTEM\ControlSet001\Control\Session Manager" /v "DisableWpbtExecution" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
# Set-WindowsReservedStorageState and dism /Set-ReservedStorageState are online-only; offline uses ReserveManager
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\ReserveManager" /v "ShippedWithReserves" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
Write-Status 'ok' "WPBT and reserved storage disabled" -Color Gray

# Disable OneDrive Stuffs
Write-Log -msg "Removing OneDrive Junks"
reg delete "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Run" /v "OneDriveSetup" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\OneDrive" /v "DisableLibrariesDefaultSaveToOneDrive" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\OneDrive" /v "DisableFileSyncNGSC" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\OneDrive" /v "KFMBlockOptIn" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings\Microsoft.SkyDrive.Desktop" /v "Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
Write-Status 'ok' "OneDrive policies applied" -Color Gray

# Disable GameDVR
Write-Log -msg "Disabling GameDVR and Components"
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\GameDVR" /v "AppCaptureEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\System\GameConfigStore" /v "GameDVR_Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\GameDVR" /v "AllowGameDVR" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
reg add "HKLM\zSYSTEM\ControlSet001\Services\BcastDVRUserService" /v "Start" /t REG_DWORD /d 4 /f 2>&1 | Write-Log
reg add "HKLM\zSYSTEM\ControlSet001\Services\GameBarPresenceWriter" /v "Start" /t REG_DWORD /d 4 /f 2>&1 | Write-Log
Write-Status 'ok' "GameDVR disabled" -Color Gray

# Remove Gamebar Popup
# Courtesy: https://pastebin.com/EAABLssA by aveyo
Write-Log -msg "Removing Gamebar Popup"
reg add "HKLM\zNTUSER\Software\Microsoft\GameBar" /v "AutoGameModeEnabled" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
# Rest added as post install script. Somehow, implementing it directly on the image was causing corruption
Write-Status 'ok' "Game Bar popup tweaked" -Color Gray

# # Configure GameBarFTServer (NA)
# $packageKey = "HKLM\zSOFTWARE\Classes\PackagedCom\ClassIndex\{FD06603A-2BDF-4BB1-B7DF-5DC68F353601}"
# $app = (Get-Item "Registry::$packageKey").PSChildName
# reg add "HKLM\zSOFTWARE\Classes\PackagedCom\Package\$app\Server\0" /v "Executable" /t REG_SZ /d "systray.exe" /f 2>&1 | Write-Log

# Enabling Local Account Creation
Write-Log -msg "Tweaking OOBE Settings"
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\OOBE" /v "DisablePrivacyExperience" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\OOBE" /v "BypassNRO" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\OOBE" /v "BypassNROGatherOptions" /t REG_DWORD /d "1" /f 2>&1 | Write-Log

# Check if Autounattend.xml exists before copying
if (Test-Path -Path $autounattendXmlPath) {
    Write-Log -msg "Copying Autounattend.xml"
    Copy-Item -Path $autounattendXmlPath -Destination $destinationPath -Force
} else {
    Write-Status 'warn' "Autounattend.xml not found at $autounattendXmlPath" -Color Yellow
    Write-Log -msg "Warning: Autounattend.xml not found at $autounattendXmlPath"
}
Write-Status 'ok' "OOBE and autounattend configured" -Color Gray

# Prevents Dev Home Installation
Write-Log -msg "Disabling DevHomeUpdate, OutlookUpdate, ChatAutoInstall"
reg delete "HKLM\zSOFTWARE\Microsoft\WindowsUpdate\Orchestrator\UScheduler_Oobe\DevHomeUpdate" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Orchestrator\UScheduler\DevHomeUpdate" /v "workCompleted" /t REG_DWORD /d "1" /f 2>&1 | Write-Log

# Prevents New Outlook for Windows Installation
reg delete "HKLM\zSOFTWARE\Microsoft\WindowsUpdate\Orchestrator\UScheduler_Oobe\OutlookUpdate" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Orchestrator\UScheduler\OutlookUpdate" /v "workCompleted" /t REG_DWORD /d "1" /f 2>&1 | Write-Log

# Prevents Chat Auto Installation
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Communications" /v "ConfigureChatAutoInstall" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Windows Chat" /v "ChatIcon" /t REG_DWORD /d "3" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "TaskbarMn" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
Write-Status 'ok' "Dev Home, Outlook, and Chat auto-install disabled" -Color Gray

# Disable Scheduled Tasks
Write-Log -msg "Disabling Scheduled Tasks"
$win24H2 = (Get-ItemProperty -Path 'Registry::HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion' -Name DisplayVersion -ErrorAction SilentlyContinue).DisplayVersion -eq '24H2'
if ($win24H2) {
    # Customer Experience Improvement Program
    reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tasks\{780E487D-C62F-4B55-AF84-0E38116AFE07}" /f 2>&1 | Write-Log
    reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tasks\{FD607F42-4541-418A-B812-05C32EBA8626}" /f 2>&1 | Write-Log
    reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tasks\{E4FED5BC-D567-4044-9642-2EDADF7DE108}" /f 2>&1 | Write-Log
    # Program Data Updater
    reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tasks\{E292525C-72F1-482C-8F35-C513FAA98DAE}" /f 2>&1 | Write-Log
    # Application Compatibility Appraiser
    reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tasks\{3047C197-66F1-4523-BA92-6C955FEF9E4E}" /f 2>&1 | Write-Log
    reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tasks\{A0C71CB8-E8F0-498A-901D-4EDA09E07FF4}" /f 2>&1 | Write-Log
}
else {
    # Customer Experience Improvement Program
    reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tasks\{4738DE7A-BCC1-4E2D-B1B0-CADB044BFA81}" /f 2>&1 | Write-Log
    reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tasks\{6FAC31FA-4A85-4E64-BFD5-2154FF4594B3}" /f 2>&1 | Write-Log
    reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tasks\{FC931F16-B50A-472E-B061-B6F79A71EF59}" /f 2>&1 | Write-Log
    # Program Data Updater
    reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tasks\{0671EB05-7D95-4153-A32B-1426B9FE61DB}" /f 2>&1 | Write-Log
    # Application Compatibility Appraiser
    reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tasks\{0600DD45-FAF2-4131-A006-0B17509B9F78}" /f 2>&1 | Write-Log
}
Write-Log -msg "Cleaning up Scheduled Task registry entries (TaskCache\Tree)"
reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree\Microsoft\Windows\Application Experience\PcaPatchDbTask" /f 2>&1 | Write-Log
reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree\Microsoft\Windows\Application Experience\MareBackup" /f 2>&1 | Write-Log
reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree\Microsoft\Windows\Application Experience\ProgramDataUpdater" /f 2>&1 | Write-Log
reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser" /f 2>&1 | Write-Log
reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser Exp" /f 2>&1 | Write-Log
reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree\Microsoft\Windows\Autochk\Proxy" /f 2>&1 | Write-Log
reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree\Microsoft\Windows\Customer Experience Improvement Program\Consolidator" /f 2>&1 | Write-Log
reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree\Microsoft\Windows\Customer Experience Improvement Program\KernelCeipTask" /f 2>&1 | Write-Log
reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip" /f 2>&1 | Write-Log
reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree\Microsoft\Windows\Customer Experience Improvement Program" /f 2>&1 | Write-Log
Write-Status 'ok' "Telemetry scheduled tasks removed" -Color Gray

# Disable TPM CHeck
if ($DoTPMBypass) {
    Write-Status '..' "Applying TPM bypass..." -Color DarkGray
    Write-Log -msg "Disabling TPM Check"
    reg add "HKLM\zSYSTEM\Setup\LabConfig" /v "BypassTPMCheck" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
    reg add "HKLM\zSYSTEM\Setup\LabConfig" /v "BypassSecureBootCheck" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
    reg add "HKLM\zSYSTEM\Setup\LabConfig" /v "BypassStorageCheck" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
    reg add "HKLM\zSYSTEM\Setup\LabConfig" /v "BypassCPUCheck" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
    reg add "HKLM\zSYSTEM\Setup\LabConfig" /v "BypassRAMCheck" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
    reg add "HKLM\zSYSTEM\Setup\LabConfig" /v "BypassDiskCheck" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
    reg add "HKLM\zSYSTEM\Setup\MoSetup" /v "AllowUpgradesWithUnsupportedTPMOrCPU" /t REG_DWORD /d "1" /f 2>&1 | Write-Log

    # Disable Unsupported Hardware Watermark
    reg add "HKLM\zDEFAULT\Control Panel\UnsupportedHardwareNotificationCache" /v "SV1" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
    reg add "HKLM\zDEFAULT\Control Panel\UnsupportedHardwareNotificationCache" /v "SV2" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
    reg add "HKLM\zNTUSER\Control Panel\UnsupportedHardwareNotificationCache" /v "SV1" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
    reg add "HKLM\zNTUSER\Control Panel\UnsupportedHardwareNotificationCache" /v "SV2" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
    reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" /v "HideUnsupportedHardwareNotifications" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
    # Clear upgrade failure records
    reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\CompatMarkers" /f 2>&1 | Write-Log
    reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Shared" /f 2>&1 | Write-Log
    reg delete "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\TargetVersionUpgradeExperienceIndicators" /f 2>&1 | Write-Log
    # Simulate meeting requirements
    reg add "HKLM\zSOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\HwReqChk" /v "HwReqChkVars" /t REG_MULTI_SZ /d "SQ_SecureBootCapable=TRUE\0SQ_SecureBootEnabled=TRUE\0SQ_TpmVersion=2\0SQ_RamMB=8192" /f 2>&1 | Write-Log
    # Set Upgrade Eligibility
    reg add "HKLM\zNTUSER\Software\Microsoft\PCHC" /v "UpgradeEligibility" /t REG_DWORD /d "1" /f 2>&1 | Write-Log

    # Remove appraiserres.dll and replace with blank file
    $apprdllPath = Join-Path -Path $destinationPath -ChildPath "sources\appraiserres.dll"
    Set-OwnAndRemove -Path "$apprdllPath" | Out-Null
    New-Item -Path $apprdllPath -ItemType File -Force 2>&1 | Write-Log
}
else {
    Write-Log -msg "TPM Bypass cancelled"
}

# Bring back user folders
if ($buildNumber -ge 22000) {
    if ($DoUserFoldersEnable) {
        Write-Status '..' "Restoring user folders..." -Color DarkGray

        reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{B4BFCC3A-DB2C-424C-B029-7FE99A87C641}" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{d3162b92-9365-467a-956b-92703aca08af}" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{088e3905-0323-4b02-9826-5d99428e115f}" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{3dfdf296-dbec-4fb4-81d1-6a3438bcf4de}" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{24ad3ad4-a569-4530-98e1-ab02f9417aa8}" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{f86fa3ab-70d2-4fc7-9c99-fcbf05467f3a}" /f 2>&1 | Write-Log

        reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{B4BFCC3A-DB2C-424C-B029-7FE99A87C641}" /v "HideIfEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{d3162b92-9365-467a-956b-92703aca08af}" /v "HideIfEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{088e3905-0323-4b02-9826-5d99428e115f}" /v "HideIfEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{3dfdf296-dbec-4fb4-81d1-6a3438bcf4de}" /v "HideIfEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{24ad3ad4-a569-4530-98e1-ab02f9417aa8}" /v "HideIfEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{f86fa3ab-70d2-4fc7-9c99-fcbf05467f3a}" /v "HideIfEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log

        reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{B4BFCC3A-DB2C-424C-B029-7FE99A87C641}" /v "HiddenByDefault" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{d3162b92-9365-467a-956b-92703aca08af}" /v "HiddenByDefault" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{088e3905-0323-4b02-9826-5d99428e115f}" /v "HiddenByDefault" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{3dfdf296-dbec-4fb4-81d1-6a3438bcf4de}" /v "HiddenByDefault" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{24ad3ad4-a569-4530-98e1-ab02f9417aa8}" /v "HiddenByDefault" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
        reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{f86fa3ab-70d2-4fc7-9c99-fcbf05467f3a}" /v "HiddenByDefault" /t REG_DWORD /d "0" /f 2>&1 | Write-Log

        Write-Status 'ok' "User folders restored" -Color Gray
        Write-Log -msg "User folders restored successfully"
    } else {
        Write-Log -msg "User folders restoration cancelled"
    }
}

Write-Status '..' "Unloading registry hives..." -Color DarkGray
Write-Log -msg "Unloading registry"
[GC]::Collect()
[GC]::WaitForPendingFinalizers()
reg unload HKLM\zCOMPONENTS 2>&1 | Write-Log
reg unload HKLM\zDEFAULT 2>&1 | Write-Log
reg unload HKLM\zNTUSER 2>&1 | Write-Log
reg unload HKLM\zSOFTWARE 2>&1 | Write-Log
reg unload HKLM\zSYSTEM 2>&1 | Write-Log
Write-Status 'ok' "Registry unloaded" -Color Gray

# Ensure parallel boot.wim servicing finished before driver integration or cleanup
if ($script:bootJob) {
    try {
        $null = Wait-Job -Job $script:bootJob
        $jobRes = Receive-Job -Job $script:bootJob -ErrorAction Stop | Select-Object -Last 1
        if ($jobRes -and $jobRes.Logs) {
            foreach ($line in $jobRes.Logs) { Write-Log -msg $line }
        }
        if ($jobRes -and $jobRes.Ok) {
            Write-Status 'ok' "boot.wim: $($jobRes.Status)" -Color Gray
            Write-Log -msg "Successfully modified boot.wim ($($jobRes.Status))"
            if ($jobRes.DismLog -and (Test-Path -Path $jobRes.DismLog)) {
                Remove-Item -Path $jobRes.DismLog -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
            }
        }
        else {
            Write-Status 'fail' "boot.wim update failed (check log)" -Color Red
            Write-Log -msg "Failed to modify boot.wim: $(if ($jobRes) { $jobRes.Error } else { 'no job result' })"
        }
    }
    catch {
        Write-Status 'fail' "boot.wim job failed (check log)" -Color Red
        Write-Log -msg "Failed to complete boot.wim job: $_"
    }
    finally {
        Remove-Job -Job $script:bootJob -Force -ErrorAction SilentlyContinue
        $script:bootJob = $null
    }
}

# Integrate Intel RST/VMD Drivers
if ($DoDriverIntegrate) {
    Write-Status 'step' "Intel RST/VMD Drivers" -Color White
    Write-Log -msg "Starting Intel RST/VMD driver integration"

    Test-InternetConnection | Out-Null

    $driverTempPath = "$env:SystemDrive\WIDTemp\drivers"
    $driverZipPath = "$driverTempPath\drivers.zip"
    $driverExtractPath = "$driverTempPath\extracted"
    $DriverURL = "https://github.com/itsNileshHere/Windows-ISO-Debloater/archive/refs/heads/main.zip"

    try {
        # Create temp directories
        New-Item -ItemType Directory -Path $driverTempPath -Force 2>&1 | Write-Log
        New-Item -ItemType Directory -Path $driverExtractPath -Force 2>&1 | Write-Log

        # Download drivers
        Write-Status '..' "Downloading drivers..." -Color DarkGray
        $ProgressPreference = 'SilentlyContinue'
        try {
            Invoke-WebRequest -Uri $DriverURL -OutFile $driverZipPath -UseBasicParsing -ErrorAction Stop
        }
        catch {
            Write-Status 'fail' "Failed to download drivers" -Color Red
            throw "Driver download failed: $_"
        }
        finally {
            $ProgressPreference = 'Continue'
        }

        # Verify download
        if (-not (Test-Path $driverZipPath)) {
            Write-Status 'fail' "Driver archive not found" -Color Red
            throw "Driver zip file not found at: $driverZipPath"
        }
        Write-Log -msg "Drivers downloaded to $driverZipPath"

        # Extract drivers
        Write-Status '..' "Extracting drivers..." -Color DarkGray
        try {
            Expand-Archive -Path $driverZipPath -DestinationPath $driverExtractPath -Force -ErrorAction Stop
        }
        catch {
            Write-Status 'fail' "Failed to extract drivers" -Color Red
            throw "Driver extraction failed: $_"
        }
        Write-Log -msg "Drivers extracted to $driverExtractPath"

        # Get and verify driver path
        $driverSourcePath = Join-Path $driverExtractPath "Windows-ISO-Debloater-main\Drivers"
        if (-not (Test-Path $driverSourcePath)) {
            Write-Status 'fail' "Driver folder missing in archive" -Color Red
            throw "Driver folder not found at: $driverSourcePath"
        }
        Write-Log -msg "Driver source path verified: $driverSourcePath"

        # Add drivers to install.wim
        Write-Status '..' "Adding drivers to install.wim..." -Color DarkGray
        Invoke-DismFailsafe { Add-WindowsDriver -Path $installMountDir -Driver $driverSourcePath -Recurse -ForceUnsigned -ErrorAction Stop } { & dism.exe "/image:$installMountDir" /Add-Driver "/driver:$driverSourcePath" /recurse /ForceUnsigned }
        Write-Log -msg "Drivers added to install.wim"

        # Add drivers to boot.wim
        Write-Status '..' "Adding drivers to boot.wim..." -Color DarkGray
        $bootWimPath = Join-Path $destinationPath "sources\boot.wim"
        $bootMountDir = "$env:SystemDrive\WIDTemp\mountdir\bootWIM"
        $bootSysHive = Join-Path $bootMountDir "Windows\System32\config\SYSTEM"
        $hasBootIndex2 = (Test-Path -Path $bootWimPath -PathType Leaf) -and [bool](@(Get-ImageIndex -ImagePath $bootWimPath) | Where-Object { $_ -and $_.Index -eq 2 })
        if (-not $hasBootIndex2) { throw "boot.wim index 2 not found at $bootWimPath" }
        $bootDriverMounted = $false
        $bootDriverCommitted = $false
        try {
            New-Item -ItemType Directory -Path $bootMountDir -Force 2>&1 | Write-Log
            Invoke-DismFailsafe { Mount-WindowsImage -ImagePath $bootWimPath -Index 2 -Path $bootMountDir -ErrorAction Stop } { & dism.exe /mount-image "/imagefile:$bootWimPath" /index:2 "/mountdir:$bootMountDir" }
            if (-not (Test-Path -Path $bootSysHive -PathType Leaf)) { throw "Failed to mount boot.wim index 2 for drivers" }
            $bootDriverMounted = $true
            Invoke-DismFailsafe { Add-WindowsDriver -Path $bootMountDir -Driver $driverSourcePath -Recurse -ForceUnsigned -ErrorAction Stop } { & dism.exe "/image:$bootMountDir" /Add-Driver "/driver:$driverSourcePath" /recurse /ForceUnsigned }
            Invoke-DismFailsafe { Dismount-WindowsImage -Path $bootMountDir -Save -ErrorAction Stop } { & dism.exe /unmount-image "/mountdir:$bootMountDir" /commit }
            if (Test-Path -Path $bootSysHive -PathType Leaf) { throw "boot.wim driver commit did not dismount $bootMountDir" }
            $bootDriverCommitted = $true
        }
        finally {
            if ($bootDriverMounted -and -not $bootDriverCommitted) {
                Invoke-DismFailsafe { Dismount-WindowsImage -Path $bootMountDir -Discard -ErrorAction Stop } { & dism.exe /unmount-image "/mountdir:$bootMountDir" /discard }
            }
            if (-not (Test-Path -Path $bootSysHive -PathType Leaf)) {
                Remove-Item -Path $bootMountDir -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
            }
        }

        Write-Log -msg "Drivers added to boot.wim"

        Write-Status 'ok' "Drivers integrated" -Color Gray
        Write-Log -msg "Driver integration completed"
    }
    catch {
        Write-Status 'warn' "Driver integration failed; skipped" -Color Yellow
        Write-Log -msg "Driver integration failed: $_"
    }
    finally {
        Remove-Item -Path $driverTempPath -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
    }
}
else {
    Write-Log -msg "Driver integration skipped"
}

# Unmounting and cleaning up the image
Write-Status 'step' "Finalize Image" -Color White
Write-Status '..' "Cleaning component store..." -Color DarkGray
Write-Log -msg "Cleaning up image"
Invoke-DismFailsafe {
    $repairCmd = Get-Command Repair-WindowsImage -ErrorAction SilentlyContinue
    if ($repairCmd -and $repairCmd.Parameters.ContainsKey('StartComponentCleanup')) {
        Repair-WindowsImage -Path $installMountDir -StartComponentCleanup -ResetBase
    } else {
        & dism.exe "/image:$installMountDir" /Cleanup-Image /StartComponentCleanup /ResetBase
    }
} {& dism.exe "/image:$installMountDir" /Cleanup-Image /StartComponentCleanup /ResetBase}

Write-Status '..' "Unmounting and committing install.wim..." -Color DarkGray
Write-Log -msg "Unmounting image"
try {
    Invoke-DismFailsafe { Dismount-WindowsImage -Path $installMountDir -Save -ErrorAction Stop } { & dism.exe /unmount-image "/mountdir:$installMountDir" /commit }
    if (Test-Path -Path (Join-Path $installMountDir "Windows")) {
        throw "Image is still mounted at $installMountDir"
    }
    Write-Status 'ok' "Image committed and unmounted" -Color Gray
    Write-Log -msg "Image unmounted successfully"
}
catch {
    Write-Status 'fail' "Failed to unmount image (check log)" -Color Red
    Write-Status 'info' "Close open folders in $installMountDir, then run:" -Color DarkGray
    Write-Status 'info' "Dismount-WindowsImage -Path $installMountDir -Discard" -Color Yellow
    Write-Log -msg "Failed to unmount image: $_"
    Pause
    Exit
}

Write-Log -msg "Exporting image"
$tempWimPath = "$destinationPath\sources\install_temp.wim"
$destImageName = if ($selectedImage.ImageName -and $selectedImage.ImageName -ne "<undefined>") { $selectedImage.ImageName } elseif ($winEdition) { $winEdition } else { "Windows" }
$exportSuccess = $false

if ($DoESDConvert) {
    Write-Status '..' "Compressing image (recovery)..." -Color DarkGray
    Write-Log -msg "Compressing image to esd"
    try {
        $process = Start-Process -FilePath "dism.exe" -ArgumentList "/Export-Image /SourceImageFile:`"$destinationPath\sources\install.wim`" /SourceIndex:$sourceIndex /DestinationImageFile:`"$tempWimPath`" /DestinationName:`"$destImageName`" /Compress:Recovery /CheckIntegrity" -Wait -NoNewWindow -PassThru
        if ($process.ExitCode -eq 0 -and (Test-Path $tempWimPath)) {
            $exportSuccess = $true
            Write-Status 'ok' "Compression completed" -Color Gray
            Write-Log -msg "Compression completed"
        } else {
            Write-Status 'fail' "Compression failed (exit $($process.ExitCode))" -Color Red
            Write-Log -msg "Compression failed with exit code: $($process.ExitCode)"
        }
    } catch {
        Write-Status 'fail' "Compression failed: $_" -Color Red
        Write-Log -msg "Compression failed with error: $_"
    }
}
else {
    Write-Status '..' "Exporting install.wim..." -Color DarkGray
    Write-Log -msg "Exporting image to wim"
    try {
        Invoke-DismFailsafe {Export-WindowsImage -SourceImagePath "$destinationPath\sources\install.wim" -SourceIndex $sourceIndex -DestinationImagePath $tempWimPath -DestinationName $destImageName -CompressionType Maximum -CheckIntegrity} {& dism.exe /Export-Image "/SourceImageFile:$destinationPath\sources\install.wim" "/SourceIndex:$sourceIndex" "/DestinationImageFile:$tempWimPath" "/DestinationName:$destImageName" /compress:max /CheckIntegrity}
        if (Test-Path $tempWimPath) {
            $exportSuccess = $true
            Write-Status 'ok' "Export completed" -Color Gray
            Write-Log -msg "Export completed successfully"
        } else {
            Write-Status 'fail' "Export failed - temp WIM not found" -Color Red
            Write-Log -msg "Export failed - temp WIM not found"
        }
    } catch {
        Write-Status 'fail' "Export failed: $_" -Color Red
        Write-Log -msg "Export failed with error: $_"
    }
}

if ($exportSuccess) {
    try {
        Remove-Item -Path "$destinationPath\sources\install.wim" -Force -ErrorAction Stop
        Move-Item -Path $tempWimPath -Destination "$destinationPath\sources\install.wim" -Force -ErrorAction Stop
        Write-Log -msg "WIM file successfully replaced"
    }
    catch {
        Write-Status 'fail' "Unable to replace install.wim (check log)" -Color Red
        Write-Log -msg "Failed to replace install.wim: $_"
        Pause
        Exit
    }
} else {
    Write-Status 'fail' "Unable to export modified WIM (check log)" -Color Red
    Write-Log -msg "WIM export failed, original WIM file preserved"
    Pause
    Exit
}

# Ensure exported WIM metadata is complete for Windows Setup
# Skip when ESD compression was used
if (-not $DoESDConvert) {
    try {
        Ensure-WimImageMetadata -WimPath "$destinationPath\sources\install.wim" -ImageIndex 1 -FallbackName $destImageName | Out-Null
    }
    catch {
        Write-Status 'warn' "WIM metadata check failed: $_" -Color Yellow
        Write-Log -msg "Warning: Ensure-WimImageMetadata failed: $_"
    }
}

# Verify the WIM file is accessible and valid
try {
    $wimPath = Get-WindowsImage -ImagePath "$destinationPath\sources\install.wim" -ErrorAction Stop
    if ($wimPath) {
        Write-Status 'ok' "WIM validated ($($wimPath.Count) image)" -Color Gray
        Write-Log -msg "WIM validation passed: $($wimPath.Count) images found"

        # Force a filesystem sync to ensure all changes are written to disk
        [System.IO.File]::OpenWrite("$destinationPath\sources\install.wim").Close()
        # Add a small delay to ensure file operations are complete
        Start-Sleep -Seconds 3
    } else {
        Write-Status 'warn' "WIM validation returned no images" -Color Yellow
        Write-Log -msg "WIM validation warning: No images returned"
    }
} catch {
    Write-Status 'fail' "WIM validation failed: $_" -Color Red
    Write-Log -msg "WIM validation failed: $_"
}

# Ensure sources directory is sanitized: remove temp/duplicate images
$sourcesDir = Join-Path -Path $destinationPath -ChildPath "sources"
$tempWim = Join-Path -Path $sourcesDir -ChildPath "install_temp.wim"
if (Test-Path $tempWim) { Remove-Item -Path $tempWim -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log }
if ((Test-Path "$sourcesDir\install.wim") -and (Test-Path "$sourcesDir\install.esd")) {
    Write-Log -msg "Both install.wim and install.esd found in sources. Removing duplicate to prevent oversized ISO."
    Remove-Item -Path "$sourcesDir\install.esd" -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
}

Write-Log -msg "Checking required files"
if ($outputISO) {
    $ISOFileName = [System.IO.Path]::GetFileNameWithoutExtension($outputISO)
    $ISOFileName = ($ISOFileName -replace '[<>:"/\\|?*\x00-\x1F\s]', '').Trim()
} else {
    do {
        Write-Host ""
        Write-Status '?' "Enter the name for the ISO file (without extension): " -NoNewline
        $ISOFileName = Read-Host

        # Remove invalid characters
        $ISOFileName = ($ISOFileName -replace '[<>:"/\\|?*\x00-\x1F\s]', '').Trim()
        if ([string]::IsNullOrWhiteSpace($ISOFileName)) {
            Write-Status 'warn' "Filename is empty or invalid." -Color Yellow
        }
    } while ([string]::IsNullOrWhiteSpace($ISOFileName))
}
$ISOFile = Join-Path -Path $scriptDirectory -ChildPath "$ISOFileName.iso"
Write-Log -msg "ISO file name set to: $ISOFileName.iso"

if ($DoUseOscdimg) {
    if (-not (Test-Path -Path $Oscdimg)) {
        Write-Log -msg "Oscdimg.exe not found at '$Oscdimg'"
        Write-Status 'warn' "oscdimg.exe not found; downloading..." -Color Yellow

        Test-InternetConnection | Out-Null

        # Downloading Oscdimg.exe
        # Courtesy: https://github.com/p0w3rsh3ll/ADK
        $ADKfolder = "$scriptDirectory\ADKDownload"
        $CabFileName = "5d984200acbde182fd99cbfbe9bad133.cab"
        $ExtractedFileName = "fil720cc132fbb53f3bed2e525eb77bdbc1"

        New-Item -ItemType Directory -Path $OscdimgPath -Force 2>&1 | Write-Log
        New-Item -ItemType Directory -Path $ADKfolder -Force 2>&1 | Write-Log

        # Resolve the URL
        $RedirectResponse = Invoke-WebRequest -Uri "https://go.microsoft.com/fwlink/?linkid=2290227" -MaximumRedirection 0 -UseBasicParsing -ErrorAction SilentlyContinue
        if ($RedirectResponse.StatusCode -eq 302) {
            $BaseURL = $RedirectResponse.Headers.Location.TrimEnd('/') + "/"
            $CabURL = "$BaseURL`Installers/$CabFileName"
            $CabFilePath = "$ADKfolder\$CabFileName"

            Write-Log -msg "Downloading CAB file from: $CabURL"
            Invoke-WebRequest -Uri $CabURL -OutFile $CabFilePath -UseBasicParsing

            # Extract the CAB file
            Write-Log -msg "Extracting CAB file..."
            expand.exe -F:* $CabFilePath $ADKfolder 2>&1 | Write-Log

            # Move the required file
            $ExtractedFilePath = "$ADKfolder\$ExtractedFileName"
            $FinalFilePath = "$OscdimgPath\oscdimg.exe"

            if (Test-Path $ExtractedFilePath) {
                Move-Item -Path $ExtractedFilePath -Destination $FinalFilePath -Force 2>&1 | Write-Log
                Write-Status 'ok' "oscdimg.exe downloaded" -Color Gray
                Write-Log -msg "Oscdimg.exe successfully placed in: $OscdimgPath"
            }
            else {
                Write-Log -msg "Error: Extracted file not found!"
            }
        }
        else {
            Write-Status 'fail' "Failed to download oscdimg.exe" -Color Red
            Write-Log -msg "Failed to resolve ADK download link. HTTP Status: $($RedirectResponse.StatusCode)"
            Remove-TempFiles
            Pause
            Exit
        }
    }

    # Generate ISO
    Write-Status 'step' "Build ISO" -Color White
    Write-Status '..' "Generating $ISOFileName.iso with oscdimg..." -Color DarkGray
    Write-Log -msg "Generating ISO using OSCDIMG"
    try {
        $etfsbootPath = "$destinationPath\boot\etfsboot.com"
        $efisysPath = "$destinationPath\efi\Microsoft\boot\efisys.bin"
        $bootData = "2#p0,e,b`"$etfsbootPath`"#pEF,e,b`"$efisysPath`""
        Write-Log -msg "Boot data set: $bootData"

        $oscdimgArgs = @(
            "-bootdata:$bootData",
            "-m",               # Ignore maximum size limit
            "-o",               # Optimize for space
            "-h",               # Show hidden files
            "-u2",              # UDF 2.0
            "-udfver102",       # UDF version 1.02
            "-l$ISOFileName",   # Set volume label
            "`"$destinationPath`"",
            "`"$ISOFile`""
        )

        Write-Log -msg "OSCDIMG command: $Oscdimg $($oscdimgArgs -join ' ')"
        $oscdimgProcess = Start-Process -FilePath "$Oscdimg" -ArgumentList $oscdimgArgs -PassThru -Wait -NoNewWindow

        if ($oscdimgProcess.ExitCode -eq 0) {
            Write-Status 'ok' "ISO built" -Color Gray
            Write-Log -msg "ISO successfully created with exit code 0"
        } else {
            Write-Status 'warn' "oscdimg exited with code $($oscdimgProcess.ExitCode)" -Color Yellow
            Write-Log -msg "OSCDIMG exited with code: $($oscdimgProcess.ExitCode)"
        }
    }
    catch {
        Write-Log -msg "Failed to generate ISO with exit code: $_"
    }
}
else {
    Write-Status 'step' "Build ISO" -Color White
    Write-Status '..' "Preparing $ISOFileName.iso (IMAPI2)..." -Color DarkGray
    Write-Log -msg "Preparing ISO creation"

    # ISOWriter class
    # More Here: https://learn.microsoft.com/en-us/windows/win32/api/_imapi/
    if (!('ISOWriter' -as [Type])) {
        Add-Type -TypeDefinition @'
        using System;
        using System.Runtime.InteropServices;
        using System.Runtime.InteropServices.ComTypes;

        public class ISOWriter {
            [DllImport("shlwapi.dll", CharSet = CharSet.Unicode, ExactSpelling = true, PreserveSig = false)]
            private static extern void SHCreateStreamOnFileEx(string fileName, uint mode, uint attributes, bool create, IStream streamNull, out IStream stream);
            public static bool Create(string filePath, ref object imageStream, int blockSize, int totalBlocks) {IStream resultStream = (IStream)imageStream, imageFile; SHCreateStreamOnFileEx(filePath, 0x1001, 0x80, true, null, out imageFile); const int bufferSize = 1024; int remainingBlocks = totalBlocks;
                while (remainingBlocks > 0) { int blocksToWrite = Math.Min(remainingBlocks, bufferSize); resultStream.CopyTo(imageFile, blocksToWrite * blockSize, IntPtr.Zero, IntPtr.Zero); remainingBlocks -= blocksToWrite;}
                imageFile.Commit(0);
                return true;}
        }
'@
    }

    try {
        $comObjects = @()

        # Initialize boot configuration
        $bootStream = New-Object -ComObject ADODB.Stream -Property @{ Type = 1 }
        $comObjects += $bootStream
        $bootStream.Open()
        $bootStream.LoadFromFile("$destinationPath\efi\Microsoft\boot\efisys.bin")
        # $bootStream.LoadFromFile("$destinationPath\efi\Microsoft\boot\efisys_noprompt.bin")

        # Configure boot and filesystem
        $bootOptions = New-Object -ComObject IMAPI2FS.BootOptions -Property @{
            PlatformId = 0xEF
            Manufacturer = "Microsoft"
            Emulation = 0
        }
        $comObjects += $bootOptions
        $bootOptions.AssignBootImage($bootStream)

        $FSImage = New-Object -ComObject IMAPI2FS.MsftFileSystemImage -Property @{
            FileSystemsToCreate = 4
            UDFRevision = 0x102
            FreeMediaBlocks = 0
            VolumeName = $ISOFileName
        }
        $comObjects += $FSImage

        Write-Log -msg "Creating ISO structure"
        $FSImage.Root.AddTree($destinationPath, $false)
        $FSImage.BootImageOptions = $bootOptions

        Write-Status '..' "Writing $ISOFileName.iso..." -Color DarkGray
        Write-Log -msg "Generating ISO using ISOWriter"
        $resultImage = $FSImage.CreateResultImage()
        $comObjects += $resultImage

        [ISOWriter]::Create($ISOFile, [ref]$resultImage.ImageStream, $resultImage.BlockSize, $resultImage.TotalBlocks) | Out-Null

        if ((Get-Item $ISOFile).Length -eq ($resultImage.BlockSize * $resultImage.TotalBlocks)) {
            Write-Log -msg "ISO successfully created at: $ISOFile"
        }
    }
    catch {
        Write-Log -msg "ISO creation failed: $_" -Type Error
    }
    finally {
        foreach ($obj in $comObjects) {
            if ($obj) {
                while ([Runtime.InteropServices.Marshal]::ReleaseComObject($obj) -gt 0) { }
            }
        }
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        Write-Status 'ok' "ISO built" -Color Gray
    }
}

# ISO verification
if (Test-Path -Path $ISOFile) {
    try {
        $verifyMntResult = Mount-DiskImage -ImagePath "$ISOFile" -PassThru
        $verifyDrive = ($verifyMntResult | Get-Volume).DriveLetter
        $isoMountPoint = "${verifyDrive}:\"
        $reqFiles = @("sources\install.wim", "sources\boot.wim", "boot\bcd", "boot\boot.sdi", "bootmgr", "bootmgr.efi", "efi\microsoft\boot\efisys.bin")
        $missingFiles = $reqFiles | Where-Object { -not (Test-Path (Join-Path $isoMountPoint $_)) }

        Dismount-DiskImage -ImagePath "$ISOFile" 2>&1 | Write-Log

        if ($missingFiles) {
            Write-Status 'fail' "Created ISO is missing critical files" -Color Red
            Write-Log -msg "ISO verification failed - missing files: $($missingFiles -join ', ')"
        }
        else {
            $isoSizeGB = [Math]::Round(((Get-Item $ISOFile).Length / 1GB), 2)
            Write-Status 'step' "Complete" -Color White
            Write-Status 'ok' "$ISOFile  ($isoSizeGB GB)" -Color Green
            Write-Status 'skip' "Log: $logFilePath" -Color DarkGray
            Write-Log -msg "ISO verification successful"
        }
    }
    catch {
        Write-Status 'warn' "Unable to verify ISO integrity" -Color Yellow
        Write-Log -msg "Failed to verify ISO: $_"
    }
} else {
    Write-Status 'fail' "ISO file was not created" -Color Red
    Write-Log -msg "ISO file wasn't created"
}

# Remove temporary files
Write-Log -msg "Removing temporary files"
try {
    Remove-TempFiles
}
catch {
    Write-Log -msg "Failed to remove temporary files: $_"
}
finally {
    Write-Log -msg "Script completed"
}

Write-Host
Pause