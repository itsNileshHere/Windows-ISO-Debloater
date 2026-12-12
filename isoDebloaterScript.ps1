# Windows ISO Debloater
# Author: itsNileshHere
# Date: 2023-11-21
# Description: PowerShell script for customizing Windows installation media.

param(
    [switch]$noPrompt,
    [string]$isoPath = "",
    [string]$winEdition = "",
    [string]$outputISO = "",
    [ValidateSet("yes", "no")]$useDISM = "",
    [ValidateSet("yes", "no")]$OptimizeMount = "",
    [ValidateSet("yes", "no")]$DisableAutoUpdate = "",
    [ValidateSet("yes", "no")]$NetherlandsRegion = "",
    [ValidateSet("yes", "no")]$AppxRemove = "",
    [ValidateSet("Recommended", "Interactive", "CustomProfile")]$AppxMode = "",
    [string]$AppxProfilePath = "",
    [ValidateSet("yes", "no")]$CapabilitiesRemove = "",
    [ValidateSet("Recommended", "Interactive", "CustomProfile")]$CapabilitiesMode = "",
    [string]$CapabilitiesProfilePath = "",
    [ValidateSet("yes", "no")]$WindowsPackagesRemove = "",
    [ValidateSet("Recommended", "Interactive", "CustomProfile")]$WindowsPackagesMode = "",
    [string]$WindowsPackagesProfilePath = "",
    [ValidateSet("yes", "no")]$AIRemove = "",
    [ValidateSet("yes", "no")]$TPMBypass = "",
    [ValidateSet("yes", "no")]$DisableDeviceEncryption = "",
    [ValidateSet("yes", "no")]$UserFoldersEnable = "",
    [ValidateSet("yes", "no")]$DriverIntegrate = "",
    [ValidateSet("yes", "no")]$ESDConvert = "",
    [ValidateSet("yes", "no")]$useOscdimg = "",
    [ValidateSet("ISO", "WIMOnly")][string]$BuildMode,
    [string]$WimOutputPath = ""
)

$buildModeWasSpecified = $PSBoundParameters.ContainsKey('BuildMode')
if (-not $buildModeWasSpecified) {
    # ISO remains the default for -NoPrompt and until an interactive choice is made.
    $BuildMode = "ISO"
}

# If -noPrompt is used, ensure required parameters are provided
if ($noPrompt) {
    $requiredParameters = @("isoPath", "winEdition")
    if ($BuildMode -eq "ISO") { $requiredParameters += "outputISO" }
    $missing = $requiredParameters | Where-Object { [string]::IsNullOrWhiteSpace((Get-Variable $_).Value) }
    if ($missing) { Write-Error "When using -noPrompt, these parameters are required: $($missing -join ', ')"; Exit 1 }
    if ($AppxMode -eq "Interactive" -and $AppxRemove -ne "no") {
        Write-Error "-AppxMode Interactive cannot be used with -noPrompt."
        Exit 1
    }
    if ($AppxMode -eq "CustomProfile" -and $AppxRemove -ne "no" -and [string]::IsNullOrWhiteSpace($AppxProfilePath)) {
        Write-Error "-AppxProfilePath is required when -AppxMode CustomProfile is used with -noPrompt."
        Exit 1
    }
    if ($CapabilitiesMode -eq "Interactive" -and $CapabilitiesRemove -ne "no") {
        Write-Error "-CapabilitiesMode Interactive cannot be used with -noPrompt."
        Exit 1
    }
    if ($CapabilitiesMode -eq "CustomProfile" -and $CapabilitiesRemove -ne "no" -and [string]::IsNullOrWhiteSpace($CapabilitiesProfilePath)) {
        Write-Error "-CapabilitiesProfilePath is required when -CapabilitiesMode CustomProfile is used with -noPrompt."
        Exit 1
    }
    if ($WindowsPackagesMode -eq "Interactive" -and $WindowsPackagesRemove -eq "yes") {
        Write-Error "-WindowsPackagesMode Interactive cannot be used with -noPrompt."
        Exit 1
    }
    if ($WindowsPackagesMode -eq "CustomProfile" -and $WindowsPackagesRemove -eq "yes" -and [string]::IsNullOrWhiteSpace($WindowsPackagesProfilePath)) {
        Write-Error "-WindowsPackagesProfilePath is required when -WindowsPackagesMode CustomProfile is used with -noPrompt."
        Exit 1
    }
}
if ($AppxProfilePath -and $AppxMode -and $AppxMode -ne "CustomProfile") {
    Write-Error "-AppxProfilePath can only be used with -AppxMode CustomProfile."
    Exit 1
}
if ($CapabilitiesProfilePath -and $CapabilitiesMode -and $CapabilitiesMode -ne "CustomProfile") {
    Write-Error "-CapabilitiesProfilePath can only be used with -CapabilitiesMode CustomProfile."
    Exit 1
}
if ($WindowsPackagesProfilePath -and $WindowsPackagesMode -and $WindowsPackagesMode -ne "CustomProfile") {
    Write-Error "-WindowsPackagesProfilePath can only be used with -WindowsPackagesMode CustomProfile."
    Exit 1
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
        $outputDirectory = Split-Path -Path $outputISO -Parent
        if (-not [string]::IsNullOrWhiteSpace($outputDirectory)) {
            $outputISO = Join-Path -Path (Get-Location).Path -ChildPath $outputISO
            $outputISO = [System.IO.Path]::GetFullPath($outputISO)
        }
    }
    if ($WimOutputPath -and -not [System.IO.Path]::IsPathRooted($WimOutputPath)) {
        $WimOutputPath = [System.IO.Path]::GetFullPath((Join-Path -Path (Get-Location).Path -ChildPath $WimOutputPath))
    }
    if ($AppxProfilePath -and -not [System.IO.Path]::IsPathRooted($AppxProfilePath)) {
        $AppxProfilePath = [System.IO.Path]::GetFullPath((Join-Path -Path (Get-Location).Path -ChildPath $AppxProfilePath))
    }
    if ($CapabilitiesProfilePath -and -not [System.IO.Path]::IsPathRooted($CapabilitiesProfilePath)) {
        $CapabilitiesProfilePath = [System.IO.Path]::GetFullPath((Join-Path -Path (Get-Location).Path -ChildPath $CapabilitiesProfilePath))
    }
    if ($WindowsPackagesProfilePath -and -not [System.IO.Path]::IsPathRooted($WindowsPackagesProfilePath)) {
        $WindowsPackagesProfilePath = [System.IO.Path]::GetFullPath((Join-Path -Path (Get-Location).Path -ChildPath $WindowsPackagesProfilePath))
    }

    $params = @()
    $PSBoundParameters.GetEnumerator() | ForEach-Object {
        if ($_.Value -is [switch] -and $_.Value) { $params += "-$($_.Key)" }
        elseif ($_.Value -is [string] -and $_.Value) {
            # Use resolved paths for isoPath and outputISO
            if ($_.Key -eq 'isoPath' -and $isoPath) { $params += "-$($_.Key)", "`"$isoPath`"" }
            elseif ($_.Key -eq 'outputISO' -and $outputISO) { $params += "-$($_.Key)", "`"$outputISO`"" }
            elseif ($_.Key -eq 'WimOutputPath' -and $WimOutputPath) { $params += "-$($_.Key)", "`"$WimOutputPath`"" }
            elseif ($_.Key -eq 'AppxProfilePath' -and $AppxProfilePath) { $params += "-$($_.Key)", "`"$AppxProfilePath`"" }
            elseif ($_.Key -eq 'CapabilitiesProfilePath' -and $CapabilitiesProfilePath) { $params += "-$($_.Key)", "`"$CapabilitiesProfilePath`"" }
            elseif ($_.Key -eq 'WindowsPackagesProfilePath' -and $WindowsPackagesProfilePath) { $params += "-$($_.Key)", "`"$WindowsPackagesProfilePath`"" }
            else { $params += "-$($_.Key)", "`"$($_.Value)`"" }
        }
    }
    $argss = "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Path)`" $($params -join ' ')"
    if (Get-Command wt -ErrorAction SilentlyContinue) { Start-Process wt "PowerShell $argss" -Verb RunAs }
    else { Start-Process PowerShell $argss -Verb RunAs }
    Exit
}
$asciiArt = @"
 _       ___           __                      _________ ____     ____       __    __            __
| |     / (_)___  ____/ /___ _      _______   /  _/ ___// __ \   / __ \___  / /_  / /___  ____ _/ /____  _____
| | /| / / / __ \/ __  / __ \ | /| / / ___/   / / \__ \/ / / /  / / / / _ \/ __ \/ / __ \/ __ `/ __/ _ \/ ___/
| |/ |/ / / / / / /_/ / /_/ / |/ |/ (__  )  _/ / ___/ / /_/ /  / /_/ /  __/ /_/ / / /_/ / /_/ / /_/  __/ /
|__/|__/_/_/ /_/\__,_/\____/|__/|__/____/  /___//____/\____/  /_____/\___/_.___/_/\____/\__,_/\__/\___/_/
                                                                                        -By itsNileshHere
"@

Write-Host $asciiArt -ForegroundColor Cyan
Start-Sleep -Milliseconds 1000
Write-Host "Starting Windows ISO Debloater Script..." -ForegroundColor Green
Start-Sleep -Milliseconds 800
Write-Host "`n*Important Notes: " -ForegroundColor Yellow
Write-Host "  1. Some prompts will appear during the process."
Write-Host "  2. Administrative privileges are required to run this script."
Write-Host "  3. Review the script beforehand to understand its actions."
Write-Host "  4. AppX, Windows capabilities, and Windows packages support independent keep-profile workflows."
Write-Host "  5. Select the ISO to proceed."
Start-Sleep -Milliseconds 800

# Select the build mode after the banner and introductory notes, before ISO-only modules are loaded.
if (-not $buildModeWasSpecified -and -not $noPrompt) {
    while ($true) {
        $buildModeAnswer = (Read-Host "Would you like to build only .wim (no full .iso) (y/N) ?").Trim()
        if ([string]::IsNullOrWhiteSpace($buildModeAnswer) -or $buildModeAnswer -match '^[Nn]['Out-File:Encoding'] = 'utf8'
$PSDefaultParameterValues['*:Encoding'] = 'utf8'
$scriptDirectory = "$PSScriptRoot"
if ([string]::IsNullOrWhiteSpace($scriptDirectory)) { $scriptDirectory = (Get-Location).Path }

# Temporary workspace and logs
$script:WIDRoot = Join-Path -Path $env:TEMP -ChildPath 'WID'
$script:WorkRoot = Join-Path -Path $script:WIDRoot -ChildPath 'Work'
$script:ImageMountRoot = 'C:\WIDmnt'
$script:LogRoot = Join-Path -Path $script:WIDRoot -ChildPath 'Logs'

New-Item -ItemType Directory -Path $script:LogRoot -Force -ErrorAction Stop |
    Out-Null

$runId = "$(Get-Date -Format 'yyyyMMdd_HHmmss')_$([guid]::NewGuid().ToString('N'))"
$logFilePath = Join-Path -Path $script:LogRoot -ChildPath "script_log_$runId.txt"
$transcript = Join-Path -Path $script:LogRoot -ChildPath "transcript_$runId.txt"

Start-Transcript $transcript -Append -ErrorAction SilentlyContinue 2>&1 | Out-Null

# Get system information
$osInfo = Get-WmiObject -Class Win32_OperatingSystem
$logEntry = @"
$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') - Script started
- Launched As: $((Get-CimInstance Win32_Process -Filter "ProcessId = $PID").CommandLine)
- Build Mode: $BuildMode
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
            $lines = @($content -split '\n' | Where-Object { $_.Trim() })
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


# Resolve Windows ADK tools through dedicated modules.
$script:dismResolverModule = Join-Path -Path $PSScriptRoot -ChildPath 'Modules\DismResolver\DismResolver.psm1'
$script:oscdimgResolverModule = Join-Path -Path $PSScriptRoot -ChildPath 'Modules\OscdimgResolver\OscdimgResolver.psm1'
$script:imageServicingModule = Join-Path -Path $PSScriptRoot -ChildPath 'Modules\ImageServicing\ImageServicing.psm1'

$requiredModules = @($script:dismResolverModule, $script:imageServicingModule)
if ($BuildMode -eq "ISO") {
    $requiredModules += $script:oscdimgResolverModule
}

foreach ($modulePath in $requiredModules) {
    if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) {
        throw "Required module was not found: '$modulePath'."
    }
}

Import-Module -Name $script:dismResolverModule -Force -ErrorAction Stop
if ($BuildMode -eq "ISO") {
    Import-Module -Name $script:oscdimgResolverModule -Force -ErrorAction Stop
}
Import-Module -Name $script:imageServicingModule -Force -ErrorAction Stop

# Resolve the preferred native DISM executable once, before any DISM calls.
$script:DismSelection = Resolve-PreferredDismPath
$script:NativeDismPath = $script:DismSelection.Path

Write-Host ("Selected native DISM: {0} ({1}, {2})" -f $script:NativeDismPath, $script:DismSelection.Version, $script:DismSelection.Source) -ForegroundColor Cyan
Write-Log -msg ("Selected native DISM: {0} | Version: {1} | Source: {2}" -f $script:NativeDismPath, $script:DismSelection.Version, $script:DismSelection.Source)
Write-Log -msg ("Inbox DISM: {0} | Version: {1}" -f $script:DismSelection.SystemPath, $script:DismSelection.SystemVersion)
foreach ($candidate in $script:DismSelection.AdkCandidates) {
    Write-Log -msg ("Detected ADK DISM: {0} | Version: {1} | Architecture: {2}" -f $candidate.Path, $candidate.Version, $candidate.Architecture)
}

function Initialize-WorkDirectory {
    [CmdletBinding()]
    param()

    Write-Host "Checking DISM mount state..." -ForegroundColor Cyan
    Write-Log -msg "Checking DISM mount state"

        Assert-WIDMountState -DismPath $script:NativeDismPath -NoRegisteredMounts | Out-Null
    Write-Log -msg "DISM mount state verified: no registered image mounts"

    # Never reuse or delete a pre-existing C:\WIDmnt directory. Its contents
    # may belong to a stale or unrelated servicing operation.
    if (Test-Path -LiteralPath $script:ImageMountRoot) {
        $mountRootItem = Get-Item -LiteralPath $script:ImageMountRoot -Force -ErrorAction Stop
        if ($mountRootItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            throw "'$script:ImageMountRoot' is a reparse point. Manual inspection is required."
        }
        throw "'$script:ImageMountRoot' already exists. Inspect it and remove it manually before running this script."
    }

    $workRoot = [System.IO.Path]::GetFullPath($script:WorkRoot).TrimEnd('\')

    if (Test-Path -LiteralPath $workRoot) {
        Write-Host "Existing WID temporary workspace found." -ForegroundColor Yellow
        Write-Log -msg "Existing temporary workspace found: $workRoot"

        $workspaceItem = Get-Item -LiteralPath $workRoot -Force -ErrorAction Stop
        if ($workspaceItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            throw "WID temporary workspace is a reparse point. Refusing to modify it."
        }

        Write-Host "Removing previous temporary files..." -ForegroundColor Yellow
        Remove-Item -LiteralPath $workRoot -Recurse -Force -ErrorAction Stop
        Write-Log -msg "Previous temporary workspace removed"
    }

    New-Item -ItemType Directory -Path $workRoot -ErrorAction Stop | Out-Null
    New-Item -ItemType Directory -Path $script:ImageMountRoot -ErrorAction Stop | Out-Null

    Write-Host "Temporary workspace initialized: $workRoot" -ForegroundColor Green
    Write-Host "Physical image mount directory initialized: $script:ImageMountRoot" -ForegroundColor Green
    Write-Log -msg "Temporary workspace initialized: $workRoot"
    Write-Log -msg "Physical image mount directory initialized: $script:ImageMountRoot"
}


# Confirmation Function
function Get-Confirmation {
    param([string]$Question, [bool]$DefaultValue = $true, [string]$Description = "")
    $defaultText = if ($DefaultValue) { "Y" } else { "N" }
    $optionsText = if ($DefaultValue) { "Y/n" } else { "y/N" }
    do {
        Write-Host "$Question" -ForegroundColor Cyan -NoNewline
        if ($Description) { Write-Host " - $Description" -ForegroundColor DarkGray -NoNewline }
        Write-Host " ($optionsText): " -ForegroundColor White -NoNewline
        $answer = Read-Host
        if ([string]::IsNullOrWhiteSpace($answer)) {
            Write-Host "Using default: $defaultText" -ForegroundColor Yellow
            return $DefaultValue
        }
        $answer = $answer.ToUpper()
        if ($answer -eq 'Y') { return $true }
        if ($answer -eq 'N') { return $false }
        Write-Warning "Invalid input. Enter 'Y' for Yes, 'N' for No, or Enter for default ($defaultText)."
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
    Remove-WIDMountDirectory -MountPath $script:ImageMountRoot -DismPath $script:NativeDismPath

    if (Test-Path -LiteralPath $script:WorkRoot) {
        if ($script:PreserveWimPath -and (Test-Path -LiteralPath $script:PreserveWimPath -PathType Leaf)) {
            $preservePath = [System.IO.Path]::GetFullPath($script:PreserveWimPath)
            $stagingRoot = [System.IO.Path]::GetFullPath((Join-Path -Path $script:WorkRoot -ChildPath 'winlite'))
            $sourcesRoot = [System.IO.Path]::GetFullPath((Join-Path -Path $stagingRoot -ChildPath 'sources'))
            $expectedWimPath = [System.IO.Path]::GetFullPath((Join-Path -Path $sourcesRoot -ChildPath 'install.wim'))

            if ($preservePath -ine $expectedWimPath) {
                throw "Refusing to preserve a WIM outside the expected WIM-only workspace: '$preservePath'."
            }

            foreach ($item in @(Get-ChildItem -LiteralPath $script:WorkRoot -Force -ErrorAction Stop)) {
                if ($item.FullName -ine $stagingRoot) {
                    Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop
                }
            }
            foreach ($item in @(Get-ChildItem -LiteralPath $stagingRoot -Force -ErrorAction Stop)) {
                if ($item.FullName -ine $sourcesRoot) {
                    Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop
                }
            }
            foreach ($item in @(Get-ChildItem -LiteralPath $sourcesRoot -Force -ErrorAction Stop)) {
                if ($item.FullName -ine $preservePath) {
                    Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop
                }
            }

            Write-Log -msg "Temporary workspace cleaned; validated WIM retained at: $preservePath"
        }
        else {
            Remove-Item -LiteralPath $script:WorkRoot -Recurse -Force -ErrorAction Stop
            Write-Log -msg "Temporary workspace removed: $script:WorkRoot"
        }
    }

    Stop-Transcript 2>&1 | Write-Log
    $content = Get-Content $transcript | Where-Object { $_ -notmatch "^(Windows PowerShell transcript|Start time:|Username:|RunAs User:|Configuration|Host Application:|Process ID:|PS[A-Z]|BuildVersion:|CLRVersion:|WSManStackVersion:|SerializationVersion:|Transcript started|PS C:\\|^\*{10,}|End time:)" -and $_.Trim() }
    Add-Content $logFilePath -Value ("\n" + "="*50 + "\nTerminal Snapshot - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" + "\n" + "="*50 + "\n" + ($content -join "\n"))
    Remove-Item $transcript -Force -ErrorAction SilentlyContinue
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
        Write-Host "Internet connection not available, Trying in $retryDelay seconds..."
        Start-Sleep -Seconds $retryDelay
    }
    Write-Host "`nInternet connection not available after $maxAttempts attempts." -ForegroundColor Red
    Write-Host "A working internet connection is required to download optional build resources."
    Write-Host "Check your connection and try again."

    while ($true) {
        $internetChoice = Read-Host -Prompt "`nPress 't' to try again or 'q' to quit"
        switch ($internetChoice.ToLower()) {
            't' { return Test-InternetConnection @PSBoundParameters }
            'q' {
                Remove-TempFiles
                Exit
            }
            default { Write-Host "Invalid input. Enter 't' or 'q'." }
        }
    }
}

# Image Info Function
function Get-WimDetails {
    param ( [Parameter(Mandatory = $true)][string]$MountPath )
    try {
        $imageDetails = Get-WIDImageDetails -MountPath $MountPath -DismPath $script:NativeDismPath
        Write-Log -msg "Retrieved offline image details for '$MountPath': Build $($imageDetails.BuildNumber), language $($imageDetails.Language)"
        return $imageDetails
    }
    catch {
        Write-Host "Failed to get WIM info: $($_.Exception.Message)" -ForegroundColor Red
        return $null
    }
}

# Get Image Index Function
function Get-ImageIndex {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$ImagePath
    )

    try {
        # Use structured objects instead of parsing localized native DISM output.
        # This avoids host-dependent code-page decoding differences in Windows PowerShell and pwsh.
        $imageInfo = @(Get-WIDImageInfo -ImagePath $ImagePath)

        if ($imageInfo.Count -eq 0) {
            throw "No images were found in: $ImagePath"
        }

        $images = @(
            foreach ($image in $imageInfo) {
                if ($null -eq $image.ImageIndex -or [string]::IsNullOrWhiteSpace([string]$image.ImageName)) {
                    throw "ImageServicing returned incomplete image metadata for: $ImagePath"
                }

                [PSCustomObject]@{
                    Index = [int]$image.ImageIndex
                    ImageName = [string]$image.ImageName
                }
            }
        )

        Write-Log -msg "Retrieved $($images.Count) image(s) from '$ImagePath' through ImageServicing"
        return $images
    }
    catch {
        Write-Log -msg "Failed to get image information through ImageServicing: $($_.Exception.Message)"
        return $null
    }
}

# Resolve the requested image edition or validate the interactively entered index.
function Resolve-ImageIndex {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]]$Images,

        [string]$Edition,

        [Parameter(Mandatory = $true)]
        [string]$Prompt
    )

    $availableImages = ($Images | ForEach-Object { "$($_.Index). $($_.ImageName)" }) -join "; "

    if (-not [string]::IsNullOrWhiteSpace($Edition)) {
        $matchedImages = @($Images | Where-Object { $_.ImageName -ieq $Edition })
        if ($matchedImages.Count -eq 1) {
            return [int]$matchedImages[0].Index
        }

        $reason = if ($matchedImages.Count -eq 0) { "was not found" } else { "matches multiple images" }
        throw "Requested Windows edition '$Edition' $reason. Available images: $availableImages"
    }

    $availableIndexes = ($Images | ForEach-Object { [string]$_.Index }) -join ", "
    while ($true) {
        $indexInput = Read-Host -Prompt $Prompt
        $parsedIndex = 0

        if ([int]::TryParse([string]$indexInput, [ref]$parsedIndex)) {
            $matchedImages = @($Images | Where-Object { [int]$_.Index -eq $parsedIndex })
            if ($matchedImages.Count -eq 1) {
                return [int]$matchedImages[0].Index
            }
        }

        Write-Warning "Invalid image index. Available indices: $availableIndexes"
    }
}

if ($BuildMode -eq "ISO") {
    # Resolve Oscdimg from installed Windows ADK; retain the workspace copy/download as fallback.
    $script:OscdimgSelection = Resolve-PreferredOscdimgPath
    $OscdimgDownloadPath = Join-Path -Path $script:WorkRoot -ChildPath 'Tools\oscdimg.exe'
    $Oscdimg = $OscdimgDownloadPath
    
    if ($script:OscdimgSelection) {
        $Oscdimg = $script:OscdimgSelection.Path
        Write-Host ("Selected OSCDIMG: {0} ({1})" -f $Oscdimg, $script:OscdimgSelection.Source) -ForegroundColor Cyan
        Write-Log -msg ("Selected OSCDIMG: {0} | Version: {1} | Architecture: {2} | Source: {3}" -f $Oscdimg, $script:OscdimgSelection.Version, $script:OscdimgSelection.Architecture, $script:OscdimgSelection.Source)
    
        foreach ($candidate in $script:OscdimgSelection.Candidates) {
            Write-Log -msg ("Detected ADK OSCDIMG: {0} | Version: {1} | Architecture: {2}" -f $candidate.Path, $candidate.Version, $candidate.Architecture)
        }
    }
    else {
        Write-Log -msg "No installed ADK OSCDIMG executable found. Workspace download fallback will be used if required."
    }
    
    $OscdimgPath = Split-Path -Path $OscdimgDownloadPath -Parent
}

# Autounattend.xml Path
$autounattendXmlPath = Join-Path -Path $scriptDirectory -ChildPath "Autounattend.xml"

# Download Autounattend.xml if not exists
if ($BuildMode -eq "ISO" -and -not (Test-Path $autounattendXmlPath)) {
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

# Save As dialog for the generated ISO
function Select-OutputISOFile {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.SaveFileDialog
    $dialog.InitialDirectory = $scriptDirectory
    $dialog.Filter = "ISO files (*.iso)|*.iso"
    $dialog.Title = "Save modified Windows ISO"
    $dialog.DefaultExt = "iso"
    $dialog.AddExtension = $true
    $dialog.FileName = "$([System.IO.Path]::GetFileNameWithoutExtension($isoFilePath))-Debloated.iso"
    $dialog.OverwritePrompt = $true
    $dialog.CheckPathExists = $true
    $dialog.RestoreDirectory = $true

    try {
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            return $dialog.FileName
        }
        return $null
    }
    finally {
        $dialog.Dispose()
    }
}

# Resolve an explicit output filename or path to an absolute .iso path.
function Resolve-OutputISOPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw "The output ISO path cannot be empty."
    }

    $requestedPath = $Path.Trim()
    if ([System.IO.Path]::GetExtension($requestedPath) -ine ".iso") {
        $requestedPath += ".iso"
    }

    if ([System.IO.Path]::IsPathRooted($requestedPath)) {
        $resolvedPath = [System.IO.Path]::GetFullPath($requestedPath)
    } else {
        $relativeDirectory = Split-Path -Path $requestedPath -Parent
        if ([string]::IsNullOrWhiteSpace($relativeDirectory)) {
            # Keep the original behavior for a filename without a directory: save beside the script.
            $resolvedPath = Join-Path -Path $scriptDirectory -ChildPath $requestedPath
        } else {
            # Relative paths containing a directory are resolved from the caller's working directory.
            $resolvedPath = Join-Path -Path (Get-Location).Path -ChildPath $requestedPath
        }
        $resolvedPath = [System.IO.Path]::GetFullPath($resolvedPath)
    }

    $parentDirectory = Split-Path -Path $resolvedPath -Parent
    if (-not (Test-Path -LiteralPath $parentDirectory -PathType Container)) {
        throw "Output directory does not exist: $parentDirectory"
    }

    return $resolvedPath
}

# Save As dialog for the modified install.wim.
function Select-OutputWIMFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$CurrentWimPath
    )

    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.SaveFileDialog
    $dialog.InitialDirectory = Split-Path -Path $CurrentWimPath -Parent
    $dialog.Filter = "WIM files (*.wim)|*.wim"
    $dialog.Title = "Save modified Windows install.wim"
    $dialog.DefaultExt = "wim"
    $dialog.AddExtension = $true
    $dialog.FileName = "install.wim"
    $dialog.OverwritePrompt = $true
    $dialog.CheckPathExists = $true
    $dialog.RestoreDirectory = $true

    try {
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            return $dialog.FileName
        }
        return $null
    }
    finally {
        $dialog.Dispose()
    }
}

# Resolve an explicit output filename or path to an absolute .wim path.
function Resolve-OutputWIMPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw "The output WIM path cannot be empty."
    }

    $requestedPath = $Path.Trim()
    if ([System.IO.Path]::GetExtension($requestedPath) -ine ".wim") {
        $requestedPath += ".wim"
    }

    if ([System.IO.Path]::IsPathRooted($requestedPath)) {
        $resolvedPath = [System.IO.Path]::GetFullPath($requestedPath)
    }
    else {
        $resolvedPath = [System.IO.Path]::GetFullPath((Join-Path -Path (Get-Location).Path -ChildPath $requestedPath))
    }

    $parentDirectory = Split-Path -Path $resolvedPath -Parent
    if (-not (Test-Path -LiteralPath $parentDirectory -PathType Container)) {
        throw "Output directory does not exist: $parentDirectory"
    }
    if (Test-Path -LiteralPath $resolvedPath -PathType Container) {
        throw "The output WIM path refers to a directory: $resolvedPath"
    }

    return $resolvedPath
}

# Copy and validate before replacing the destination; the source remains intact on failure.
function Move-WIMOutputFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourcePath,

        [Parameter(Mandatory = $true)]
        [string]$DestinationPath,

        [switch]$AllowOverwrite
    )

    $sourceFullPath = [System.IO.Path]::GetFullPath($SourcePath)
    $destinationFullPath = [System.IO.Path]::GetFullPath($DestinationPath)

    if ($sourceFullPath -ieq $destinationFullPath) {
        return $sourceFullPath
    }
    if (-not (Test-Path -LiteralPath $sourceFullPath -PathType Leaf)) {
        throw "The source WIM does not exist: $sourceFullPath"
    }

    $destinationDirectory = Split-Path -Path $destinationFullPath -Parent
    if (-not (Test-Path -LiteralPath $destinationDirectory -PathType Container)) {
        throw "Output directory does not exist: $destinationDirectory"
    }
    if ((Test-Path -LiteralPath $destinationFullPath) -and -not $AllowOverwrite) {
        throw "The destination WIM already exists: $destinationFullPath"
    }

    $token = [guid]::NewGuid().ToString('N')
    $temporaryPath = Join-Path -Path $destinationDirectory -ChildPath (".install.$token.tmp.wim")
    $backupPath = "$temporaryPath.bak"

    try {
        Copy-Item -LiteralPath $sourceFullPath -Destination $temporaryPath -ErrorAction Stop | Out-Null

        $sourceLength = (Get-Item -LiteralPath $sourceFullPath -ErrorAction Stop).Length
        $temporaryLength = (Get-Item -LiteralPath $temporaryPath -ErrorAction Stop).Length
        if ($temporaryLength -ne $sourceLength) {
            throw "Copied WIM size mismatch. Source: $sourceLength bytes; destination: $temporaryLength bytes."
        }

        $validatedImages = @(Test-WIDImage -ImagePath $temporaryPath)
        if ($validatedImages.Count -lt 1) {
            throw "The copied destination WIM did not contain any valid images."
        }

        if (Test-Path -LiteralPath $destinationFullPath -PathType Leaf) {
            [System.IO.File]::Replace($temporaryPath, $destinationFullPath, $backupPath, $true)
        }
        else {
            [System.IO.File]::Move($temporaryPath, $destinationFullPath)
        }

        $destinationLength = (Get-Item -LiteralPath $destinationFullPath -ErrorAction Stop).Length
        if ($destinationLength -ne $sourceLength) {
            throw "Destination WIM size mismatch after replacement."
        }

        if (Test-Path -LiteralPath $backupPath -PathType Leaf) {
            Remove-Item -LiteralPath $backupPath -Force -ErrorAction Stop
        }

        # Delete the source only after the destination has been copied and verified.
        Remove-Item -LiteralPath $sourceFullPath -Force -ErrorAction Stop
        Write-Log -msg "Validated WIM moved from '$sourceFullPath' to '$destinationFullPath'"
        return $destinationFullPath
    }
    catch {
        # Restore a previous destination if replacement did not complete successfully.
        if (Test-Path -LiteralPath $backupPath -PathType Leaf) {
            try {
                if (Test-Path -LiteralPath $destinationFullPath -PathType Leaf) {
                    Remove-Item -LiteralPath $destinationFullPath -Force -ErrorAction Stop
                }
                [System.IO.File]::Move($backupPath, $destinationFullPath)
            }
            catch {
                Write-Log -msg "Could not restore the previous destination WIM from '$backupPath': $($_.Exception.Message)"
            }
        }
        throw
    }
    finally {
        if (Test-Path -LiteralPath $temporaryPath -PathType Leaf) {
            Remove-Item -LiteralPath $temporaryPath -Force -ErrorAction SilentlyContinue
        }
    }
}

if ($isoPath) {$isoFilePath = $isoPath}     # If ISO path is provided as parameter
else {$isoFilePath = Select-ISOFile}        # Prompt user to select ISO file
if ($null -eq $isoFilePath) {
    Write-Host "No file selected. Exiting Script" -ForegroundColor Red
    Write-Log -msg "No file selected"
    Pause
    Exit
}

Write-Host "`nSelected ISO file: " -NoNewline -ForegroundColor Cyan
Write-Host "$isoFilePath"
Write-Log -msg "ISO Path: $isoFilePath"

# Initialize temporary workspace and validate DISM mounts
try {
    Initialize-WorkDirectory
}
catch {
    Write-Host "`nWorkspace initialization failed:" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
    Write-Log -msg "Workspace initialization failed: $($_.Exception.Message)"

    Pause
    Exit 1
}

# Mounting ISO File
try {
    $mountResult = Mount-DiskImage -ImagePath "$isoFilePath" -PassThru -ErrorAction Stop
    if (-not $mountResult) {
        throw "Mount-DiskImage did not return a mounted ISO."
    }

    $sourceDriveLetter = ($mountResult | Get-Volume -ErrorAction Stop).DriveLetter
    if (-not $sourceDriveLetter) {
        throw "The mounted ISO has no accessible drive letter."
    }

    Write-Log -msg "Mounted ISO file to drive $sourceDriveLetter"
}
catch {
    Write-Host "Failed to mount the ISO file: $($_.Exception.Message)" -ForegroundColor Red
    Write-Log -msg "Failed to mount the ISO file: $($_.Exception.Message)"

    try {
        Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null
    }
    catch {
        Write-Log -msg "Failed to dismount source ISO after ISO mount failure: $_"
    }

    try {
        Remove-TempFiles
    }
    catch {
        Write-Log -msg "Temporary workspace or mount directory was preserved after ISO mount failure: $_"
    }

    Pause
    Exit 1
}

$sourceDrive = "${sourceDriveLetter}:\"
$destinationPath = Join-Path -Path $script:WorkRoot -ChildPath 'winlite'
$installMountDir = $script:ImageMountRoot

# Initialize-WorkDirectory created this empty directory after validating DISM state.
if (-not (Test-Path -LiteralPath $installMountDir -PathType Container)) {
    throw "The dedicated image mount directory is missing: '$installMountDir'."
}
if (@(Get-ChildItem -LiteralPath $installMountDir -Force -ErrorAction Stop).Count -gt 0) {
    throw "The dedicated image mount directory is not empty: '$installMountDir'. Manual inspection is required."
}

# Copy Files
Write-Host "`nCopying files from " -NoNewline; Write-Host "`"$sourceDrive`"" -ForegroundColor Yellow -NoNewline; Write-Host " to " -NoNewline; Write-Host "`"$destinationPath`"" -ForegroundColor Yellow; Write-Log -msg "Copying files from $sourceDrive to $destinationPath"
try {
    # Create temporary workspace
    New-Item -ItemType Directory -Path $script:WorkRoot -Force -EA Stop | Out-Null

    Write-Log -msg "Starting file copy operation..."

    if ($BuildMode -eq "WIMOnly") {
        $sourceSourcesDirectory = Join-Path -Path $sourceDrive -ChildPath 'sources'
        $destinationSourcesDirectory = Join-Path -Path $destinationPath -ChildPath 'sources'
        if (-not (Test-Path -LiteralPath $sourceSourcesDirectory -PathType Container)) {
            throw "The source ISO does not contain a sources directory."
        }

        New-Item -ItemType Directory -Path $destinationSourcesDirectory -Force -ErrorAction Stop | Out-Null
        $robocopyOutput = & robocopy.exe $sourceSourcesDirectory $destinationSourcesDirectory "install.wim" "install.esd" /COPY:DAT /R:3 /W:5 /MT:8 /NFL /NDL /NP 2>&1
    }
    else {
        # Full ISO mode preserves the existing whole-media staging behavior.
        if (-not (Test-Path -LiteralPath $destinationPath)) {
            New-Item -ItemType Directory -Path $destinationPath -Force -EA Stop | Out-Null
        }

        $robocopyOutput = & robocopy.exe $sourceDrive $destinationPath /E /COPY:DAT /R:3 /W:5 /MT:8 /NFL /NDL /NP 2>&1
    }

    $robocopyExitCode = $LASTEXITCODE
    $robocopyOutput | Write-Log
    if ($robocopyExitCode -le 7) {
        Write-Host "Copy completed successfully." -ForegroundColor Green
        Write-Log -msg "Copy completed (Exit: $robocopyExitCode)"
        Write-Log -msg "Removing read-only attributes..."
        Get-ChildItem -Path $destinationPath -Recurse | ForEach-Object { $_.Attributes = $_.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly) } | Out-Null
    }
    else { throw "Robocopy failed: $robocopyExitCode" }
} catch {
    Write-Log -msg "Copy failed: $($_.Exception.Message)"
    try {
        Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null
    }
    catch {
        Write-Log -msg "Failed to dismount source ISO after copy failure: $_"
    }
    try {
        Remove-TempFiles
    }
    catch {
        Write-Log -msg "Temporary workspace or mount directory was preserved after copy failure: $_"
    }
    Pause
    Exit 1
}

try { Dismount-DiskImage -ImagePath $isoFilePath -EA Stop | Out-Null}
catch { Write-Log -msg "Dismount failed: $($_.Exception.Message)" }

# Check files availability
$installWimPath = Join-Path $destinationPath "sources\install.wim"
$installEsdPath = Join-Path $destinationPath "sources\install.esd"

# Choose whether to use the native DISM executable instead of DISM PowerShell cmdlets.
$DoUseDISM = Get-ParameterValue -ParameterValue $useDISM -DefaultValue $true -Question "Use dism.exe instead of DISM PowerShell cmdlets?" -Description "Default: Yes. Uses the selected native DISM executable."
Write-Log -msg "Use native DISM executable: $DoUseDISM"

# Choose whether to use DISM's optimized image-mount mode for install.wim and boot.wim.
$DoOptimizeMount = Get-ParameterValue -ParameterValue $OptimizeMount -DefaultValue $true -Question "Use optimized image mounting?" -Description "Default: Yes. Faster initial mount; first file access may take longer."
Write-Log -msg "Optimized DISM image mounting: $DoOptimizeMount"

# Handling install.wim and install.esd
if (-not (Test-Path $installWimPath)) {
    Write-Host "`ninstall.wim not found. Searching for install.esd..."
    if (Test-Path $installEsdPath) {
        Write-Host "`ninstall.esd found at " -NoNewline -ForegroundColor Cyan; Write-Host "$installEsdPath"
        Write-Log -msg "install.esd found. Converting..."
        Write-Host "Details for image: " -NoNewline -ForegroundColor Cyan; Write-Host "$installEsdPath"
        try {
            # Get image info from install.esd
            $esdInfo = Get-ImageIndex -ImagePath $installEsdPath
            if (-not $esdInfo) {
                Write-Host "Error: Could not retrieve image info from WIM file" -ForegroundColor Red
                Remove-TempFiles
                Pause
                Exit
            }
            # Print image details from install.esd
            foreach ($image in $esdInfo) {
                Write-Host "$($image.Index). $($image.ImageName)"
            }
            $sourceIndex = Resolve-ImageIndex -Images $esdInfo -Edition $winEdition -Prompt "`nEnter the index to convert and mount"
            $selectedImage = $esdInfo | Where-Object { $_.Index -eq $sourceIndex } | Select-Object -First 1
            Write-Host "`nMounting image: " -NoNewline -ForegroundColor Cyan; Write-Host "$sourceIndex. $($selectedImage.ImageName)"
            Write-Log -msg "Converting and Mounting image: $sourceIndex. $($selectedImage.ImageName)"

            # Convert ESD to WIM
            Export-WIDImage -SourceImagePath $installEsdPath -SourceIndex $sourceIndex -DestinationImagePath $installWimPath -CompressionType Maximum -DismPath $script:NativeDismPath -CheckIntegrity -UseNativeDism:$DoUseDISM
            # Remove the ESD file after conversion
            Remove-Item $installEsdPath -Force
            # Mount the converted WIM with SourceIndex 1
            Mount-WIDImage -ImagePath $installWimPath -Index 1 -MountPath $installMountDir -DismPath $script:NativeDismPath -Optimize $DoOptimizeMount -UseNativeDism:$DoUseDISM
            $sourceIndex = 1  # After conversion, the new WIM will have only one image
        }
        catch {
            Write-Host "Failed to convert or mount the ESD image: $_" -ForegroundColor Red
            Write-Log -msg "Failed to mount image: $_"
            try { Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null } catch { Write-Log -msg "Failed to dismount source ISO: $_" }
            try { Remove-TempFiles } catch { Write-Log -msg "Temporary workspace or mount directory was preserved: $_" }
            Pause
            Exit 1
        }
    }
    else {
        Write-Host "Neither install.wim nor install.esd found. Make sure to mount the correct ISO" -ForegroundColor Red
        Write-Log -msg "Neither install.wim nor install.esd found"
        try { Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null } catch { Write-Log -msg "Failed to dismount source ISO: $_" }
        try { Remove-TempFiles } catch { Write-Log -msg "Temporary workspace or mount directory was preserved: $_" }
        Pause
        Exit 1
    }
}
else {
    Write-Host "`nDetails for image: " -NoNewline -ForegroundColor Cyan; Write-Host "$installWimPath"
    Write-Log -msg "Getting image info"
    try {
        # Get image info from install.wim
        $wimInfo = Get-ImageIndex -ImagePath $installWimPath
        if (-not $wimInfo) {
            Write-Host "Error: Could not retrieve image info from WIM file" -ForegroundColor Red
            Remove-TempFiles
            Pause
            Exit
        }
        # Print image details from install.wim
        foreach ($image in $wimInfo) {
            Write-Host "$($image.Index). $($image.ImageName)"
        }
        $sourceIndex = Resolve-ImageIndex -Images $wimInfo -Edition $winEdition -Prompt "`nEnter the index to mount"
        $selectedImage = $wimInfo | Where-Object { $_.Index -eq $sourceIndex } | Select-Object -First 1
        Write-Host "`nMounting image: " -NoNewline -ForegroundColor Cyan; Write-Host "$sourceIndex. $($selectedImage.ImageName)"
        Write-Log -msg "Mounting image: $sourceIndex. $($selectedImage.ImageName)"

        Mount-WIDImage -ImagePath $installWimPath -Index $sourceIndex -MountPath $installMountDir -DismPath $script:NativeDismPath -Optimize $DoOptimizeMount -UseNativeDism:$DoUseDISM
    }
    catch {
        Write-Host "Failed to mount the image: $_" -ForegroundColor Red
        Write-Log -msg "Failed to mount image: $_"
        try {
            Remove-TempFiles
        }
        catch {
            Write-Log -msg "Temporary workspace or mount directory was preserved after install.wim mount failure: $_"
        }
        Pause
        Exit 1
    }
}

# Check if wim-mount was successful
if (-not (Test-Path "$installMountDir\Windows")) {
    Write-Host "Error while mounting image. Try again." -ForegroundColor Red
    Write-Log -msg "Mounted image not found. Exiting"
    Remove-TempFiles
    Pause
    Exit
}

# Resolve Image Info
$WimDetails = Get-WimDetails -MountPath $installMountDir
if (-not $WimDetails -or -not $WimDetails.BuildNumber -or -not $WimDetails.Language) {
    Write-Host "Error: Could not retrieve WIM information from mounted path" -ForegroundColor Red
    Remove-TempFiles
    Pause
    Exit
}
$langCode = $WimDetails.Language; Write-Log -msg "Detected Language: $langCode"
$buildNumber = $WimDetails.BuildNumber; Write-Log -msg "Detected Build Number: $buildNumber"

Write-Host
$DoAppxRemove = Get-ParameterValue -ParameterValue $AppxRemove -DefaultValue $true -Question "Remove provisioned AppX applications?" -Description "Choose a keep profile or an interactive selection"
$DoDisableAutoUpdate = Get-ParameterValue -ParameterValue $DisableAutoUpdate -DefaultValue $true -Question "Disable automatic Windows Updates?" -Description "Default: Yes. Sets the Windows Update NoAutoUpdate policy."
$DoNetherlandsRegion = Get-ParameterValue -ParameterValue $NetherlandsRegion -DefaultValue $true -Question "Set Netherlands as the default OOBE region?" -Description "Default: Yes. Sets the OOBE default location to Netherlands (GeoID 176)."
$DoCapabilitiesRemove = Get-ParameterValue -ParameterValue $CapabilitiesRemove -DefaultValue $false -Question "Remove optional Windows capabilities?" -Description "Choose a capability keep profile; known optional capabilities not kept are removed."
$DoWindowsPackagesRemove = Get-ParameterValue -ParameterValue $WindowsPackagesRemove -DefaultValue $false -Question "Remove optional Windows packages?" -Description "Default: No. Uses a package keep profile; only known Installed packages are eligible for removal."
$DoAIRemove = $false
if ($buildNumber -ge 22000) {
    $DoAIRemove = Get-ParameterValue -ParameterValue $AIRemove -DefaultValue $true -Question "Remove optional AI components?" -Description "Default: Yes. Removes provisioned AI apps and applies related app restrictions."
}
$DoTPMBypass = $false
if ($BuildMode -eq "ISO") {
    $DoTPMBypass = Get-ParameterValue -ParameterValue $TPMBypass -DefaultValue $true -Question "Bypass Windows Setup hardware checks?" -Description "Default: Yes. Applies LabConfig overrides; hardware remains unsupported if it does not meet requirements."
}
else {
    Write-Log -msg "TPM bypass skipped because WIM-only mode does not modify boot.wim"
}
$DoDisableDeviceEncryption = Get-ParameterValue -ParameterValue $DisableDeviceEncryption -DefaultValue $true -Question "Prevent automatic Device Encryption?" -Description "Default: Yes. Does not decrypt already-encrypted drives."
$DoUserFoldersEnable = Get-ParameterValue -ParameterValue $UserFoldersEnable -DefaultValue $true -Question "Enable user folders?" -Description "Recommended: Enables Desktop, Documents, etc."
$DoDriverIntegrate = Get-ParameterValue -ParameterValue $DriverIntegrate -DefaultValue $false -Question "Integrate Intel RST/VMD drivers?" -Description "Optional: Helps with Intel VMD storage controllers"
if ($BuildMode -eq "WIMOnly") {
    $DoESDConvert = Get-ParameterValue -ParameterValue $ESDConvert -DefaultValue $false -Question "Use recovery compression for the exported WIM?" -Description "Slower export with stronger compression."
}
else {
    $DoESDConvert = Get-ParameterValue -ParameterValue $ESDConvert -DefaultValue $false -Question "Compress the ISO?" -Description "Recommended but slow: Reduces ISO file size"
}

$DoUseOscdimg = $false
if ($BuildMode -eq "ISO") {
    $DoUseOscdimg = Get-ParameterValue -ParameterValue $useOscdimg -DefaultValue $true -Question "Use Oscdimg for ISO creation?" -Description "Recommended: Oscdimg is more reliable"
}

# Windows capabilities are handled by the inventory/catalog/profile workflow below.

# Windows package removal is handled by the inventory/catalog/profile workflow below.

# Resolve bundled AppX data files. When the script is launched without its
# repository folder (for example through irm | iex), cache the files locally.
function Resolve-AppxDataFile {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RelativePath)

    $localPath = Join-Path -Path $scriptDirectory -ChildPath $RelativePath
    if (Test-Path -LiteralPath $localPath -PathType Leaf) {
        return (Get-Item -LiteralPath $localPath).FullName
    }

    # A per-run cache avoids silently reusing stale catalogs after a script update.
    $cacheRoot = Join-Path -Path (Join-Path -Path $script:WIDRoot -ChildPath "AppXData") -ChildPath $runId
    $cachePath = Join-Path -Path $cacheRoot -ChildPath $RelativePath

    $cacheDirectory = Split-Path -Path $cachePath -Parent
    New-Item -ItemType Directory -Path $cacheDirectory -Force -ErrorAction Stop | Out-Null
    $relativeUrlPath = $RelativePath -replace "\\", "/"

    foreach ($ref in @("main", "feature/appx-keep-profile")) {
        $url = "https://raw.githubusercontent.com/YAGOPOP/Windows-ISO-Debloater/$ref/$relativeUrlPath"
        $downloadPath = "$cachePath.download"
        try {
            Invoke-WebRequest -Uri $url -OutFile $downloadPath -UseBasicParsing -ErrorAction Stop
            if (-not (Test-Path -LiteralPath $downloadPath -PathType Leaf)) {
                throw "Download completed without creating the expected file."
            }
            Move-Item -LiteralPath $downloadPath -Destination $cachePath -Force -ErrorAction Stop
            Write-Log -msg "Downloaded AppX data file '$RelativePath' from repository ref '$ref'."
            return $cachePath
        }
        catch {
            Remove-Item -LiteralPath $downloadPath -Force -ErrorAction SilentlyContinue
            Write-Log -msg "Unable to download AppX data file '$RelativePath' from '$ref': $($_.Exception.Message)"
        }
    }

    throw "AppX data file '$RelativePath' was not found locally and could not be downloaded."
}



# Recommended profiles, not catalogs, define the default keep selection.
# Catalogs contain package metadata and hard protection rules only.
function Import-RecommendedKeepProfile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$ProfileType,
        [Parameter(Mandatory = $true)][hashtable]$CatalogById
    )

    $profile = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    if ($profile.SchemaVersion -ne 1 -or $null -eq $profile.PSObject.Properties["Keep"]) {
        throw "$ProfileType Recommended profile '$Path' must use SchemaVersion 1 and contain a Keep array."
    }

    $keepLookup = @{}
    foreach ($profileId in @($profile.Keep)) {
        $id = [string]$profileId
        if ([string]::IsNullOrWhiteSpace($id)) { continue }
        if (-not $CatalogById.ContainsKey($id)) {
            throw "$ProfileType Recommended profile '$Path' contains unknown catalog ID '$id'."
        }
        $keepLookup[$id] = $true
    }

    return [PSCustomObject]@{
        Path = $Path
        Profile = $profile
        KeepLookup = $keepLookup
    }
}

function Resolve-AppxMode {
    [CmdletBinding()]
    param([string]$RequestedMode, [string]$ProfilePath)

    if ($RequestedMode) { return $RequestedMode }
    if ($ProfilePath) { return "CustomProfile" }
    if ($noPrompt) { return "Recommended" }

    Write-Host ([Environment]::NewLine + "AppX selection mode:") -ForegroundColor Cyan
    Write-Host "  [1] Recommended profile (remove known optional apps; keep unknown apps)"
    Write-Host "  [2] Interactive selection (choose what to keep)"
    Write-Host "  [3] Custom profile (load a JSON keep profile)"
    do {
        $choice = Read-Host "Select mode [1]"
        if ([string]::IsNullOrWhiteSpace($choice) -or $choice -eq "1") { return "Recommended" }
        if ($choice -eq "2") { return "Interactive" }
        if ($choice -eq "3") { return "CustomProfile" }
        Write-Warning "Enter 1, 2, or 3."
    } while ($true)
}

function Select-AppxProfileFile {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.InitialDirectory = $scriptDirectory
    $dialog.Filter = "AppX profiles (*.json)|*.json|All files (*.*)|*.*"
    $dialog.Title = "Select AppX keep profile"
    $dialog.CheckFileExists = $true
    try {
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $dialog.FileName }
        return $null
    }
    finally { $dialog.Dispose() }
}

function Show-AppxSelectionDialog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object[]]$Items,
        [Parameter(Mandatory = $true)][hashtable]$RecommendedKeepLookup
    )

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "Windows ISO Debloater - AppX selection"
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
    $form.Size = New-Object System.Drawing.Size(900, 650)
    $form.MinimumSize = New-Object System.Drawing.Size(760, 500)
    $form.ShowInTaskbar = $true

    $description = New-Object System.Windows.Forms.Label
    $description.Location = New-Object System.Drawing.Point(12, 12)
    $description.Size = New-Object System.Drawing.Size(850, 42)
    $description.Text = "Checked applications will be kept. Unchecked catalogued optional apps will be removed. Unknown apps are kept by default; unchecking one is an explicit removal choice."
    $form.Controls.Add($description)

    $list = New-Object System.Windows.Forms.CheckedListBox
    $list.Location = New-Object System.Drawing.Point(12, 60)
    $list.Size = New-Object System.Drawing.Size(860, 475)
    $list.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $list.CheckOnClick = $true
    $list.IntegralHeight = $false
    $list.Tag = $Items

    for ($i = 0; $i -lt $Items.Count; $i++) {
        $item = $Items[$i]
        $kind = if ($item.ManagedByAI) { "AI option" } elseif ($item.Protected) { "PROTECTED" } elseif (-not $item.IsKnown) { "UNKNOWN" } else { $item.Category }
        $displayText = if ($item.Name -eq $item.DisplayName) { "{0}  |  {1}" -f $item.Name, $kind } else { "{0}  |  {1}  |  {2}" -f $item.Name, $kind, $item.DisplayName }
        [void]$list.Items.Add($displayText)
        $defaultChecked = [bool]($item.Protected -or $RecommendedKeepLookup.ContainsKey([string]$item.Id) -or -not $item.IsKnown)
        $list.SetItemChecked($i, $defaultChecked)
    }

    $list.add_ItemCheck({
        param($sender, $eventArgs)
        $entry = $sender.Tag[$eventArgs.Index]
        if ($entry.Protected -and $eventArgs.NewValue -eq [System.Windows.Forms.CheckState]::Unchecked) {
            $eventArgs.NewValue = [System.Windows.Forms.CheckState]::Checked
        }
    })
    $form.Controls.Add($list)

    $keepAll = New-Object System.Windows.Forms.Button
    $keepAll.Text = "Keep all"
    $keepAll.Location = New-Object System.Drawing.Point(12, 545)
    $keepAll.Size = New-Object System.Drawing.Size(100, 30)
    $keepAll.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $keepAll.Tag = $list
    $keepAll.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag
        for ($index = 0; $index -lt $targetList.Items.Count; $index++) { $targetList.SetItemChecked($index, $true) }
    })
    $form.Controls.Add($keepAll)

    $recommended = New-Object System.Windows.Forms.Button
    $recommended.Text = "Recommended"
    $recommended.Location = New-Object System.Drawing.Point(120, 545)
    $recommended.Size = New-Object System.Drawing.Size(115, 30)
    $recommended.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $recommended.Tag = [PSCustomObject]@{ List = $list; KeepLookup = $RecommendedKeepLookup }
    $recommended.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag.List
        $recommendedKeepLookup = $sender.Tag.KeepLookup
        $entries = $targetList.Tag
        for ($index = 0; $index -lt $entries.Count; $index++) {
            $entry = $entries[$index]
            $keep = [bool]($entry.Protected -or $recommendedKeepLookup.ContainsKey([string]$entry.Id) -or -not $entry.IsKnown)
            $targetList.SetItemChecked($index, $keep)
        }
    })
    $form.Controls.Add($recommended)

    $clear = New-Object System.Windows.Forms.Button
    $clear.Text = "Clear optional"
    $clear.Location = New-Object System.Drawing.Point(243, 545)
    $clear.Size = New-Object System.Drawing.Size(110, 30)
    $clear.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $clear.Tag = $list
    $clear.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag
        $entries = $targetList.Tag
        for ($index = 0; $index -lt $entries.Count; $index++) {
            if ($entries[$index].IsKnown -and -not $entries[$index].Protected) { $targetList.SetItemChecked($index, $false) }
        }
    })
    $form.Controls.Add($clear)

    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = "OK"
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ok.Location = New-Object System.Drawing.Point(690, 545)
    $ok.Size = New-Object System.Drawing.Size(85, 30)
    $ok.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
    $form.Controls.Add($ok)

    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = "Cancel"
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $cancel.Location = New-Object System.Drawing.Point(787, 545)
    $cancel.Size = New-Object System.Drawing.Size(85, 30)
    $cancel.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
    $form.Controls.Add($cancel)
    $form.AcceptButton = $ok
    $form.CancelButton = $cancel

    try {
        if ($form.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return $null }

        $keepIds = @()
        $removeIds = @()
        for ($i = 0; $i -lt $Items.Count; $i++) {
            if ($list.GetItemChecked($i)) { $keepIds += [string]$Items[$i].Id }
            elseif (-not $Items[$i].Protected) { $removeIds += [string]$Items[$i].Id }
        }

        $savedProfilePath = $null
        $saveChoice = [System.Windows.Forms.MessageBox]::Show(
            $form,
            "Save this selection as a reusable AppX profile?",
            "Save AppX profile",
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )
        if ($saveChoice -eq [System.Windows.Forms.DialogResult]::Yes) {
            $saveDialog = New-Object System.Windows.Forms.SaveFileDialog
            $saveDialog.InitialDirectory = $scriptDirectory
            $saveDialog.Filter = "AppX profiles (*.json)|*.json"
            $saveDialog.Title = "Save AppX keep profile"
            $saveDialog.FileName = "AppX-Custom.json"
            $saveDialog.DefaultExt = "json"
            $saveDialog.AddExtension = $true
            $saveDialog.OverwritePrompt = $true
            try {
                if ($saveDialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                    $savedProfilePath = $saveDialog.FileName
                    $knownIds = @($Items | Where-Object { $_.IsKnown } | ForEach-Object { [string]$_.Id })
                    $keptKnownIds = @($keepIds | Where-Object { $knownIds -contains $_ })
                    $removeAllKnown = ($knownIds.Count -gt 0 -and $keptKnownIds.Count -eq 0)

                    [PSCustomObject]@{
                        SchemaVersion = 1
                        Name = [System.IO.Path]::GetFileNameWithoutExtension($savedProfilePath)
                        Keep = @($keepIds | Sort-Object)
                        Remove = @($removeIds | Sort-Object)
                        RemoveAllKnown = $removeAllKnown
                    } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $savedProfilePath -Encoding UTF8
                }
            }
            finally { $saveDialog.Dispose() }
        }

        return [PSCustomObject]@{
            Keep = @($keepIds)
            Remove = @($removeIds)
            SavedProfilePath = $savedProfilePath
        }
    }
    finally { $form.Dispose() }
}

function Invoke-AppxRemovalWorkflow {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$MountPath)

    try {
        Write-Host ([Environment]::NewLine + "[INFO] Inventorying provisioned AppX applications...") -ForegroundColor Cyan
        Write-Log -msg "Inventorying provisioned AppX applications"

        $inventory = @(Get-WIDProvisionedAppxPackages -MountPath $MountPath)
        Write-Log -msg "Provisioned AppX inventory contains $($inventory.Count) package records."
        if ($inventory.Count -eq 0) {
            Write-Host "  No provisioned AppX applications were found." -ForegroundColor Yellow
            Write-Log -msg "No provisioned AppX packages found; AppX removal skipped."
            return
        }

        $catalogPath = Resolve-AppxDataFile -RelativePath "Data/AppXCatalog.json"
        $catalogDocument = Get-Content -LiteralPath $catalogPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($catalogDocument.SchemaVersion -ne 1 -or $null -eq $catalogDocument.Apps) {
            throw "Unsupported or invalid AppX catalog schema in '$catalogPath'."
        }

        $catalogByDisplayName = @{}
        $catalogById = @{}
        foreach ($catalogItem in @($catalogDocument.Apps)) {
            if ([string]::IsNullOrWhiteSpace([string]$catalogItem.Id) -or
                [string]::IsNullOrWhiteSpace([string]$catalogItem.Name) -or
                $null -eq $catalogItem.DisplayNames -or @($catalogItem.DisplayNames).Count -eq 0) {
                throw "AppX catalog contains an entry without Id, Name, or DisplayNames."
            }

            $id = [string]$catalogItem.Id
            if ($catalogById.ContainsKey($id)) { throw "Duplicate AppX catalog Id '$id'." }
            $catalogById[$id] = $catalogItem

            foreach ($displayName in @($catalogItem.DisplayNames)) {
                $displayName = [string]$displayName
                if ([string]::IsNullOrWhiteSpace($displayName)) { continue }
                if ($catalogByDisplayName.ContainsKey($displayName)) {
                    throw "DisplayName '$displayName' is assigned to more than one AppX catalog entry."
                }
                $catalogByDisplayName[$displayName] = $catalogItem
            }
        }

        $recommendedProfilePath = Resolve-AppxDataFile -RelativePath "Profiles/AppX/Recommended.json"
        $recommendedProfileData = Import-RecommendedKeepProfile -Path $recommendedProfilePath -ProfileType "AppX" -CatalogById $catalogById

        # AI provisioned packages are handled by the dedicated AIRemove option later.
        # Show them in the AppX inventory, but do not offer a conflicting removal choice here.
        $aiManagedPatterns = @(
            "Microsoft.Windows.Copilot*",
            "Microsoft.Copilot*",
            "MicrosoftWindows.Client.AIX*",
            "MicrosoftWindows.Client.CoPilot*",
            "MicrosoftWindows.Client.CoreAI*",
            "Microsoft.Windows.Ai.Copilot.Provider*",
            "Microsoft.Edge.GameAssist*",
            "Microsoft.Office.ActionsServer*",
            "Microsoft.WritingAssistant*"
        )

        $groups = @{}
        $invalidRecords = 0
        foreach ($package in $inventory) {
            $displayName = [string]$package.DisplayName
            $packageName = [string]$package.PackageName
            if ([string]::IsNullOrWhiteSpace($displayName) -or [string]::IsNullOrWhiteSpace($packageName)) {
                $invalidRecords++
                Write-Log -msg "Preserving an AppX inventory record with missing DisplayName or PackageName."
                continue
            }

            $aiManaged = $false
            foreach ($aiPattern in $aiManagedPatterns) {
                if ($packageName -like $aiPattern) {
                    $aiManaged = $true
                    break
                }
            }

            $catalogItem = if ($catalogByDisplayName.ContainsKey($displayName)) { $catalogByDisplayName[$displayName] } else { $null }
            if ($aiManaged) {
                $logicalId = "display:$displayName"
                $friendlyName = $displayName
                $category = "AI (managed by AI option)"
                $isKnown = $false
                $protected = $true
            }
            elseif ($catalogItem) {
                $logicalId = [string]$catalogItem.Id
                $friendlyName = [string]$catalogItem.Name
                $category = [string]$catalogItem.Category
                $isKnown = $true
                $protected = [bool]$catalogItem.Protected
            }
            else {
                $logicalId = "display:$displayName"
                $friendlyName = $displayName
                $category = "Unknown"
                $isKnown = $false
                $protected = $false
            }

            if (-not $groups.ContainsKey($logicalId)) {
                $groups[$logicalId] = [PSCustomObject]@{
                    Id = $logicalId
                    Name = $friendlyName
                    DisplayName = $displayName
                    Category = $category
                    IsKnown = $isKnown
                    Protected = $protected
                    ManagedByAI = $aiManaged
                    PackageNames = @()
                }
            }

            if ($groups[$logicalId].PackageNames -notcontains $packageName) {
                $groups[$logicalId].PackageNames += $packageName
            }
        }

        if ($groups.Count -eq 0) {
            Write-Host "  No AppX records with usable identifiers were found; nothing will be removed." -ForegroundColor Yellow
            Write-Log -msg "No AppX records with usable DisplayName and PackageName; AppX removal skipped."
            return
        }

        $mode = Resolve-AppxMode -RequestedMode $AppxMode -ProfilePath $AppxProfilePath
        $profileName = $mode
        $keepIds = @()
        $removeIds = @()

        if ($mode -eq "Interactive") {
            $selectionItems = @($groups.Values | Sort-Object Category, Name)
            $selection = Show-AppxSelectionDialog -Items $selectionItems -RecommendedKeepLookup $recommendedProfileData.KeepLookup
            if ($null -eq $selection) {
                Write-Host "  AppX selection cancelled; no AppX packages were removed." -ForegroundColor Yellow
                Write-Log -msg "Interactive AppX selection cancelled."
                return
            }
            $keepIds = @($selection.Keep)
            $removeIds = @($selection.Remove)
            if ($selection.SavedProfilePath) {
                Write-Host "  Saved AppX profile: $($selection.SavedProfilePath)" -ForegroundColor Green
                Write-Log -msg "Saved AppX profile: $($selection.SavedProfilePath)"
            }
            $profileName = "Interactive selection"
        }
        else {
            if ($mode -eq "Recommended") {
                $profilePath = $recommendedProfileData.Path
            }
            elseif ($mode -eq "CustomProfile") {
                $profilePath = $AppxProfilePath
                if (-not $profilePath) { $profilePath = Select-AppxProfileFile }
                if (-not $profilePath) {
                    Write-Host "  No AppX profile selected; no AppX packages were removed." -ForegroundColor Yellow
                    Write-Log -msg "Custom AppX profile selection cancelled."
                    return
                }
                if (-not [System.IO.Path]::IsPathRooted($profilePath)) {
                    $profilePath = Join-Path -Path (Get-Location).Path -ChildPath $profilePath
                }
                $profilePath = (Resolve-Path -LiteralPath $profilePath -ErrorAction Stop).Path
            }
            else { throw "Unsupported AppX mode '$mode'." }

            $profile = if ($mode -eq "Recommended") { $recommendedProfileData.Profile } else { Get-Content -LiteralPath $profilePath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop }
            if ($profile.SchemaVersion -ne 1 -or $null -eq $profile.PSObject.Properties["Keep"]) {
                throw "AppX profile '$profilePath' must use SchemaVersion 1 and contain a Keep array."
            }
            $keepIds = @($profile.Keep | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $availableCatalogIds = @($groups.Values | Where-Object { $_.IsKnown } | ForEach-Object { [string]$_.Id } | Sort-Object -Unique)
            $availableCatalogKeepIds = @($keepIds | Where-Object { $availableCatalogIds -contains $_ })
            if ($mode -eq "CustomProfile" -and $availableCatalogIds.Count -gt 0 -and $availableCatalogKeepIds.Count -eq 0 -and -not [bool]$profile.RemoveAllKnown) {
                throw "AppX profile keeps no catalogued application present in this image. Add RemoveAllKnown=true to explicitly allow removing every known optional app."
            }
            if ($null -ne $profile.Remove) {
                $removeIds = @($profile.Remove | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            }
            # Reject misspelled IDs instead of silently turning them into a broader removal plan.
            # Dynamic display:<name> IDs are allowed for unknown apps explicitly selected in the UI.
            foreach ($id in @($keepIds) + @($removeIds)) {
                if (-not $catalogById.ContainsKey([string]$id) -and [string]$id -notmatch '^display:.+') {
                    throw "AppX profile contains unknown catalog ID '$id'. Check the ID against Data/AppXCatalog.json."
                }
            }
            $profileName = if ($profile.Name) { [string]$profile.Name } else { $mode }

            $keepLookupCheck = @{}
            foreach ($id in $keepIds) { $keepLookupCheck[$id] = $true }
            foreach ($id in $removeIds) {
                if ($keepLookupCheck.ContainsKey($id)) { throw "AppX profile lists '$id' in both Keep and Remove." }
            }
        }

        $keepLookup = @{}
        foreach ($id in $keepIds) { $keepLookup[[string]$id] = $true }
        $removeLookup = @{}
        foreach ($id in $removeIds) { $removeLookup[[string]$id] = $true }

        $removalPlan = @()
        $keptCount = 0
        $unknownCount = 0
        foreach ($group in $groups.Values) {
            if (-not $group.IsKnown -and -not $group.ManagedByAI) { $unknownCount++ }

            if ($group.Protected) {
                $shouldRemove = $false
                if ($removeLookup.ContainsKey($group.Id)) {
                    Write-Log -msg "Ignoring removal request for protected AppX '$($group.Name)'."
                }
            }
            elseif ($group.IsKnown) {
                $shouldRemove = -not $keepLookup.ContainsKey($group.Id)
            }
            else {
                $shouldRemove = $removeLookup.ContainsKey($group.Id)
            }

            if ($shouldRemove) { $removalPlan += $group } else { $keptCount++ }
        }

        $packageInstancesToRemove = 0
        foreach ($group in $removalPlan) { $packageInstancesToRemove += $group.PackageNames.Count }

        Write-Host ([Environment]::NewLine + "[INFO] AppX profile: $profileName") -ForegroundColor Cyan
        Write-Host "  Inventory: $($inventory.Count) package records; $($groups.Count) logical applications; $unknownCount unknown; $invalidRecords preserved." -ForegroundColor DarkGray
        Write-Host "  Plan: keep $keptCount applications; remove $($removalPlan.Count) applications ($packageInstancesToRemove package records)." -ForegroundColor DarkGray
        Write-Log -msg "AppX profile '$profileName': $($groups.Count) logical apps; $keptCount kept; $($removalPlan.Count) selected for removal; $unknownCount unknown; $invalidRecords records preserved."

        if ($removalPlan.Count -eq 0) {
            Write-Host "  No AppX applications are selected for removal." -ForegroundColor Green
            Write-Log -msg "AppX removal plan is empty."
            return
        }

        Write-Host ([Environment]::NewLine + "  AppX removal preview:") -ForegroundColor Yellow
        foreach ($group in @($removalPlan | Sort-Object Category, Name)) {
            Write-Host ("    - {0} ({1} package records)" -f $group.Name, $group.PackageNames.Count)
        }

        if (-not $noPrompt) {
            $confirm = Get-Confirmation -Question "Apply this AppX removal plan?" -DefaultValue $true -Description "$($removalPlan.Count) applications will be removed"
            if (-not $confirm) {
                Write-Host "  AppX removal skipped by user." -ForegroundColor Yellow
                Write-Log -msg "AppX removal plan declined by user."
                return
            }
        }

        $removedApps = 0
        $failedApps = 0
        $removedRecords = 0
        $failedRecords = 0
        $orderedPlan = @($removalPlan | Sort-Object Category, Name)
        for ($index = 0; $index -lt $orderedPlan.Count; $index++) {
            $group = $orderedPlan[$index]
            $counter = "[{0}/{1}]" -f ($index + 1), $orderedPlan.Count
            Write-Host ("  {0} {1}" -f $counter, $group.Name) -NoNewline

            $groupFailures = 0
            foreach ($packageName in $group.PackageNames) {
                try {
                    Remove-WIDProvisionedAppxPackage -MountPath $MountPath -PackageName $packageName -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
                    $removedRecords++
                    Write-Log -msg "Removed AppX '$($group.Name)' (internal package identifier '$packageName')."
                }
                catch {
                    $groupFailures++
                    $failedRecords++
                    Write-Log -msg "Failed to remove AppX '$($group.Name)' (internal package identifier '$packageName'): $($_.Exception.Message)"
                }
            }

            if ($groupFailures -eq 0) {
                $removedApps++
                Write-Host " [REMOVED]" -ForegroundColor Green
            }
            elseif ($groupFailures -lt $group.PackageNames.Count) {
                $failedApps++
                Write-Host " [PARTIAL]" -ForegroundColor Yellow
            }
            else {
                $failedApps++
                Write-Host " [FAILED]" -ForegroundColor Red
            }
        }

        Write-Host ([Environment]::NewLine + ("[INFO] AppX result: {0} applications removed/partially removed; {1} failed; {2} package records removed; {3} package records failed." -f $removedApps, $failedApps, $removedRecords, $failedRecords)) -ForegroundColor Cyan
        Write-Log -msg "AppX removal summary: $removedApps app groups fully removed; $failedApps app groups had failures; $removedRecords package records removed; $failedRecords package records failed."
        return
    }
    catch {
        Write-Host "[ERROR] AppX workflow failed; AppX removal was not completed: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -msg "AppX workflow failed: $($_.Exception.Message)"
        return
    }
}


# Resolve capability catalog/profile data. Repository checkouts use local files;
# standalone script launches cache the data for this run from the feature branch.
function Resolve-CapabilityDataFile {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RelativePath)

    $localPath = Join-Path -Path $scriptDirectory -ChildPath $RelativePath
    if (Test-Path -LiteralPath $localPath -PathType Leaf) {
        return (Get-Item -LiteralPath $localPath).FullName
    }

    $cacheRoot = Join-Path -Path (Join-Path -Path $script:WIDRoot -ChildPath "CapabilityData") -ChildPath $runId
    $cachePath = Join-Path -Path $cacheRoot -ChildPath $RelativePath
    $cacheDirectory = Split-Path -Path $cachePath -Parent
    New-Item -ItemType Directory -Path $cacheDirectory -Force -ErrorAction Stop | Out-Null
    $relativeUrlPath = $RelativePath -replace "\\", "/"

    foreach ($ref in @("main", "feature/capability-keep-profile")) {
        $url = "https://raw.githubusercontent.com/YAGOPOP/Windows-ISO-Debloater/$ref/$relativeUrlPath"
        $downloadPath = "$cachePath.download"
        try {
            Invoke-WebRequest -Uri $url -OutFile $downloadPath -UseBasicParsing -ErrorAction Stop
            if (-not (Test-Path -LiteralPath $downloadPath -PathType Leaf)) {
                throw "Download completed without creating the expected file."
            }
            Move-Item -LiteralPath $downloadPath -Destination $cachePath -Force -ErrorAction Stop
            Write-Log -msg "Downloaded capability data file '$RelativePath' from repository ref '$ref'."
            return $cachePath
        }
        catch {
            Remove-Item -LiteralPath $downloadPath -Force -ErrorAction SilentlyContinue
            Write-Log -msg "Unable to download capability data file '$RelativePath' from '$ref': $($_.Exception.Message)"
        }
    }

    throw "Capability data file '$RelativePath' was not found locally and could not be downloaded."
}

function Resolve-CapabilitiesMode {
    [CmdletBinding()]
    param([string]$RequestedMode, [string]$ProfilePath)

    if ($RequestedMode) { return $RequestedMode }
    if ($ProfilePath) { return "CustomProfile" }
    if ($noPrompt) { return "Recommended" }

    Write-Host ([Environment]::NewLine + "Windows capability selection mode:") -ForegroundColor Cyan
    Write-Host "  [1] Recommended profile (remove known optional capabilities; keep unknown capabilities)"
    Write-Host "  [2] Interactive selection (choose what to keep)"
    Write-Host "  [3] Custom profile (load a JSON keep profile)"
    do {
        $choice = Read-Host "Select mode [1]"
        if ([string]::IsNullOrWhiteSpace($choice) -or $choice -eq "1") { return "Recommended" }
        if ($choice -eq "2") { return "Interactive" }
        if ($choice -eq "3") { return "CustomProfile" }
        Write-Warning "Enter 1, 2, or 3."
    } while ($true)
}

function Select-CapabilitiesProfileFile {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.InitialDirectory = $scriptDirectory
    $dialog.Filter = "Capability profiles (*.json)|*.json|All files (*.*)|*.*"
    $dialog.Title = "Select Windows capability keep profile"
    $dialog.CheckFileExists = $true
    try {
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $dialog.FileName }
        return $null
    }
    finally { $dialog.Dispose() }
}

function Show-CapabilitiesSelectionDialog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object[]]$Items,
        [Parameter(Mandatory = $true)][hashtable]$RecommendedKeepLookup
    )

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "Windows ISO Debloater - Capability selection"
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
    $form.Size = New-Object System.Drawing.Size(900, 650)
    $form.MinimumSize = New-Object System.Drawing.Size(760, 500)
    $form.ShowInTaskbar = $true

    $description = New-Object System.Windows.Forms.Label
    $description.Location = New-Object System.Drawing.Point(12, 12)
    $description.Size = New-Object System.Drawing.Size(850, 42)
    $description.Text = "Checked capabilities will be kept. Unchecked catalogued optional capabilities will be removed. Unknown capabilities are kept by default; unchecking one is an explicit removal choice."
    $form.Controls.Add($description)

    $list = New-Object System.Windows.Forms.CheckedListBox
    $list.Location = New-Object System.Drawing.Point(12, 60)
    $list.Size = New-Object System.Drawing.Size(860, 475)
    $list.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $list.CheckOnClick = $true
    $list.IntegralHeight = $false
    $list.Tag = $Items

    for ($i = 0; $i -lt $Items.Count; $i++) {
        $item = $Items[$i]
        $kind = if ($item.Protected) { "PROTECTED" } elseif (-not $item.IsKnown) { "UNKNOWN" } else { $item.Category }
        $displayText = if ($item.Name -eq $item.DisplayName) { "{0}  |  {1}" -f $item.Name, $kind } else { "{0}  |  {1}  |  {2}" -f $item.Name, $kind, $item.DisplayName }
        [void]$list.Items.Add($displayText)
        $defaultChecked = [bool]($item.Protected -or $RecommendedKeepLookup.ContainsKey([string]$item.Id) -or -not $item.IsKnown)
        $list.SetItemChecked($i, $defaultChecked)
    }

    $list.add_ItemCheck({
        param($sender, $eventArgs)
        $entry = $sender.Tag[$eventArgs.Index]
        if ($entry.Protected -and $eventArgs.NewValue -eq [System.Windows.Forms.CheckState]::Unchecked) {
            $eventArgs.NewValue = [System.Windows.Forms.CheckState]::Checked
        }
    })
    $form.Controls.Add($list)

    $keepAll = New-Object System.Windows.Forms.Button
    $keepAll.Text = "Keep all"
    $keepAll.Location = New-Object System.Drawing.Point(12, 545)
    $keepAll.Size = New-Object System.Drawing.Size(100, 30)
    $keepAll.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $keepAll.Tag = $list
    $keepAll.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag
        for ($index = 0; $index -lt $targetList.Items.Count; $index++) { $targetList.SetItemChecked($index, $true) }
    })
    $form.Controls.Add($keepAll)

    $recommended = New-Object System.Windows.Forms.Button
    $recommended.Text = "Recommended"
    $recommended.Location = New-Object System.Drawing.Point(120, 545)
    $recommended.Size = New-Object System.Drawing.Size(115, 30)
    $recommended.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $recommended.Tag = [PSCustomObject]@{ List = $list; KeepLookup = $RecommendedKeepLookup }
    $recommended.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag.List
        $recommendedKeepLookup = $sender.Tag.KeepLookup
        $entries = $targetList.Tag
        for ($index = 0; $index -lt $entries.Count; $index++) {
            $entry = $entries[$index]
            $keep = [bool]($entry.Protected -or $recommendedKeepLookup.ContainsKey([string]$entry.Id) -or -not $entry.IsKnown)
            $targetList.SetItemChecked($index, $keep)
        }
    })
    $form.Controls.Add($recommended)

    $clear = New-Object System.Windows.Forms.Button
    $clear.Text = "Clear optional"
    $clear.Location = New-Object System.Drawing.Point(243, 545)
    $clear.Size = New-Object System.Drawing.Size(110, 30)
    $clear.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $clear.Tag = $list
    $clear.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag
        $entries = $targetList.Tag
        for ($index = 0; $index -lt $entries.Count; $index++) {
            if ($entries[$index].IsKnown -and -not $entries[$index].Protected) {
                $targetList.SetItemChecked($index, $false)
            }
        }
    })
    $form.Controls.Add($clear)

    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = "OK"
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ok.Location = New-Object System.Drawing.Point(690, 545)
    $ok.Size = New-Object System.Drawing.Size(85, 30)
    $ok.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
    $form.Controls.Add($ok)

    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = "Cancel"
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $cancel.Location = New-Object System.Drawing.Point(787, 545)
    $cancel.Size = New-Object System.Drawing.Size(85, 30)
    $cancel.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
    $form.Controls.Add($cancel)
    $form.AcceptButton = $ok
    $form.CancelButton = $cancel

    try {
        if ($form.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return $null }

        $keepIds = @()
        $removeIds = @()
        for ($i = 0; $i -lt $Items.Count; $i++) {
            if ($list.GetItemChecked($i)) { $keepIds += [string]$Items[$i].Id }
            elseif (-not $Items[$i].Protected) { $removeIds += [string]$Items[$i].Id }
        }

        $savedProfilePath = $null
        $saveChoice = [System.Windows.Forms.MessageBox]::Show(
            $form,
            "Save this selection as a reusable Windows capability profile?",
            "Save capability profile",
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )
        if ($saveChoice -eq [System.Windows.Forms.DialogResult]::Yes) {
            $saveDialog = New-Object System.Windows.Forms.SaveFileDialog
            $saveDialog.InitialDirectory = $scriptDirectory
            $saveDialog.Filter = "Capability profiles (*.json)|*.json"
            $saveDialog.Title = "Save capability keep profile"
            $saveDialog.FileName = "Capabilities-Custom.json"
            $saveDialog.DefaultExt = "json"
            $saveDialog.AddExtension = $true
            $saveDialog.OverwritePrompt = $true
            try {
                if ($saveDialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                    $savedProfilePath = $saveDialog.FileName
                    $knownIds = @($Items | Where-Object { $_.IsKnown } | ForEach-Object { [string]$_.Id })
                    $keptKnownIds = @($keepIds | Where-Object { $knownIds -contains $_ })
                    $removeAllKnown = ($knownIds.Count -gt 0 -and $keptKnownIds.Count -eq 0)

                    [PSCustomObject]@{
                        SchemaVersion = 1
                        Name = [System.IO.Path]::GetFileNameWithoutExtension($savedProfilePath)
                        Keep = @($keepIds | Sort-Object)
                        Remove = @($removeIds | Sort-Object)
                        RemoveAllKnown = $removeAllKnown
                    } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $savedProfilePath -Encoding UTF8
                }
            }
            finally { $saveDialog.Dispose() }
        }

        return [PSCustomObject]@{
            Keep = @($keepIds)
            Remove = @($removeIds)
            SavedProfilePath = $savedProfilePath
        }
    }
    finally { $form.Dispose() }
}


# Resolve bundled Windows package data files. Repository checkouts use local files;
# standalone script launches cache the data for this run from the package feature branch.
function Resolve-WindowsPackageDataFile {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RelativePath)

    $localPath = Join-Path -Path $scriptDirectory -ChildPath $RelativePath
    if (Test-Path -LiteralPath $localPath -PathType Leaf) {
        return (Get-Item -LiteralPath $localPath).FullName
    }

    $cacheRoot = Join-Path -Path (Join-Path -Path $script:WIDRoot -ChildPath "WindowsPackageData") -ChildPath $runId
    $cachePath = Join-Path -Path $cacheRoot -ChildPath $RelativePath
    $cacheDirectory = Split-Path -Path $cachePath -Parent
    New-Item -ItemType Directory -Path $cacheDirectory -Force -ErrorAction Stop | Out-Null
    $relativeUrlPath = $RelativePath -replace "\\", "/"

    foreach ($ref in @("feature/windows-package-keep-profile", "main")) {
        $url = "https://raw.githubusercontent.com/YAGOPOP/Windows-ISO-Debloater/$ref/$relativeUrlPath"
        $downloadPath = "$cachePath.download"
        try {
            Invoke-WebRequest -Uri $url -OutFile $downloadPath -UseBasicParsing -ErrorAction Stop
            if (-not (Test-Path -LiteralPath $downloadPath -PathType Leaf)) {
                throw "Download completed without creating the expected file."
            }
            Move-Item -LiteralPath $downloadPath -Destination $cachePath -Force -ErrorAction Stop
            Write-Log -msg "Downloaded Windows package data file '$RelativePath' from repository ref '$ref'."
            return $cachePath
        }
        catch {
            Remove-Item -LiteralPath $downloadPath -Force -ErrorAction SilentlyContinue
            Write-Log -msg "Unable to download Windows package data file '$RelativePath' from '$ref': $($_.Exception.Message)"
        }
    }

    throw "Windows package data file '$RelativePath' was not found locally and could not be downloaded."
}

function Resolve-WindowsPackagesMode {
    [CmdletBinding()]
    param([string]$RequestedMode, [string]$ProfilePath)

    if ($RequestedMode) { return $RequestedMode }
    if ($ProfilePath) { return "CustomProfile" }
    if ($noPrompt) { return "Recommended" }

    Write-Host ([Environment]::NewLine + "Windows package selection mode:") -ForegroundColor Cyan
    Write-Host "  [1] Recommended profile (remove known optional Installed packages; preserve unknown packages)"
    Write-Host "  [2] Interactive selection (choose what to keep)"
    Write-Host "  [3] Custom profile (load a JSON keep profile)"
    do {
        $choice = Read-Host "Select mode [1]"
        if ([string]::IsNullOrWhiteSpace($choice) -or $choice -eq "1") { return "Recommended" }
        if ($choice -eq "2") { return "Interactive" }
        if ($choice -eq "3") { return "CustomProfile" }
        Write-Warning "Enter 1, 2, or 3."
    } while ($true)
}

function Select-WindowsPackageProfileFile {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.InitialDirectory = $scriptDirectory
    $dialog.Filter = "Windows package profiles (*.json)|*.json|All files (*.*)|*.*"
    $dialog.Title = "Select Windows package keep profile"
    $dialog.CheckFileExists = $true
    try {
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $dialog.FileName }
        return $null
    }
    finally { $dialog.Dispose() }
}

function Show-WindowsPackageSelectionDialog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object[]]$Items,
        [Parameter(Mandatory = $true)][hashtable]$RecommendedKeepLookup
    )

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "Windows ISO Debloater - Windows package selection"
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
    $form.Size = New-Object System.Drawing.Size(940, 660)
    $form.MinimumSize = New-Object System.Drawing.Size(780, 520)
    $form.ShowInTaskbar = $true

    $description = New-Object System.Windows.Forms.Label
    $description.Location = New-Object System.Drawing.Point(12, 12)
    $description.Size = New-Object System.Drawing.Size(900, 48)
    $description.Text = "Checked packages will be kept. Only catalogued optional packages with Installed records can be removed. Unknown packages and non-Installed package states are always preserved."
    $form.Controls.Add($description)

    $list = New-Object System.Windows.Forms.CheckedListBox
    $list.Location = New-Object System.Drawing.Point(12, 66)
    $list.Size = New-Object System.Drawing.Size(900, 470)
    $list.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $list.CheckOnClick = $true
    $list.IntegralHeight = $false
    $list.Tag = $Items

    for ($i = 0; $i -lt $Items.Count; $i++) {
        $item = $Items[$i]
        $kind = if ($item.Protected) { "PROTECTED" } else { $item.Category }
        $releaseText = if ($item.ReleaseTypes.Count -gt 0) { $item.ReleaseTypes -join ", " } else { "Release type unavailable" }
        $displayText = "{0}  |  {1}  |  {2} Installed record(s)  |  {3}" -f $item.Name, $kind, $item.PackageNames.Count, $releaseText
        [void]$list.Items.Add($displayText)
        $defaultChecked = [bool]($item.Protected -or $RecommendedKeepLookup.ContainsKey([string]$item.Id))
        $list.SetItemChecked($i, $defaultChecked)
    }

    $list.add_ItemCheck({
        param($sender, $eventArgs)
        $entry = $sender.Tag[$eventArgs.Index]
        if ($entry.Protected -and $eventArgs.NewValue -eq [System.Windows.Forms.CheckState]::Unchecked) {
            $eventArgs.NewValue = [System.Windows.Forms.CheckState]::Checked
        }
    })
    $form.Controls.Add($list)

    $keepAll = New-Object System.Windows.Forms.Button
    $keepAll.Text = "Keep all"
    $keepAll.Location = New-Object System.Drawing.Point(12, 548)
    $keepAll.Size = New-Object System.Drawing.Size(100, 30)
    $keepAll.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $keepAll.Tag = $list
    $keepAll.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag
        for ($index = 0; $index -lt $targetList.Items.Count; $index++) { $targetList.SetItemChecked($index, $true) }
    })
    $form.Controls.Add($keepAll)

    $recommended = New-Object System.Windows.Forms.Button
    $recommended.Text = "Recommended"
    $recommended.Location = New-Object System.Drawing.Point(120, 548)
    $recommended.Size = New-Object System.Drawing.Size(115, 30)
    $recommended.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $recommended.Tag = [PSCustomObject]@{ List = $list; KeepLookup = $RecommendedKeepLookup }
    $recommended.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag.List
        $recommendedKeepLookup = $sender.Tag.KeepLookup
        $entries = $targetList.Tag
        for ($index = 0; $index -lt $entries.Count; $index++) {
            $entry = $entries[$index]
            $keep = [bool]($entry.Protected -or $recommendedKeepLookup.ContainsKey([string]$entry.Id))
            $targetList.SetItemChecked($index, $keep)
        }
    })
    $form.Controls.Add($recommended)

    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = "OK"
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ok.Location = New-Object System.Drawing.Point(728, 548)
    $ok.Size = New-Object System.Drawing.Size(85, 30)
    $ok.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
    $form.Controls.Add($ok)

    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = "Cancel"
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $cancel.Location = New-Object System.Drawing.Point(827, 548)
    $cancel.Size = New-Object System.Drawing.Size(85, 30)
    $cancel.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
    $form.Controls.Add($cancel)
    $form.AcceptButton = $ok
    $form.CancelButton = $cancel

    try {
        if ($form.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return $null }

        $keepIds = @()
        for ($i = 0; $i -lt $Items.Count; $i++) {
            if ($list.GetItemChecked($i)) { $keepIds += [string]$Items[$i].Id }
        }

        $savedProfilePath = $null
        $saveChoice = [System.Windows.Forms.MessageBox]::Show(
            $form,
            "Save this selection as a reusable Windows package profile?",
            "Save Windows package profile",
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )
        if ($saveChoice -eq [System.Windows.Forms.DialogResult]::Yes) {
            $saveDialog = New-Object System.Windows.Forms.SaveFileDialog
            $saveDialog.InitialDirectory = $scriptDirectory
            $saveDialog.Filter = "Windows package profiles (*.json)|*.json"
            $saveDialog.Title = "Save Windows package keep profile"
            $saveDialog.FileName = "WindowsPackages-Custom.json"
            $saveDialog.DefaultExt = "json"
            $saveDialog.AddExtension = $true
            $saveDialog.OverwritePrompt = $true
            try {
                if ($saveDialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                    $savedProfilePath = $saveDialog.FileName
                    $knownIds = @($Items | ForEach-Object { [string]$_.Id })
                    $keptKnownIds = @($keepIds | Where-Object { $knownIds -contains $_ })
                    $removeAllKnown = ($knownIds.Count -gt 0 -and $keptKnownIds.Count -eq 0)

                    [PSCustomObject]@{
                        SchemaVersion = 1
                        Name = [System.IO.Path]::GetFileNameWithoutExtension($savedProfilePath)
                        Keep = @($keepIds | Sort-Object)
                        RemoveAllKnown = $removeAllKnown
                    } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $savedProfilePath -Encoding UTF8
                }
            }
            finally { $saveDialog.Dispose() }
        }

        return [PSCustomObject]@{
            Keep = @($keepIds)
            SavedProfilePath = $savedProfilePath
        }
    }
    finally { $form.Dispose() }
}

function Invoke-WindowsPackageRemovalWorkflow {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$MountPath, [string]$Language)

    try {
        Write-Host ([Environment]::NewLine + "[INFO] Inventorying Windows packages...") -ForegroundColor Cyan
        Write-Log -msg "Inventorying Windows packages"

        $allPackages = @(Get-WIDWindowsPackages -MountPath $MountPath)
        $installedPackages = @($allPackages | Where-Object { ([string]$_.PackageState).Trim() -ieq "Installed" })
        $nonInstalledPackages = @($allPackages | Where-Object { ([string]$_.PackageState).Trim() -ine "Installed" })
        Write-Log -msg "Windows package inventory contains $($allPackages.Count) records; $($installedPackages.Count) Installed; $($nonInstalledPackages.Count) in other states."

        if ($allPackages.Count -eq 0) {
            Write-Host "  No Windows package records were returned by DISM." -ForegroundColor Yellow
            Write-Log -msg "Windows package inventory was empty; package removal skipped."
            return
        }

        $catalogPath = Resolve-WindowsPackageDataFile -RelativePath "Data/WindowsPackageCatalog.json"
        $catalogDocument = Get-Content -LiteralPath $catalogPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($catalogDocument.SchemaVersion -ne 1 -or $null -eq $catalogDocument.PSObject.Properties["Packages"]) {
            throw "Unsupported or invalid Windows package catalog schema in '$catalogPath'."
        }

        $catalogById = @{}
        foreach ($catalogItem in @($catalogDocument.Packages)) {
            if ([string]::IsNullOrWhiteSpace([string]$catalogItem.Id) -or
                [string]::IsNullOrWhiteSpace([string]$catalogItem.Name) -or
                $null -eq $catalogItem.NamePatterns -or @($catalogItem.NamePatterns).Count -eq 0) {
                throw "Windows package catalog contains an entry without Id, Name, or NamePatterns."
            }

            $id = [string]$catalogItem.Id
            if ($catalogById.ContainsKey($id)) { throw "Duplicate Windows package catalog Id '$id'." }
            $catalogById[$id] = $catalogItem
        }

        $recommendedProfilePath = Resolve-WindowsPackageDataFile -RelativePath "Profiles/WindowsPackages/Recommended.json"
        $recommendedProfileData = Import-RecommendedKeepProfile -Path $recommendedProfilePath -ProfileType "Windows package" -CatalogById $catalogById

        $groups = @{}
        $unknownInstalled = 0
        $invalidRecords = 0
        $ambiguousInstalled = 0
        $nonInstalledStates = @{}

        foreach ($package in $allPackages) {
            $packageName = [string]$package.PackageName
            $packageState = ([string]$package.PackageState).Trim()
            if ([string]::IsNullOrWhiteSpace($packageName) -or [string]::IsNullOrWhiteSpace($packageState)) {
                $invalidRecords++
                Write-Log -msg "Preserving a Windows package record with missing PackageName or PackageState."
                continue
            }

            if ($packageState -ine "Installed") {
                if (-not $nonInstalledStates.ContainsKey($packageState)) { $nonInstalledStates[$packageState] = 0 }
                $nonInstalledStates[$packageState]++
            }

            $matchedCatalog = @()
            foreach ($catalogItem in @($catalogDocument.Packages)) {
                $matched = $false
                foreach ($patternTemplate in @($catalogItem.NamePatterns)) {
                    $pattern = ([string]$patternTemplate).Replace("{Language}", [string]$Language)
                    if ($packageName -like $pattern) {
                        $matched = $true
                        break
                    }
                }
                if ($matched) { $matchedCatalog += $catalogItem }
            }

            if ($matchedCatalog.Count -gt 1) {
                if ($packageState -ieq "Installed") { $ambiguousInstalled++ }
                Write-Log -msg "Windows package '$packageName' matched multiple catalog entries; preserving it as ambiguous."
                continue
            }
            if ($matchedCatalog.Count -eq 0) {
                if ($packageState -ieq "Installed") { $unknownInstalled++ }
                continue
            }
            if ($packageState -ine "Installed") {
                Write-Log -msg "Preserving catalogued Windows package '$packageName' because its state is '$packageState', not Installed."
                continue
            }

            $catalogItem = $matchedCatalog[0]
            $logicalId = [string]$catalogItem.Id
            if (-not $groups.ContainsKey($logicalId)) {
                $groups[$logicalId] = [PSCustomObject]@{
                    Id = $logicalId
                    Name = [string]$catalogItem.Name
                    Category = if ([string]::IsNullOrWhiteSpace([string]$catalogItem.Category)) { "Other" } else { [string]$catalogItem.Category }
                    Description = [string]$catalogItem.Description
                    IsKnown = $true
                    Protected = [bool]$catalogItem.Protected
                    PackageNames = @()
                    ReleaseTypes = @()
                }
            }

            if ($groups[$logicalId].PackageNames -notcontains $packageName) {
                $groups[$logicalId].PackageNames += $packageName
            }
            $releaseType = [string]$package.ReleaseType
            if (-not [string]::IsNullOrWhiteSpace($releaseType) -and $groups[$logicalId].ReleaseTypes -notcontains $releaseType) {
                $groups[$logicalId].ReleaseTypes += $releaseType
            }
        }

        $stateSummary = @($nonInstalledStates.Keys | Sort-Object | ForEach-Object { "$_=$($nonInstalledStates[$_])" }) -join ", "
        if (-not $stateSummary) { $stateSummary = "none" }

        Write-Host ([Environment]::NewLine + "[INFO] Windows package inventory") -ForegroundColor Cyan
        Write-Host "  Records: $($allPackages.Count); Installed: $($installedPackages.Count); other states: $($nonInstalledPackages.Count) ($stateSummary)" -ForegroundColor DarkGray
        Write-Host "  Unknown Installed records preserved: $unknownInstalled; ambiguous Installed records preserved: $ambiguousInstalled; invalid records preserved: $invalidRecords." -ForegroundColor DarkGray
        Write-Log -msg "Windows package inventory summary: $($allPackages.Count) total; $($installedPackages.Count) Installed; other states: $stateSummary; $unknownInstalled unknown Installed; $ambiguousInstalled ambiguous Installed; $invalidRecords invalid."

        if ($groups.Count -eq 0) {
            Write-Host "  No catalogued Installed Windows packages are eligible for removal." -ForegroundColor Yellow
            Write-Log -msg "No catalogued Installed Windows package groups found; removal skipped."
            return
        }

        $mode = Resolve-WindowsPackagesMode -RequestedMode $WindowsPackagesMode -ProfilePath $WindowsPackagesProfilePath
        $profileName = $mode
        $keepIds = @()

        if ($mode -eq "Interactive") {
            $selectionItems = @($groups.Values | Sort-Object Category, Name)
            $selection = Show-WindowsPackageSelectionDialog -Items $selectionItems -RecommendedKeepLookup $recommendedProfileData.KeepLookup
            if ($null -eq $selection) {
                Write-Host "  Windows package selection cancelled; no packages were removed." -ForegroundColor Yellow
                Write-Log -msg "Interactive Windows package selection cancelled."
                return
            }
            $keepIds = @($selection.Keep)
            if ($selection.SavedProfilePath) {
                Write-Host "  Saved Windows package profile: $($selection.SavedProfilePath)" -ForegroundColor Green
                Write-Log -msg "Saved Windows package profile: $($selection.SavedProfilePath)"
            }
            $profileName = "Interactive selection"
        }
        else {
            if ($mode -eq "Recommended") {
                $profilePath = $recommendedProfileData.Path
            }
            elseif ($mode -eq "CustomProfile") {
                $profilePath = $WindowsPackagesProfilePath
                if (-not $profilePath) { $profilePath = Select-WindowsPackageProfileFile }
                if (-not $profilePath) {
                    Write-Host "  No Windows package profile selected; no packages were removed." -ForegroundColor Yellow
                    Write-Log -msg "Custom Windows package profile selection cancelled."
                    return
                }
                if (-not [System.IO.Path]::IsPathRooted($profilePath)) {
                    $profilePath = Join-Path -Path (Get-Location).Path -ChildPath $profilePath
                }
                $profilePath = (Resolve-Path -LiteralPath $profilePath -ErrorAction Stop).Path
            }
            else {
                throw "Unsupported Windows package mode '$mode'."
            }

            $profile = if ($mode -eq "Recommended") { $recommendedProfileData.Profile } else { Get-Content -LiteralPath $profilePath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop }
            if ($profile.SchemaVersion -ne 1 -or $null -eq $profile.PSObject.Properties["Keep"]) {
                throw "Windows package profile '$profilePath' must use SchemaVersion 1 and contain a Keep array."
            }

            $keepIds = @($profile.Keep | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $availableCatalogIds = @($groups.Values | ForEach-Object { [string]$_.Id } | Sort-Object -Unique)
            $availableKeepIds = @($keepIds | Where-Object { $availableCatalogIds -contains $_ })
            if ($mode -eq "CustomProfile" -and $availableCatalogIds.Count -gt 0 -and $availableKeepIds.Count -eq 0 -and -not [bool]$profile.RemoveAllKnown) {
                throw "Windows package profile keeps no catalogued package present in this image. Add RemoveAllKnown=true to explicitly allow removing every known optional package."
            }

            foreach ($id in $keepIds) {
                if (-not $catalogById.ContainsKey([string]$id)) {
                    throw "Windows package profile contains unknown catalog ID '$id'. Check the ID against Data/WindowsPackageCatalog.json."
                }
            }
            $profileName = if ($profile.Name) { [string]$profile.Name } else { $mode }
        }

        $keepLookup = @{}
        foreach ($id in $keepIds) { $keepLookup[[string]$id] = $true }

        $removalPlan = @()
        $keptCount = 0
        foreach ($group in $groups.Values) {
            $shouldRemove = (-not $keepLookup.ContainsKey([string]$group.Id)) -and (-not $group.Protected)
            if ($shouldRemove) { $removalPlan += $group } else { $keptCount++ }
        }

        $packageInstancesToRemove = 0
        foreach ($group in $removalPlan) { $packageInstancesToRemove += $group.PackageNames.Count }

        Write-Host ([Environment]::NewLine + "[INFO] Windows package profile: $profileName") -ForegroundColor Cyan
        Write-Host "  Plan: keep $keptCount logical packages; remove $($removalPlan.Count) logical packages ($packageInstancesToRemove Installed package records)." -ForegroundColor DarkGray
        Write-Log -msg "Windows package profile '$profileName': $($groups.Count) catalogued Installed logical packages; $keptCount kept; $($removalPlan.Count) selected for removal; $packageInstancesToRemove Installed records."

        if ($removalPlan.Count -eq 0) {
            Write-Host "  No Windows packages are selected for removal." -ForegroundColor Green
            Write-Log -msg "Windows package removal plan is empty."
            return
        }

        Write-Host ([Environment]::NewLine + "  Windows package removal preview:") -ForegroundColor Yellow
        foreach ($group in @($removalPlan | Sort-Object Category, Name)) {
            $releaseText = if ($group.ReleaseTypes.Count -gt 0) { $group.ReleaseTypes -join ", " } else { "Release type unavailable" }
            Write-Host ("    - {0} ({1} Installed record(s); {2})" -f $group.Name, $group.PackageNames.Count, $releaseText)
        }

        if (-not $noPrompt) {
            $confirm = Get-Confirmation -Question "Apply this Windows package removal plan?" -DefaultValue $true -Description "$($removalPlan.Count) logical packages / $packageInstancesToRemove Installed records will be removed"
            if (-not $confirm) {
                Write-Host "  Windows package removal skipped by user." -ForegroundColor Yellow
                Write-Log -msg "Windows package removal plan declined by user."
                return
            }
        }

        $removedGroups = 0
        $partialGroups = 0
        $failedGroups = 0
        $removedRecords = 0
        $failedRecords = 0
        $orderedPlan = @($removalPlan | Sort-Object Category, Name)

        for ($index = 0; $index -lt $orderedPlan.Count; $index++) {
            $group = $orderedPlan[$index]
            $counter = "[{0}/{1}]" -f ($index + 1), $orderedPlan.Count
            Write-Host ("  {0} {1}" -f $counter, $group.Name) -NoNewline

            $groupFailures = 0
            $lastFailureMessage = $null
            foreach ($packageName in @($group.PackageNames | Sort-Object)) {
                try {
                    Remove-WIDWindowsPackage -MountPath $MountPath -PackageName $packageName -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
                    $removedRecords++
                    Write-Log -msg "Removed Windows package '$($group.Name)' (internal identity '$packageName')."
                }
                catch {
                    $groupFailures++
                    $failedRecords++
                    $lastFailureMessage = $_.Exception.Message
                    Write-Log -msg "Failed to remove Windows package '$($group.Name)' (internal identity '$packageName'): $lastFailureMessage"
                }
            }

            if ($groupFailures -eq 0) {
                $removedGroups++
                Write-Host " [REMOVED]" -ForegroundColor Green
            }
            elseif ($groupFailures -lt $group.PackageNames.Count) {
                $partialGroups++
                $shortFailure = ($lastFailureMessage -replace '\s+', ' ').Trim()
                if ($shortFailure.Length -gt 110) { $shortFailure = $shortFailure.Substring(0, 107) + "..." }
                Write-Host (" [PARTIAL: {0}]" -f $shortFailure) -ForegroundColor Yellow
            }
            else {
                $failedGroups++
                $shortFailure = ($lastFailureMessage -replace '\s+', ' ').Trim()
                if ($shortFailure.Length -gt 110) { $shortFailure = $shortFailure.Substring(0, 107) + "..." }
                Write-Host (" [FAILED: {0}]" -f $shortFailure) -ForegroundColor Red
            }
        }

        Write-Host ([Environment]::NewLine + ("[INFO] Windows package result: {0} groups removed; {1} partial; {2} failed; {3} package records removed; {4} failed." -f $removedGroups, $partialGroups, $failedGroups, $removedRecords, $failedRecords)) -ForegroundColor Cyan
        Write-Log -msg "Windows package removal summary: $removedGroups groups removed; $partialGroups partial; $failedGroups failed; $removedRecords records removed; $failedRecords records failed."
        return
    }
    catch {
        Write-Host "[ERROR] Windows package workflow failed; package removal was not completed: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -msg "Windows package workflow failed: $($_.Exception.Message)"
        return
    }
}


function Invoke-CapabilityRemovalWorkflow {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$MountPath, [string]$Language)

    try {
        Write-Host ([Environment]::NewLine + "[INFO] Inventorying installed Windows capabilities...") -ForegroundColor Cyan
        Write-Log -msg "Inventorying Windows capabilities"

        $allCapabilities = @(Get-WIDWindowsCapabilities -MountPath $MountPath)
        $inventory = @($allCapabilities | Where-Object { [string]$_.State -eq "Installed" })
        $notInstalledCount = $allCapabilities.Count - $inventory.Count
        Write-Log -msg "Windows capability inventory contains $($allCapabilities.Count) records; $($inventory.Count) installed; $notInstalledCount not installed."

        if ($inventory.Count -eq 0) {
            Write-Host "  No installed Windows capabilities were found." -ForegroundColor Yellow
            Write-Log -msg "No installed capabilities found; capability removal skipped."
            return
        }

        $catalogPath = Resolve-CapabilityDataFile -RelativePath "Data/CapabilityCatalog.json"
        $catalogDocument = Get-Content -LiteralPath $catalogPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($catalogDocument.SchemaVersion -ne 1 -or $null -eq $catalogDocument.Capabilities) {
            throw "Unsupported or invalid capability catalog schema in '$catalogPath'."
        }

        $catalogById = @{}
        foreach ($catalogItem in @($catalogDocument.Capabilities)) {
            if ([string]::IsNullOrWhiteSpace([string]$catalogItem.Id) -or
                [string]::IsNullOrWhiteSpace([string]$catalogItem.Name) -or
                $null -eq $catalogItem.NamePatterns -or @($catalogItem.NamePatterns).Count -eq 0) {
                throw "Capability catalog contains an entry without Id, Name, or NamePatterns."
            }

            $id = [string]$catalogItem.Id
            if ($catalogById.ContainsKey($id)) { throw "Duplicate capability catalog Id '$id'." }
            $catalogById[$id] = $catalogItem
        }

        $recommendedProfilePath = Resolve-CapabilityDataFile -RelativePath "Profiles/Capabilities/Recommended.json"
        $recommendedProfileData = Import-RecommendedKeepProfile -Path $recommendedProfilePath -ProfileType "Windows capability" -CatalogById $catalogById

        $groups = @{}
        $invalidRecords = 0
        $ambiguousRecords = 0
        foreach ($capability in $inventory) {
            $capabilityName = [string]$capability.Name
            if ([string]::IsNullOrWhiteSpace($capabilityName)) {
                $invalidRecords++
                Write-Log -msg "Preserving an installed capability record with a missing Name."
                continue
            }

            $matchedCatalog = @()
            foreach ($catalogItem in @($catalogDocument.Capabilities)) {
                $matched = $false
                foreach ($patternTemplate in @($catalogItem.NamePatterns)) {
                    $pattern = ([string]$patternTemplate).Replace("{Language}", [string]$Language)
                    if ($capabilityName -like $pattern) {
                        $matched = $true
                        break
                    }
                }
                if ($matched) { $matchedCatalog += $catalogItem }
            }

            if ($matchedCatalog.Count -gt 1) {
                $ambiguousRecords++
                Write-Log -msg "Capability '$capabilityName' matched multiple catalog entries; preserving it as unknown."
                $catalogItem = $null
            }
            elseif ($matchedCatalog.Count -eq 1) {
                $catalogItem = $matchedCatalog[0]
            }
            else {
                $catalogItem = $null
            }

            if ($catalogItem) {
                $logicalId = [string]$catalogItem.Id
                $friendlyName = [string]$catalogItem.Name
                $category = [string]$catalogItem.Category
                $isKnown = $true
                $protected = [bool]$catalogItem.Protected
            }
            else {
                $logicalId = "capability:$capabilityName"
                $actualDisplayName = [string]$capability.DisplayName
                if ([string]::IsNullOrWhiteSpace($actualDisplayName)) { $actualDisplayName = $capabilityName }
                $friendlyName = $actualDisplayName
                $category = "Unknown"
                $isKnown = $false
                $protected = $false
            }

            if (-not $groups.ContainsKey($logicalId)) {
                $resolvedCategory = if ([string]::IsNullOrWhiteSpace($category)) { "Other" } else { $category }
                $groups[$logicalId] = [PSCustomObject]@{
                    Id = $logicalId
                    Name = $friendlyName
                    DisplayName = $capabilityName
                    Category = $resolvedCategory
                    IsKnown = $isKnown
                    Protected = $protected
                    CapabilityNames = @()
                }
            }

            if ($groups[$logicalId].CapabilityNames -notcontains $capabilityName) {
                $groups[$logicalId].CapabilityNames += $capabilityName
            }
        }

        if ($groups.Count -eq 0) {
            Write-Host "  No installed capability records with usable identifiers were found; nothing will be removed." -ForegroundColor Yellow
            Write-Log -msg "No installed capabilities with usable Name values; capability removal skipped."
            return
        }

        $mode = Resolve-CapabilitiesMode -RequestedMode $CapabilitiesMode -ProfilePath $CapabilitiesProfilePath
        $profileName = $mode
        $keepIds = @()
        $removeIds = @()

        if ($mode -eq "Interactive") {
            $selectionItems = @($groups.Values | Sort-Object Category, Name)
            $selection = Show-CapabilitiesSelectionDialog -Items $selectionItems -RecommendedKeepLookup $recommendedProfileData.KeepLookup
            if ($null -eq $selection) {
                Write-Host "  Capability selection cancelled; no capabilities were removed." -ForegroundColor Yellow
                Write-Log -msg "Interactive capability selection cancelled."
                return
            }
            $keepIds = @($selection.Keep)
            $removeIds = @($selection.Remove)
            if ($selection.SavedProfilePath) {
                Write-Host "  Saved capability profile: $($selection.SavedProfilePath)" -ForegroundColor Green
                Write-Log -msg "Saved capability profile: $($selection.SavedProfilePath)"
            }
            $profileName = "Interactive selection"
        }
        else {
            if ($mode -eq "Recommended") {
                $profilePath = $recommendedProfileData.Path
            }
            elseif ($mode -eq "CustomProfile") {
                $profilePath = $CapabilitiesProfilePath
                if (-not $profilePath) { $profilePath = Select-CapabilitiesProfileFile }
                if (-not $profilePath) {
                    Write-Host "  No capability profile selected; no capabilities were removed." -ForegroundColor Yellow
                    Write-Log -msg "Custom capability profile selection cancelled."
                    return
                }
                if (-not [System.IO.Path]::IsPathRooted($profilePath)) {
                    $profilePath = Join-Path -Path (Get-Location).Path -ChildPath $profilePath
                }
                $profilePath = (Resolve-Path -LiteralPath $profilePath -ErrorAction Stop).Path
            }
            else { throw "Unsupported capabilities mode '$mode'." }

            $profile = if ($mode -eq "Recommended") { $recommendedProfileData.Profile } else { Get-Content -LiteralPath $profilePath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop }
            if ($profile.SchemaVersion -ne 1 -or $null -eq $profile.PSObject.Properties["Keep"]) {
                throw "Capability profile '$profilePath' must use SchemaVersion 1 and contain a Keep array."
            }

            $keepIds = @($profile.Keep | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $availableCatalogIds = @($groups.Values | Where-Object { $_.IsKnown } | ForEach-Object { [string]$_.Id } | Sort-Object -Unique)
            $availableCatalogKeepIds = @($keepIds | Where-Object { $availableCatalogIds -contains $_ })
            if ($mode -eq "CustomProfile" -and $availableCatalogIds.Count -gt 0 -and $availableCatalogKeepIds.Count -eq 0 -and -not [bool]$profile.RemoveAllKnown) {
                throw "Capability profile keeps no catalogued capability present in this image. Add RemoveAllKnown=true to explicitly allow removing every known optional capability."
            }

            if ($null -ne $profile.Remove) {
                $removeIds = @($profile.Remove | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            }

            foreach ($id in @($keepIds) + @($removeIds)) {
                if (-not $catalogById.ContainsKey([string]$id) -and [string]$id -notmatch '^capability:.+') {
                    throw "Capability profile contains unknown catalog ID '$id'. Check the ID against Data/CapabilityCatalog.json."
                }
            }

            $profileName = if ($profile.Name) { [string]$profile.Name } else { $mode }
            $keepLookupCheck = @{}
            foreach ($id in $keepIds) { $keepLookupCheck[[string]$id] = $true }
            foreach ($id in $removeIds) {
                if ($keepLookupCheck.ContainsKey([string]$id)) {
                    throw "Capability profile lists '$id' in both Keep and Remove."
                }
            }
        }

        $keepLookup = @{}
        foreach ($id in $keepIds) { $keepLookup[[string]$id] = $true }
        $removeLookup = @{}
        foreach ($id in $removeIds) { $removeLookup[[string]$id] = $true }

        $removalPlan = @()
        $keptCount = 0
        $unknownCount = 0
        foreach ($group in $groups.Values) {
            if (-not $group.IsKnown) { $unknownCount++ }

            if ($group.Protected) {
                $shouldRemove = $false
                if ($removeLookup.ContainsKey([string]$group.Id)) {
                    Write-Log -msg "Ignoring removal request for protected capability '$($group.Name)'."
                }
            }
            elseif ($group.IsKnown) {
                $shouldRemove = -not $keepLookup.ContainsKey([string]$group.Id)
            }
            else {
                $shouldRemove = $removeLookup.ContainsKey([string]$group.Id)
            }

            if ($shouldRemove) { $removalPlan += $group } else { $keptCount++ }
        }

        $capabilityInstancesToRemove = 0
        foreach ($group in $removalPlan) { $capabilityInstancesToRemove += $group.CapabilityNames.Count }

        Write-Host ([Environment]::NewLine + "[INFO] Windows capability profile: $profileName") -ForegroundColor Cyan
        Write-Host "  Inventory: $($allCapabilities.Count) capability records; $($inventory.Count) installed; $($groups.Count) logical capabilities; $unknownCount unknown; $invalidRecords invalid; $ambiguousRecords ambiguous (preserved)." -ForegroundColor DarkGray
        Write-Host "  Plan: keep $keptCount capabilities; remove $($removalPlan.Count) capabilities ($capabilityInstancesToRemove installed records)." -ForegroundColor DarkGray
        Write-Log -msg "Capability profile '$profileName': $($groups.Count) logical capabilities; $keptCount kept; $($removalPlan.Count) selected for removal; $unknownCount unknown; $invalidRecords invalid; $ambiguousRecords ambiguous."

        if ($removalPlan.Count -eq 0) {
            Write-Host "  No Windows capabilities are selected for removal." -ForegroundColor Green
            Write-Log -msg "Capability removal plan is empty."
            return
        }

        Write-Host ([Environment]::NewLine + "  Capability removal preview:") -ForegroundColor Yellow
        foreach ($group in @($removalPlan | Sort-Object Category, Name)) {
            Write-Host ("    - {0} ({1} installed capability records)" -f $group.Name, $group.CapabilityNames.Count)
        }

        if (-not $noPrompt) {
            $confirm = Get-Confirmation -Question "Apply this Windows capability removal plan?" -DefaultValue $true -Description "$($removalPlan.Count) capabilities will be removed"
            if (-not $confirm) {
                Write-Host "  Capability removal skipped by user." -ForegroundColor Yellow
                Write-Log -msg "Capability removal plan declined by user."
                return
            }
        }

        $removedCapabilities = 0
        $failedCapabilities = 0
        $removedRecords = 0
        $failedRecords = 0
        $orderedPlan = @($removalPlan | Sort-Object Category, Name)
        for ($index = 0; $index -lt $orderedPlan.Count; $index++) {
            $group = $orderedPlan[$index]
            $counter = "[{0}/{1}]" -f ($index + 1), $orderedPlan.Count
            Write-Host ("  {0} {1}" -f $counter, $group.Name) -NoNewline

            $groupFailures = 0
            foreach ($capabilityName in $group.CapabilityNames) {
                try {
                    Remove-WIDWindowsCapability -MountPath $MountPath -CapabilityName $capabilityName -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
                    $removedRecords++
                    Write-Log -msg "Removed capability '$($group.Name)' (internal capability identifier '$capabilityName')."
                }
                catch {
                    $groupFailures++
                    $failedRecords++
                    Write-Log -msg "Failed to remove capability '$($group.Name)' (internal capability identifier '$capabilityName'): $($_.Exception.Message)"
                }
            }

            if ($groupFailures -eq 0) {
                $removedCapabilities++
                Write-Host " [REMOVED]" -ForegroundColor Green
            }
            elseif ($groupFailures -lt $group.CapabilityNames.Count) {
                $failedCapabilities++
                Write-Host " [PARTIAL]" -ForegroundColor Yellow
            }
            else {
                $failedCapabilities++
                Write-Host " [FAILED]" -ForegroundColor Red
            }
        }

        Write-Host ([Environment]::NewLine + ("[INFO] Capability result: {0} capabilities removed/partially removed; {1} failed; {2} records removed; {3} records failed." -f $removedCapabilities, $failedCapabilities, $removedRecords, $failedRecords)) -ForegroundColor Cyan
        Write-Log -msg "Capability removal summary: $removedCapabilities groups fully removed; $failedCapabilities groups had failures; $removedRecords records removed; $failedRecords records failed."
        return
    }
    catch {
        Write-Host "[ERROR] Capability workflow failed; capability removal was not completed: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -msg "Capability workflow failed: $($_.Exception.Message)"
        return
    }
}


# Remove AppX applications using an inventory-driven keep profile.
if ($DoAppxRemove) {
    Invoke-AppxRemovalWorkflow -MountPath $installMountDir 
} else {
    Write-Log -msg "Skipped AppX removal"
}

# Remove Windows capabilities using their independent inventory/catalog/profile workflow.
if ($DoCapabilitiesRemove) {
    Invoke-CapabilityRemovalWorkflow -MountPath $installMountDir -Language $langCode 
} else {
    Write-Log -msg "Skipped Windows capability removal"
}

# Windows Packages use their own inventory/catalog/keep-profile workflow.
if ($DoWindowsPackagesRemove) {
    Invoke-WindowsPackageRemovalWorkflow -MountPath $installMountDir -Language $langCode 
} else {
    Write-Log -msg "Skipped Windows package removal"
}


# Remove AI components
if ($buildNumber -ge 22000) {
    if ($DoAIRemove) {
        Write-Host ("`n[INFO] Removing AI components...") -ForegroundColor Cyan
        Write-Log -msg "Removing AI components"

        # Remove AI Packages
        # AI-related provisioned packages (case-insensitive alphabetical order).
        $AIpatterns = @(
            "Microsoft.Copilot*",
            "Microsoft.Edge.GameAssist*",
            "Microsoft.Office.ActionsServer*",
            "Microsoft.Windows.Ai.Copilot.Provider*",
            "Microsoft.Windows.Copilot*",
            "Microsoft.WritingAssistant*",
            "MicrosoftWindows.Client.AIX*",
            "MicrosoftWindows.Client.CoPilot*",
            "MicrosoftWindows.Client.CoreAI*"
        )
        Write-Host "  - Removing Provisioned AI packages..." -ForegroundColor DarkGray
        Write-Log -msg "Removing Provisioned AI packages"

        # Enumerate provisioned AppX packages once, then match every AI pattern
        # against the same object inventory.
        $aiInventoryAvailable = $true
        try {
            $aiInventory = @(Get-WIDProvisionedAppxPackages -MountPath $installMountDir)
            Write-Log -msg "Enumerated $($aiInventory.Count) provisioned AppX objects for AI component matching."
        }
        catch {
            $aiInventoryAvailable = $false
            Write-Log -msg "Failed to enumerate provisioned AppX packages for AI removal: $($_.Exception.Message)"
            Write-Host "  [ERROR] Unable to enumerate provisioned AI packages; package removal skipped." -ForegroundColor Red
        }

        if ($aiInventoryAvailable) {
            $aiPatternResults = @()
            $aiCandidates = @{}

            for ($i = 0; $i -lt $AIpatterns.Count; $i++) {
                $pattern = $AIpatterns[$i]
                $matchedPackages = @(
                    $aiInventory | Where-Object {
                        $null -ne $_.PackageName -and $_.PackageName -like $pattern
                    }
                )

                $aiPatternResults += [PSCustomObject]@{
                    Pattern = $pattern
                    Matches = $matchedPackages.Count
                    Removed = 0
                    Failed = 0
                }

                foreach ($package in $matchedPackages) {
                    $packageName = [string]$package.PackageName
                    if ([string]::IsNullOrWhiteSpace($packageName)) {
                        continue
                    }

                    if (-not $aiCandidates.ContainsKey($packageName)) {
                        $aiCandidates[$packageName] = [PSCustomObject]@{
                            Package = $package
                            Name = $packageName
                            PatternIndexes = @()
                        }
                    }

                    $candidate = $aiCandidates[$packageName]
                    if ($candidate.PatternIndexes -notcontains $i) {
                        $candidate.PatternIndexes += $i
                    }
                }
            }

            $aiRemoved = 0
            $aiFailed = 0

            foreach ($candidate in $aiCandidates.Values) {
                try {
                    Remove-WIDProvisionedAppxPackage -MountPath $installMountDir -PackageName $candidate.Name -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM

                    $aiRemoved++
                    foreach ($patternIndex in $candidate.PatternIndexes) {
                        $aiPatternResults[$patternIndex].Removed++
                    }
                }
                catch {
                    $aiFailed++
                    Write-Log -msg "Removing provisioned AI package '$($candidate.Name)' failed: $($_.Exception.Message)"
                    foreach ($patternIndex in $candidate.PatternIndexes) {
                        $aiPatternResults[$patternIndex].Failed++
                    }
                }
            }

            for ($i = 0; $i -lt $aiPatternResults.Count; $i++) {
                $result = $aiPatternResults[$i]
                if ($result.Matches -eq 0) {
                    Write-Log -msg "AI package pattern not found: $($result.Pattern)"
                }
                elseif ($result.Failed -gt 0) {
                    Write-Log -msg "AI package pattern '$($result.Pattern)': $($result.Removed) removed, $($result.Failed) failed."
                }
                else {
                    Write-Log -msg "AI package pattern '$($result.Pattern)': $($result.Removed) removed."
                }
            }

            $aiAbsentPatterns = @($aiPatternResults | Where-Object { $_.Matches -eq 0 }).Count
            Write-Log -msg "AI AppX summary: $($aiInventory.Count) objects enumerated; $($aiCandidates.Count) unique matches; $aiRemoved removed; $aiFailed failed; $aiAbsentPatterns patterns not found."
        }
        # Modifying reg keys
        Write-Host "  - Tweaking registry..." -ForegroundColor DarkGray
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
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint" /v "DisableImageCreator" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint" /v "DisableGenerativeFill" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint" /v "DisableGenerativeErase" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint" /v "DisableRemoveBackground" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Disable AI in other apps
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\AppPrivacy" /v "LetAppsAccessSystemAIModels" /t REG_DWORD /d "2" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\AppPrivacy" /v "LetAppsAccessGenerativeAI" /t REG_DWORD /d "2" /f 2>&1 | Write-Log
            # Disable AI access
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\generativeAI" /v "Value" /t REG_SZ /d "Deny" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\systemAIModels" /v "Value" /t REG_SZ /d "Deny" /f 2>&1 | Write-Log
            # Disable AI in Edge
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "HubsSidebarEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "CopilotPageContext" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "CopilotCDPPageContext" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "EdgeHistoryAISearchEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "BuiltInAIAPIsEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "AIGenThemesEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "ShareBrowsingHistoryWithCopilotSearchAllowed" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            # Disable AI in Search
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "DisableClickToDo" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Disable WSAIFabricSvc directly in the offline SYSTEM hive using reg.exe only.
            # Check every stored control set, including LastKnownGood.
            $controlSetQuery = & reg.exe query "HKLM\zSYSTEM" 2>&1
            $controlSetQueryExitCode = $LASTEXITCODE
            $controlSetQuery | Write-Log

            if ($controlSetQueryExitCode -ne 0) {
                throw "Failed to enumerate control sets in the offline SYSTEM hive (reg.exe exit code $controlSetQueryExitCode)."
            }

            $offlineControlSetNames = @(
                foreach ($line in $controlSetQuery) {
                    if ([string]$line -match '^HKEY_LOCAL_MACHINE\\zSYSTEM\\(ControlSet[0-9]{3})$') {
                        $Matches[1]
                    }
                }
            )

            if ($offlineControlSetNames.Count -eq 0) {
                throw "No ControlSet### keys were found in the offline SYSTEM hive."
            }

            $wsaifabricControlSets = @(
                foreach ($controlSetName in $offlineControlSetNames) {
                    $servicesKey = "HKLM\zSYSTEM\$controlSetName\Services"
                    $servicesQuery = & reg.exe query $servicesKey /s /f "WSAIFabricSvc" /k /e 2>&1
                    $servicesQueryExitCode = $LASTEXITCODE
                    $servicesQuery | Write-Log

                    if ($servicesQueryExitCode -eq 0) {
                        foreach ($line in $servicesQuery) {
                            if ([string]$line -match '^HKEY_LOCAL_MACHINE\\zSYSTEM\\ControlSet[0-9]{3}\\Services\\WSAIFabricSvc$') {
                                $controlSetName
                                break
                            }
                        }
                    }
                    elseif ($servicesQueryExitCode -ne 1) {
                        throw "Failed to search services in $controlSetName (reg.exe exit code $servicesQueryExitCode)."
                    }
                }
            )

            if ($wsaifabricControlSets.Count -eq 0) {
                Write-Log -msg "WSAIFabricSvc was not present in the offline SYSTEM hive; no service change was needed."
            }
            else {
                foreach ($controlSetName in $wsaifabricControlSets) {
                    $serviceKey = "HKLM\zSYSTEM\$controlSetName\Services\WSAIFabricSvc"
                    $regOutput = & reg.exe add $serviceKey /v Start /t REG_DWORD /d 4 /f 2>&1
                    $regExitCode = $LASTEXITCODE
                    $regOutput | Write-Log

                    if ($regExitCode -ne 0) {
                        throw "Failed to disable WSAIFabricSvc in $controlSetName (reg.exe exit code $regExitCode)."
                    }

                    Write-Log -msg "Disabled WSAIFabricSvc in offline SYSTEM hive: $controlSetName"
                }
            }
            # Hide AI components from Settings
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v "SettingsPageVisibility" /t REG_SZ /d "hide:aicomponents" /f 2>&1 | Write-Log
            # Disable AI from Explorer
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\WindowsCopilot" /v "AllowCopilotRuntime" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "ShowCopilotButton" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband\AuxilliaryPins" /v "CopilotPWAPin" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband\AuxilliaryPins" /v "RecallPin" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            # Prevent Copilot PWA from auto-reinstalling
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\AutoInstalledPWAs" /v "CopilotPWAPreinstallCompleted" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Block Copilot background access
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications\Microsoft.Copilot_8wekyb3d8bbwe" /v "Disabled" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications\Microsoft.Copilot_8wekyb3d8bbwe" /v "DisabledByUser" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Remove Ask Copilot from right-click context menu
            reg add "HKLM\zNTUSER\SOFTWARE\Microsoft\Windows\CurrentVersion\Shell Extensions\Blocked" /v "{CB3B0003-8088-4EDE-8769-8B354AB2FF8C}" /t REG_SZ /d "Ask Copilot" /f 2>&1 | Write-Log
            # Prevent Copilot from auto-opening on large screens
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Notifications\Settings" /v "AutoOpenCopilotLargeScreens" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            # Prevent Copilot Appx from reinstalling via store policy
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Appx\RemoveDefaultMicrosoftStorePackages" /v "Enabled" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Appx\RemoveDefaultMicrosoftStorePackages\Microsoft.Copilot_8wekyb3d8bbwe" /v "RemovePackage" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Disable Copilot in Microsoft Office apps
            reg add "HKLM\zNTUSER\Software\Microsoft\Office\16.0\Word\Options" /v "EnableCopilot" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Office\16.0\Excel\Options" /v "EnableCopilot" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Office\16.0\OneNote\Options\Copilot" /v "CopilotEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\office\16.0\common\privacy" /v "controllerconnectedservicesenabled" /t REG_DWORD /d "2" /f 2>&1 | Write-Log
            # Disable Copilot and Recall system-wide
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsCopilot" /v "TurnOffWindowsCopilot" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "DisableAIDataAnalysis" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "AllowRecallEnablement" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "TurnOffSavingSnapshots" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "DisableSettingsAgent" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\Shell\Copilot" /v "IsCopilotAvailable" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\Shell\Copilot" /v "CopilotDisabledReason" /t REG_SZ /d "FeatureIsDisabled" /f 2>&1 | Write-Log
            # Disable Copilot and Recall for New Users
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsCopilot" /v "TurnOffWindowsCopilot" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "DisableAIDataAnalysis" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "AllowRecallEnablement" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "TurnOffSavingSnapshots" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "DisableSettingsAgent" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "DisableClickToDo" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\Shell\Copilot" /v "IsCopilotAvailable" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\Shell\Copilot" /v "CopilotDisabledReason" /t REG_SZ /d "FeatureIsDisabled" /f 2>&1 | Write-Log
            # Disable Recall on first logon
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce" /v "DisableRecall" /t REG_SZ /d "dism.exe /online /disable-feature /FeatureName:recall" /f 2>&1 | Write-Log
        }
        catch {
            Write-Log -msg "Error modifying registry: $_"
        }
        finally {
            # Always unload registry hives regardless of errors
            reg unload HKLM\zSOFTWARE 2>&1 | Write-Log
            reg unload HKLM\zSYSTEM 2>&1 | Write-Log
            reg unload HKLM\zNTUSER 2>&1 | Write-Log
        }
        Write-Host ("[OK] AI Components removed") -ForegroundColor Green
        Write-Log -msg "AI Components removal completed"
    } else {
        Write-Log -msg "AI Components removal skipped"
    }
}

# Registry Tweaks
Write-Host ("`n[INFO] Loading Registry...") -ForegroundColor Cyan
Write-Log -msg "Loading registry"
reg load HKLM\zCOMPONENTS "$installMountDir\Windows\System32\config\COMPONENTS" 2>&1 | Write-Log
reg load HKLM\zDEFAULT "$installMountDir\Windows\System32\config\default" 2>&1 | Write-Log
reg load HKLM\zNTUSER "$installMountDir\Users\Default\ntuser.dat" 2>&1 | Write-Log
reg load HKLM\zSOFTWARE "$installMountDir\Windows\System32\config\SOFTWARE" 2>&1 | Write-Log
reg load HKLM\zSYSTEM "$installMountDir\Windows\System32\config\SYSTEM" 2>&1 | Write-Log

Write-Host ("[OK] Registry loaded") -ForegroundColor Green

# Modify registry settings
# Keep status alignment independent from package inventory and profiles.
$statusColumn = 88
Write-Host ("`n[INFO] Performing Registry Tweaks...") -ForegroundColor Cyan
Write-Log -msg "Performing Registry Tweaks"

# Disable Sponsored Apps
Write-Host -NoNewline ("  Disabling Sponsored Apps".PadRight($statusColumn))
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
reg delete "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\Subscriptions" /f 2>&1 | Write-Log
reg delete "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SuggestedApps" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Disable Telemetry
Write-Host -NoNewline ("  Disabling Telemetry".PadRight($statusColumn))
Write-Log -msg "Disabling Telemetry"
# Diagnostic data off (0) is supported on Enterprise, Education, and Server editions only.
# Read EditionID from the offline SOFTWARE hive of the image currently being modified.
$telemetryLevel = 1
try {
    $editionId = (Get-ItemProperty -LiteralPath 'Registry::HKEY_LOCAL_MACHINE\zSOFTWARE\Microsoft\Windows NT\CurrentVersion' -Name 'EditionID' -ErrorAction Stop).EditionID
    if ([string]::IsNullOrWhiteSpace([string]$editionId)) {
        throw "EditionID is empty in the mounted Windows image."
    }

    if ([string]$editionId -match '^(Enterprise|Education|Server)') {
        $telemetryLevel = 0
    }

    Write-Log -msg "Mounted image EditionID: $editionId; AllowTelemetry: $telemetryLevel"
}
catch {
    # Use Required diagnostic data if the edition cannot be identified safely.
    $telemetryLevel = 1
    Write-Log -msg "Could not read mounted image EditionID; defaulting AllowTelemetry to 1. Error: $($_.Exception.Message)"
}
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\DataCollection" /v "AllowTelemetry" /t REG_DWORD /d "$telemetryLevel" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Personalization\Settings" /v "AcceptedPrivacyPolicy" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Privacy" /v "TailoredExperiencesWithDiagnosticDataEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy" /v "HasAccepted" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\InputPersonalization" /v "RestrictImplicitInkCollection" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\InputPersonalization" /v "RestrictImplicitTextCollection" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\InputPersonalization\TrainedDataStore" /v "HarvestContacts" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" /v "Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zSYSTEM\ControlSet001\Services\dmwappushservice" /v "Start" /t REG_DWORD /d "4" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\DataCollection" /v "DisableTelemetryOptInSettingsUx" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Disable Mouse Acceleration
Write-Host -NoNewline ("  Disabling Mouse Acceleration".PadRight($statusColumn))
Write-Log -msg "Disabling Mouse Acceleration"
reg add "HKLM\zNTUSER\Control Panel\Mouse" /v "MouseSpeed" /t REG_SZ /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Control Panel\Mouse" /v "MouseThreshold1" /t REG_SZ /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Control Panel\Mouse" /v "MouseThreshold2" /t REG_SZ /d "0" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Disable Meet Now icon
Write-Host -NoNewline ("  Disabling Meet".PadRight($statusColumn))
Write-Log -msg "Disabling Meet"
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v "HideSCAMeetNow" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v "AllowOnlineTips" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Limit advertising personalization and consumer suggestions
Write-Host -NoNewline ("  Disabling Ads and Stuffs".PadRight($statusColumn))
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
# Prevent the legacy Windows Mail app from running.
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Windows Mail" /v "PreventRun" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Disable automatic Windows Update when selected.
if ($DoDisableAutoUpdate) {
    Write-Host -NoNewline ("  Disabling automatic Windows Updates".PadRight($statusColumn))
    Write-Log -msg "Disabling automatic Windows Updates"
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" /v "NoAutoUpdate" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
    Write-Host "[DONE]" -ForegroundColor Green
}
else {
    Write-Log -msg "Automatic Windows Update policy was not modified"
}

# Prevent automatic Device Encryption when explicitly selected in the main menu.
if ($DoDisableDeviceEncryption) {
    Write-Host -NoNewline ("  Preventing automatic Device Encryption".PadRight($statusColumn))
    Write-Log -msg "Preventing automatic Device Encryption"
    reg add "HKLM\zSYSTEM\ControlSet001\Control\BitLocker" /v "PreventDeviceEncryption" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
    Write-Host "[DONE]" -ForegroundColor Green
}
else {
    Write-Log -msg "Automatic Device Encryption policy was not modified"
}

# Apply OneDrive sync restrictions; OneDrive itself is not uninstalled.
Write-Host -NoNewline ("  Restricting OneDrive sync and folder backup".PadRight($statusColumn))
Write-Log -msg "Applying OneDrive sync restrictions"
reg delete "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Run" /v "OneDriveSetup" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\OneDrive" /v "DisableLibrariesDefaultSaveToOneDrive" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\OneDrive" /v "DisableFileSyncNGSC" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\OneDrive" /v "KFMBlockOptIn" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Disable GameDVR capture and related recording services
Write-Host -NoNewline ("  Disabling GameDVR and Components".PadRight($statusColumn))
Write-Log -msg "Disabling GameDVR and Components"
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\GameDVR" /v "AppCaptureEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\System\GameConfigStore" /v "GameDVR_Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\GameDVR" /v "AllowGameDVR" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
reg add "HKLM\zSYSTEM\ControlSet001\Services\BcastDVRUserService" /v "Start" /t REG_DWORD /d 4 /f 2>&1 | Write-Log
reg add "HKLM\zSYSTEM\ControlSet001\Services\GameBarPresenceWriter" /v "Start" /t REG_DWORD /d 4 /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Set the default user's automatic Game Mode preference
Write-Host -NoNewline ("  Setting Game Mode preference".PadRight($statusColumn))
Write-Log -msg "Setting default Game Mode preference"
reg add "HKLM\zNTUSER\Software\Microsoft\GameBar" /v "AutoGameModeEnabled" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Configure OOBE account and network setup behavior
Write-Host -NoNewline ("  Tweaking OOBE Settings".PadRight($statusColumn))
Write-Log -msg "Tweaking OOBE Settings"
# Prevent the privacy settings experience from launching for new users on first sign-in.
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\OOBE" /v "DisablePrivacyExperience" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\OOBE" /v "BypassNRO" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\OOBE" /v "BypassNROGatherOptions" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Disable the Microsoft Store source in WinGet without disabling WinGet itself.
Write-Host -NoNewline ("  Disabling WinGet Microsoft Store source".PadRight($statusColumn))
Write-Log -msg "Disabling WinGet Microsoft Store source"
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\AppInstaller" /v "EnableMicrosoftStoreSource" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Autounattend.xml is only included in a full ISO build.
if ($BuildMode -eq "ISO") {
    if (Test-Path -LiteralPath $autounattendXmlPath -PathType Leaf) {
        Write-Host -NoNewline ("  Copying Autounattend.xml".PadRight($statusColumn))
        Write-Log -msg "Copying Autounattend.xml"
        Copy-Item -LiteralPath $autounattendXmlPath -Destination $destinationPath -Force -ErrorAction Stop
        Write-Host "[DONE]" -ForegroundColor Green
    }
    else {
        Write-Host -NoNewline ("  Autounattend.xml not found".PadRight($statusColumn))
        Write-Log -msg "Autounattend.xml not found at $autounattendXmlPath"
        Write-Host "[SKIPPED]" -ForegroundColor Yellow
    }
}
else {
    Write-Log -msg "Autounattend.xml copy skipped in WIM-only mode"
}

# Optionally set the default country/region on the Windows OOBE region-selection page.
# Oobe.xml expects a decimal GeoID; the Netherlands is GeoID 176 (0xB0).
if ($DoNetherlandsRegion) {
    Write-Host -NoNewline ("  Setting Netherlands as the default OOBE region".PadRight($statusColumn))
    Write-Log -msg "Setting Netherlands as the default OOBE region (GeoID 176)"

    $oobeInfoDirectory = Join-Path $installMountDir "Windows\System32\Oobe\Info"
    $oobeXmlPath = Join-Path $oobeInfoDirectory "Oobe.xml"
    try {
        New-Item -ItemType Directory -Path $oobeInfoDirectory -Force -ErrorAction Stop | Out-Null
        $oobeXml = @'
<?xml version="1.0" encoding="utf-8"?>
<FirstExperience>
    <oobe>
        <defaults>
            <location>176</location>
        </defaults>
    </oobe>
</FirstExperience>
'@
        Set-Content -LiteralPath $oobeXmlPath -Value $oobeXml -Encoding UTF8 -ErrorAction Stop
        Write-Log -msg "Created Oobe.xml with Netherlands default location at '$oobeXmlPath'."
        Write-Host "[DONE]" -ForegroundColor Green
    }
    catch {
        Write-Log -msg "Failed to create Netherlands Oobe.xml: $($_.Exception.Message)"
        throw
    }
}
else {
    Write-Log -msg "Default OOBE region was not changed"
}

# Hide the Windows Chat taskbar icon
Write-Host -NoNewline ("  Hiding the Windows Chat taskbar icon".PadRight($statusColumn))
Write-Log -msg "Hiding the Windows Chat taskbar icon"
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Windows Chat" /v "ChatIcon" /t REG_DWORD /d "3" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Scheduled tasks are left intact; do not edit the internal TaskCache database.

# boot.wim servicing is intentionally deferred until install.wim is fully committed and exported.
if (-not $DoTPMBypass) {
    Write-Log -msg "Windows Setup hardware-check bypass skipped"
}

# Bring back user folders
if ($buildNumber -ge 22000) {
    if ($DoUserFoldersEnable) {
        Write-Host ("`n[INFO] Restoring User Folders...") -ForegroundColor Cyan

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

        Write-Host ("[OK] User Folders Restored") -ForegroundColor Green
        Write-Log -msg "User folders restored successfully"
    } else {
        Write-Log -msg "User folders restoration cancelled"
    }
}

Write-Host ("`n[INFO] Unloading Registry...") -ForegroundColor Cyan
Write-Log -msg "Unloading registry"
reg unload HKLM\zCOMPONENTS 2>&1 | Write-Log
reg unload HKLM\zDEFAULT 2>&1 | Write-Log
reg unload HKLM\zNTUSER 2>&1 | Write-Log
reg unload HKLM\zSOFTWARE 2>&1 | Write-Log
reg unload HKLM\zSYSTEM 2>&1 | Write-Log
Write-Host ("[OK] Success") -ForegroundColor Green

# Integrate Intel RST/VMD Drivers into install.wim first.
# The same extracted source is retained for the later, separate boot.wim mount.
$driverTempPath = $null
$driverSourcePath = $null

if ($DoDriverIntegrate) {
    Write-Host "Preparing Intel RST/VMD Drivers..." -ForegroundColor Cyan
    if ($BuildMode -eq "ISO") {
        Write-Host "Drivers will be added to install.wim now and boot.wim after install.wim is released." -ForegroundColor DarkGray
        Write-Log -msg "Starting sequential Intel RST/VMD driver integration"
    }
    else {
        Write-Host "Drivers will be added to install.wim only." -ForegroundColor DarkGray
        Write-Log -msg "Starting Intel RST/VMD driver integration for WIM-only output"
    }

    $driverTempPath = Join-Path -Path $script:WorkRoot -ChildPath 'drivers'
    $driverZipPath = Join-Path -Path $driverTempPath -ChildPath 'drivers.zip'
    $driverExtractPath = Join-Path -Path $driverTempPath -ChildPath 'extracted'
    $DriverURL = "https://github.com/itsNileshHere/Windows-ISO-Debloater/archive/refs/heads/main.zip"

    try {
        Test-InternetConnection | Out-Null

        New-Item -ItemType Directory -Path $driverTempPath -Force -ErrorAction Stop | Out-Null
        New-Item -ItemType Directory -Path $driverExtractPath -Force -ErrorAction Stop | Out-Null

        Write-Host "Downloading drivers..." -ForegroundColor DarkGray
        $previousProgressPreference = $ProgressPreference
        try {
            $ProgressPreference = 'SilentlyContinue'
            Invoke-WebRequest -Uri $DriverURL -OutFile $driverZipPath -UseBasicParsing -ErrorAction Stop
        }
        finally {
            $ProgressPreference = $previousProgressPreference
        }

        if (-not (Test-Path -LiteralPath $driverZipPath -PathType Leaf)) {
            throw "Driver archive was not downloaded to '$driverZipPath'."
        }
        Write-Log -msg "Drivers downloaded to $driverZipPath"

        Write-Host "Extracting drivers..." -ForegroundColor DarkGray
        Expand-Archive -LiteralPath $driverZipPath -DestinationPath $driverExtractPath -Force -ErrorAction Stop
        Write-Log -msg "Drivers extracted to $driverExtractPath"

        $driverSourcePath = Join-Path $driverExtractPath "Windows-ISO-Debloater-main\Drivers"
        if (-not (Test-Path -LiteralPath $driverSourcePath -PathType Container)) {
            throw "Driver folder was not found at '$driverSourcePath'."
        }
        Write-Log -msg "Driver source path verified: $driverSourcePath"

        Write-Host "Adding drivers to install.wim..." -ForegroundColor DarkGray
        Add-WIDWindowsDriver -MountPath $installMountDir -DriverPath $driverSourcePath -DismPath $script:NativeDismPath -Recurse -ForceUnsigned -UseNativeDism:$DoUseDISM
        Write-Log -msg "Drivers added to install.wim"
    }
    catch {
        Write-Host "Driver preparation or install.wim integration failed: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -msg "Driver preparation or install.wim integration failed: $($_.Exception.Message)"

        try {
            Dismount-WIDImage -MountPath $installMountDir -Mode Discard -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
            Write-Log -msg "Discarded install.wim after driver integration failure"
        }
        catch {
            Write-Log -msg "Failed to discard install.wim after driver integration failure: $_"
        }

        try {
            Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null
        }
        catch {
            Write-Log -msg "Failed to dismount the source ISO after driver integration failure: $_"
        }

        try {
            Remove-TempFiles
        }
        catch {
            Write-Log -msg "Temporary files or mount directory were preserved after driver integration failure: $_"
        }

        Pause
        Exit 1
    }
}
else {
    Write-Log -msg "Driver integration skipped"
}

# Unmounting and cleaning up the image
Write-Host ("`n[INFO] Cleaning up image...") -ForegroundColor Cyan
Write-Log -msg "Cleaning up image"
Invoke-WIDComponentCleanup -MountPath $installMountDir -DismPath $script:NativeDismPath -StartComponentCleanup -ResetBase -UseNativeDism:$DoUseDISM

Write-Host ("`n[INFO] Unmounting and Exporting image...") -ForegroundColor Cyan
Write-Log -msg "Unmounting image"
try {
    Dismount-WIDImage -MountPath $installMountDir -Mode Save -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
    Write-Log -msg "Image unmounted successfully"
}
catch {
    Write-Host "`n`nFailed to Unmount the Image. Check Logs for more info." -ForegroundColor Red
    Write-Host "Close any File Explorer windows or processes accessing C:\WIDmnt before manual recovery."
    Write-Host "Run the following code in Powershell(as admin) to unmount the broken image: "
    Write-Host "Dismount-WindowsImage -Path $installMountDir -Discard" -ForegroundColor Yellow
    Write-Log -msg "Failed to unmount image: $_"
    try {
        Remove-TempFiles
    }
    catch {
        Write-Log -msg "Temporary workspace or mount directory was preserved after install.wim unmount failure: $_"
    }
    Pause
    Exit 1
}

Write-Log -msg "Exporting image"
$tempWimPath = "$destinationPath\sources\install_temp.wim"
$exportSuccess = $false

if ($DoESDConvert) {
    Write-Host ("`n[INFO] Compressing image to esd...") -ForegroundColor Cyan
    Write-Log -msg "Compressing image to esd"
    try {
        Export-WIDImage -SourceImagePath "$destinationPath\sources\install.wim" -SourceIndex $sourceIndex -DestinationImagePath $tempWimPath -CompressionType Recovery -DismPath $script:NativeDismPath -CheckIntegrity -UseNativeDism
        $exportSuccess = $true
        Write-Host ("[OK] Compression completed") -ForegroundColor Green
        Write-Log -msg "Compression completed"
    } catch {
        Write-Host "Compression failed with error: $_" -ForegroundColor Red
        Write-Log -msg "Compression failed with error: $_"
    }
}
else {
    Write-Host ("`n[INFO] Exporting image to wim...") -ForegroundColor Cyan
    Write-Log -msg "Exporting image to wim"
    try {
        Export-WIDImage -SourceImagePath "$destinationPath\sources\install.wim" -SourceIndex $sourceIndex -DestinationImagePath $tempWimPath -CompressionType Maximum -DismPath $script:NativeDismPath -CheckIntegrity -UseNativeDism:$DoUseDISM
        if (Test-Path $tempWimPath) {
            $exportSuccess = $true
            Write-Host ("[OK] Export completed successfully") -ForegroundColor Green
            Write-Log -msg "Export completed successfully"
        } else {
            Write-Host "Export failed - temp WIM not found" -ForegroundColor Red
            Write-Log -msg "Export failed - temp WIM not found"
        }
    } catch {
        Write-Host "Export failed with error: $_" -ForegroundColor Red
        Write-Log -msg "Export failed with error: $_"
    }
}

if ($exportSuccess) {
    Remove-Item -Path "$destinationPath\sources\install.wim" -Force
    Move-Item -Path $tempWimPath -Destination "$destinationPath\sources\install.wim" -Force

    if (-not (Test-Path "$destinationPath\sources\install.wim")) {
        Write-Host "Error: Unable to create the WIM file. Check logs for details." -ForegroundColor Red
        Write-Log -msg "Final install.wim missing"
        Remove-TempFiles
        Pause
        Exit
    } else {
        Write-Log -msg "WIM file successfully replaced"
    }
} else {
    Write-Host "Error: Unable to export modified WIM file. Check logs for details." -ForegroundColor Red
    Write-Log -msg "WIM export failed, original WIM file preserved"
    Remove-TempFiles
    Pause
    Exit
}

# Validate the exported install.wim before allowing any later servicing or ISO creation.
try {
    $wimPath = @(Test-WIDImage -ImagePath (Join-Path $destinationPath 'sources\install.wim'))
    Write-Host ("[OK] WIM file validation successful: $($wimPath.Count) images found") -ForegroundColor Green
    Write-Log -msg "WIM validation passed: $($wimPath.Count) image(s) found"

    # Preserve the existing post-export filesystem sync and settling delay.
    [System.IO.File]::OpenWrite((Join-Path $destinationPath 'sources\install.wim')).Close()
    Start-Sleep -Seconds 3
}
catch {
    Write-Host "Error: WIM file validation failed - $($_.Exception.Message)" -ForegroundColor Red
    Write-Log -msg "WIM validation failed; aborting before boot.wim servicing and ISO creation: $($_.Exception.Message)"

    try {
        Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null
    }
    catch {
        Write-Log -msg "Failed to dismount the source ISO after WIM validation failure: $_"
    }

    try {
        Remove-TempFiles
    }
    catch {
        Write-Log -msg "Temporary workspace or mount directory was preserved after WIM validation failure: $_"
    }

    Pause
    Exit 1
}

if ($BuildMode -eq "WIMOnly") {
    $workspaceWimPath = Join-Path -Path $destinationPath -ChildPath 'sources\install.wim'
    $finalWimPath = $workspaceWimPath
    $script:PreserveWimPath = $workspaceWimPath
    $wimMoveFailed = $false

    if (-not [string]::IsNullOrWhiteSpace($WimOutputPath)) {
        try {
            # An explicit output path is an instruction to move without further prompts.
            # Replace an existing destination atomically only after the copied WIM validates.
            $resolvedWimOutputPath = Resolve-OutputWIMPath -Path $WimOutputPath
            $finalWimPath = Move-WIMOutputFile -SourcePath $workspaceWimPath -DestinationPath $resolvedWimOutputPath -AllowOverwrite

            if ($finalWimPath -ine [System.IO.Path]::GetFullPath($workspaceWimPath)) {
                $script:PreserveWimPath = $null
            }
            Write-Host "Validated install.wim moved to: $finalWimPath" -ForegroundColor Green
        }
        catch {
            $wimMoveFailed = $true
            Write-Host "Failed to move install.wim: $($_.Exception.Message)" -ForegroundColor Red
            Write-Log -msg "WIM output move failed; original WIM retained at '$workspaceWimPath': $($_.Exception.Message)"
        }
    }
    elseif (-not $noPrompt) {
        Write-Host ([Environment]::NewLine + "install.wim has been successfully created. What would you like to do?") -ForegroundColor Cyan
        Write-Host "  1. Keep the file in its current location."
        Write-Host "  2. Move the file to another location."

        $moveWim = $false
        while ($true) {
            $wimAction = (Read-Host "Choose 1 or 2 (default: 1)").Trim()
            if ([string]::IsNullOrWhiteSpace($wimAction) -or $wimAction -eq "1") {
                break
            }
            if ($wimAction -eq "2") {
                $moveWim = $true
                break
            }
            Write-Warning "Invalid input. Enter 1 to keep the file or 2 to move it."
        }

        if ($moveWim) {
            $selectedWimOutputPath = Select-OutputWIMFile -CurrentWimPath $workspaceWimPath
            if (-not [string]::IsNullOrWhiteSpace($selectedWimOutputPath)) {
                try {
                    $resolvedWimOutputPath = Resolve-OutputWIMPath -Path $selectedWimOutputPath
                    $finalWimPath = Move-WIMOutputFile -SourcePath $workspaceWimPath -DestinationPath $resolvedWimOutputPath -AllowOverwrite
                    if ($finalWimPath -ine [System.IO.Path]::GetFullPath($workspaceWimPath)) {
                        $script:PreserveWimPath = $null
                    }
                    Write-Host "Validated install.wim moved to: $finalWimPath" -ForegroundColor Green
                }
                catch {
                    $wimMoveFailed = $true
                    Write-Host "Failed to move install.wim: $($_.Exception.Message)" -ForegroundColor Red
                    Write-Log -msg "WIM output move failed; original WIM retained at '$workspaceWimPath': $($_.Exception.Message)"
                }
            }
            else {
                Write-Host "Move cancelled. The WIM will remain in its current location." -ForegroundColor Yellow
                Write-Log -msg "WIM output dialog was cancelled; retaining '$workspaceWimPath'"
            }
        }
        else {
            Write-Log -msg "User chose to keep install.wim at '$workspaceWimPath'"
        }
    }
    else {
        Write-Log -msg "NoPrompt is active and WimOutputPath was not supplied; retaining '$workspaceWimPath'"
    }

    if ($script:PreserveWimPath) {
        Write-Log -msg "Retaining WIM as the only persistent item in the temporary workspace: $script:PreserveWimPath"
    }

    Write-Log -msg "Cleaning up WIM-only build resources"
    try {
        Remove-TempFiles
    }
    catch {
        Write-Log -msg "WIM-only cleanup failed: $($_.Exception.Message)"
    }

    if ($wimMoveFailed) {
        Write-Host "WIM-only build finished with an output move error. The original install.wim remains available at: $workspaceWimPath" -ForegroundColor Yellow
        Pause
        Exit 1
    }

    Write-Host ([Environment]::NewLine + "WIM-only build completed successfully.") -ForegroundColor Green
    Write-Host "install.wim: $finalWimPath" -ForegroundColor Cyan
    Write-Log -msg "WIM-only build completed successfully: $finalWimPath"
    Write-Host
    Pause
    Exit 0
}

# Service boot.wim only after install.wim has been fully committed,
# exported, and validated. TPM bypass and driver injection share one mount.
$bootServicingRequested = ($BuildMode -eq "ISO" -and ($DoTPMBypass -or $DoDriverIntegrate))

if ($bootServicingRequested) {
    Write-Host "Servicing boot.wim..." -ForegroundColor Cyan
    Write-Log -msg "Starting boot.wim servicing after install.wim was released"

    $bootWimPath = Join-Path $destinationPath "sources\boot.wim"
    $bootMountDir = $script:ImageMountRoot
    $bootImageMounted = $false
    $systemHiveLoaded = $false
    $bootServiceFailure = $null
    $bootUnmountFailure = $null

    $labConfigValues = @(
        "BypassTPMCheck",
        "BypassSecureBootCheck",
        "BypassStorageCheck",
        "BypassCPUCheck",
        "BypassRAMCheck"
    )

    try {
        if (-not (Test-Path -LiteralPath $bootMountDir -PathType Container)) {
            throw "The dedicated boot.wim mount directory is missing: '$bootMountDir'."
        }

        Mount-WIDImage -ImagePath $bootWimPath -Index 2 -MountPath $bootMountDir -DismPath $script:NativeDismPath -Optimize $DoOptimizeMount -UseNativeDism:$DoUseDISM
        $bootImageMounted = $true

        if ($DoTPMBypass) {
            Write-Host "Applying Windows Setup hardware-check bypass..." -ForegroundColor DarkGray
            $regOutput = & reg.exe load HKLM\xSYSTEM "$bootMountDir\Windows\System32\config\SYSTEM" 2>&1
            $regExitCode = $LASTEXITCODE
            $regOutput | Write-Log
            if ($regExitCode -ne 0) {
                throw "Failed to load the boot.wim SYSTEM registry hive (exit code $regExitCode)."
            }
            $systemHiveLoaded = $true

            foreach ($valueName in $labConfigValues) {
                $regOutput = & reg.exe add "HKLM\xSYSTEM\Setup\LabConfig" /v $valueName /t REG_DWORD /d 1 /f 2>&1
                $regExitCode = $LASTEXITCODE
                $regOutput | Write-Log
                if ($regExitCode -ne 0) {
                    throw "Failed to set LabConfig value '$valueName' (exit code $regExitCode)."
                }
            }

            Write-Log -msg "Windows Setup hardware-check bypass values applied to boot.wim"
        }

        if ($DoDriverIntegrate) {
            if ([string]::IsNullOrWhiteSpace($driverSourcePath) -or -not (Test-Path -LiteralPath $driverSourcePath -PathType Container)) {
                throw "The extracted driver source is unavailable: '$driverSourcePath'."
            }

            Write-Host "Adding drivers to boot.wim..." -ForegroundColor DarkGray
            Add-WIDWindowsDriver -MountPath $bootMountDir -DriverPath $driverSourcePath -DismPath $script:NativeDismPath -Recurse -ForceUnsigned -UseNativeDism:$DoUseDISM
            Write-Log -msg "Drivers added to boot.wim"
        }
    }
    catch {
        $bootServiceFailure = $_
        Write-Log -msg "boot.wim servicing failed: $($_.Exception.Message)"
    }
    finally {
        if ($systemHiveLoaded) {
            $regOutput = & reg.exe unload HKLM\xSYSTEM 2>&1
            $regExitCode = $LASTEXITCODE
            $regOutput | Write-Log

            if ($regExitCode -ne 0) {
                $hiveFailure = "Failed to unload boot.wim SYSTEM registry hive (exit code $regExitCode)."
                Write-Log -msg $hiveFailure
                if (-not $bootServiceFailure) {
                    $bootServiceFailure = $hiveFailure
                }
            }
            else {
                $systemHiveLoaded = $false
            }
        }

        if ($bootImageMounted) {
            try {
                if ($bootServiceFailure) {
                    Dismount-WIDImage -MountPath $bootMountDir -Mode Discard -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
                    Write-Log -msg "Discarded boot.wim after servicing failure"
                }
                else {
                    Dismount-WIDImage -MountPath $bootMountDir -Mode Save -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
                    Write-Log -msg "boot.wim changes committed successfully"
                }

                $bootImageMounted = $false
            }
            catch {
                $unmountFailure = $_
                if (-not $bootServiceFailure) {
                    $bootServiceFailure = $unmountFailure
                }
                Write-Log -msg "Failed to release boot.wim mount: $($_.Exception.Message)"

                try {
                    Dismount-WIDImage -MountPath $bootMountDir -Mode Discard -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
                    $bootImageMounted = $false
                    Write-Log -msg "Discard fallback released boot.wim mount"
                }
                catch {
                    $bootUnmountFailure = $_
                    Write-Log -msg "Discard fallback failed; boot.wim mount remains registered: $($_.Exception.Message)"
                }
            }
        }
    }

    if ($driverTempPath -and (Test-Path -LiteralPath $driverTempPath)) {
        Remove-Item -LiteralPath $driverTempPath -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
    }

    if ($bootServiceFailure -or $bootImageMounted) {
        Write-Host "boot.wim servicing failed. ISO creation has been aborted." -ForegroundColor Red
        Write-Log -msg "Aborting ISO creation after boot.wim servicing failure. Mount still registered: $bootImageMounted"

        try {
            Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null
        }
        catch {
            Write-Log -msg "Failed to dismount the source ISO after boot.wim servicing failure: $_"
        }

        if ($bootImageMounted) {
            Write-Log -msg "Preserving '$bootMountDir' because DISM may still have a boot.wim mount registered. Manual recovery is required."
        }
        else {
            try {
                Remove-TempFiles
            }
            catch {
                Write-Log -msg "Temporary files or mount directory were preserved after boot.wim servicing failure: $_"
            }
        }

        Pause
        Exit 1
    }

    Write-Host "boot.wim servicing completed" -ForegroundColor Green
    Write-Log -msg "boot.wim servicing completed successfully"
}
else {
    Write-Log -msg "boot.wim servicing skipped"
}

Write-Log -msg "Checking required files"
if ($outputISO) {
    $requestedISOPath = $outputISO
} else {
    $requestedISOPath = Select-OutputISOFile
    if ([string]::IsNullOrWhiteSpace($requestedISOPath)) {
        Write-Host ([Environment]::NewLine + "No output location selected. Exiting...") -ForegroundColor Yellow
        Write-Log -msg "Output ISO selection cancelled"
        Remove-TempFiles
        Pause
        Exit 1
    }
}

try {
    $ISOFile = Resolve-OutputISOPath -Path $requestedISOPath
} catch {
    Write-Host ([Environment]::NewLine + "Invalid output ISO path: $($_.Exception.Message)") -ForegroundColor Red
    Write-Log -msg "Invalid output ISO path: $($_.Exception.Message)"
    Remove-TempFiles
    Pause
    Exit 1
}

$selectedEditionName = ""
if ($selectedImage) {
    $selectedEditionName = [string]$selectedImage.ImageName
}

if ([string]::IsNullOrWhiteSpace($selectedEditionName)) {
    Write-Host "`nError: Unable to determine the selected Windows edition for the ISO volume label." -ForegroundColor Red
    Write-Log -msg "ISO creation aborted: selected Windows edition name is unavailable"
    Remove-TempFiles
    Pause
    Exit 1
}

# Use the selected Windows edition as the ISO volume label, normalized for OSCDIMG.
$isoVolumeLabel = [regex]::Replace($selectedEditionName.Trim(), '[^\p{L}\p{N} _-]+', '-')
$isoVolumeLabel = [regex]::Replace($isoVolumeLabel, '\s+', ' ')
$trimVolumeLabelCharacters = [char[]]@(' ', '-')
$isoVolumeLabel = $isoVolumeLabel.Trim($trimVolumeLabelCharacters)

if ($isoVolumeLabel.Length -gt 32) {
    $isoVolumeLabel = $isoVolumeLabel.Substring(0, 32).TrimEnd($trimVolumeLabelCharacters)
}

if ([string]::IsNullOrWhiteSpace($isoVolumeLabel)) {
    Write-Host "`nError: The selected Windows edition cannot be used as an ISO volume label." -ForegroundColor Red
    Write-Log -msg "ISO creation aborted: normalized ISO volume label is empty"
    Remove-TempFiles
    Pause
    Exit 1
}

Write-Log -msg "Selected Windows edition for ISO volume label: $selectedEditionName"
Write-Log -msg "ISO volume label (maximum 32 characters): $isoVolumeLabel"
Write-Log -msg "ISO output path set to: $ISOFile"

if ($DoUseOscdimg) {
    if (-not (Test-Path -Path $Oscdimg)) {
        $missingOscdimgPath = $Oscdimg
        $Oscdimg = $OscdimgDownloadPath
        $OscdimgPath = Split-Path -Path $OscdimgDownloadPath -Parent

        Write-Log -msg "Oscdimg.exe not found at '$missingOscdimgPath'; workspace download fallback will be used."
        Write-Host "`nOscdimg.exe not found at '$missingOscdimgPath'." -ForegroundColor Red
        Write-Host "`nTrying to Download oscdimg.exe..." -ForegroundColor Cyan

        Test-InternetConnection | Out-Null

        # Downloading Oscdimg.exe
        # Courtesy: https://github.com/p0w3rsh3ll/ADK
        $ADKfolder = Join-Path -Path $script:WorkRoot -ChildPath 'ADKDownload'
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
                Write-Host "Oscdimg.exe downloaded successfully" -ForegroundColor Green
                Write-Log -msg "Oscdimg.exe successfully placed in: $OscdimgPath"
            }
            else {
                Write-Log -msg "Error: Extracted file not found!"
            }
        }
        else {
            Write-Host "Error: Failed to download Oscdimg.exe" -ForegroundColor Red
            Write-Log -msg "Failed to resolve ADK download link. HTTP Status: $($RedirectResponse.StatusCode)"
            Remove-TempFiles
            Pause
            Exit
        }
    }

    # Generate ISO
    Write-Host ("`n[INFO] Generating ISO...") -ForegroundColor Cyan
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
            "`"-l$isoVolumeLabel`"",   # Set volume label from the selected Windows edition
            "`"$destinationPath`"",
            "`"$ISOFile`""
        )

        Write-Log -msg "OSCDIMG command: $Oscdimg $($oscdimgArgs -join ' ')"
        $oscdimgProcess = Start-Process -FilePath "$Oscdimg" -ArgumentList $oscdimgArgs -PassThru -Wait -NoNewWindow

        if ($oscdimgProcess.ExitCode -eq 0) {
            Write-Host ("[OK] ISO creation successful") -ForegroundColor Green
            Write-Log -msg "ISO successfully created with exit code 0"
        } else {
            Write-Warning "ISO creation finished with errors"
            Write-Log -msg "OSCDIMG exited with code: $($oscdimgProcess.ExitCode)"
        }
    }
    catch {
        Write-Log -msg "Failed to generate ISO with exit code: $_"
    }
}
else {
    Write-Host "`n[INFO] Preparing ISO creation..." -ForegroundColor Cyan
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

    $comObjects = @()
    $isoCreationSucceeded = $false

    try {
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
            VolumeName = $isoVolumeLabel
        }
        $comObjects += $FSImage

        Write-Log -msg "Creating ISO structure"
        $FSImage.Root.AddTree($destinationPath, $false)
        $FSImage.BootImageOptions = $bootOptions

        Write-Host "[INFO] Generating ISO..." -ForegroundColor Cyan
        Write-Log -msg "Generating ISO using ISOWriter"
        $resultImage = $FSImage.CreateResultImage()
        $comObjects += $resultImage

        $writerSucceeded = [ISOWriter]::Create($ISOFile, [ref]$resultImage.ImageStream, $resultImage.BlockSize, $resultImage.TotalBlocks)
        if (-not $writerSucceeded) {
            throw "The ISO writer did not report success."
        }

        if (-not (Test-Path -LiteralPath $ISOFile -PathType Leaf)) {
            throw "The ISO writer did not create the expected output file: $ISOFile"
        }

        $expectedLength = [long]$resultImage.BlockSize * [long]$resultImage.TotalBlocks
        $actualLength = (Get-Item -LiteralPath $ISOFile -ErrorAction Stop).Length
        if ($actualLength -ne $expectedLength) {
            throw "The created ISO has an unexpected size. Expected $expectedLength bytes; found $actualLength bytes."
        }

        $isoCreationSucceeded = $true
        Write-Log -msg "ISO successfully created at: $ISOFile ($actualLength bytes)"
    }
    catch {
        Write-Host "ISO creation failed: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -msg "ISO creation failed: $($_.Exception.Message)"
    }
    finally {
        foreach ($obj in $comObjects) {
            if ($obj) {
                while ([Runtime.InteropServices.Marshal]::ReleaseComObject($obj) -gt 0) { }
            }
        }
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()

        if ($isoCreationSucceeded) {
            Write-Host "[OK] ISO creation successful" -ForegroundColor Green
        }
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
            Write-Host "`nError: Created ISO is missing critical files" -ForegroundColor Red
            Write-Log -msg "ISO verification failed - missing files: $($missingFiles -join ', ')"
        }
        else {
            Write-Host "`nScript Completed. Can find the ISO at `"$ISOFile`"" -ForegroundColor Green
            Write-Log -msg "ISO verification successful"
        }
    }
    catch {
        Write-Warning "`nUnable to verify ISO integrity"
        Write-Log -msg "Failed to verify ISO: $_"
    }
} else {
    Write-Host "`nError: ISO file wasn't created" -ForegroundColor Red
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
) {
            $BuildMode = "ISO"
            break
        }
        if ($buildModeAnswer -match '^[Yy]['Out-File:Encoding'] = 'utf8'
$PSDefaultParameterValues['*:Encoding'] = 'utf8'
$scriptDirectory = "$PSScriptRoot"
if ([string]::IsNullOrWhiteSpace($scriptDirectory)) { $scriptDirectory = (Get-Location).Path }

# Temporary workspace and logs
$script:WIDRoot = Join-Path -Path $env:TEMP -ChildPath 'WID'
$script:WorkRoot = Join-Path -Path $script:WIDRoot -ChildPath 'Work'
$script:ImageMountRoot = 'C:\WIDmnt'
$script:LogRoot = Join-Path -Path $script:WIDRoot -ChildPath 'Logs'

New-Item -ItemType Directory -Path $script:LogRoot -Force -ErrorAction Stop |
    Out-Null

$runId = "$(Get-Date -Format 'yyyyMMdd_HHmmss')_$([guid]::NewGuid().ToString('N'))"
$logFilePath = Join-Path -Path $script:LogRoot -ChildPath "script_log_$runId.txt"
$transcript = Join-Path -Path $script:LogRoot -ChildPath "transcript_$runId.txt"

Start-Transcript $transcript -Append -ErrorAction SilentlyContinue 2>&1 | Out-Null

# Get system information
$osInfo = Get-WmiObject -Class Win32_OperatingSystem
$logEntry = @"
$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') - Script started
- Launched As: $((Get-CimInstance Win32_Process -Filter "ProcessId = $PID").CommandLine)
- Build Mode: $BuildMode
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
            $lines = @($content -split '\n' | Where-Object { $_.Trim() })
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


# Resolve Windows ADK tools through dedicated modules.
$script:dismResolverModule = Join-Path -Path $PSScriptRoot -ChildPath 'Modules\DismResolver\DismResolver.psm1'
$script:oscdimgResolverModule = Join-Path -Path $PSScriptRoot -ChildPath 'Modules\OscdimgResolver\OscdimgResolver.psm1'
$script:imageServicingModule = Join-Path -Path $PSScriptRoot -ChildPath 'Modules\ImageServicing\ImageServicing.psm1'

$requiredModules = @($script:dismResolverModule, $script:imageServicingModule)
if ($BuildMode -eq "ISO") {
    $requiredModules += $script:oscdimgResolverModule
}

foreach ($modulePath in $requiredModules) {
    if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) {
        throw "Required module was not found: '$modulePath'."
    }
}

Import-Module -Name $script:dismResolverModule -Force -ErrorAction Stop
if ($BuildMode -eq "ISO") {
    Import-Module -Name $script:oscdimgResolverModule -Force -ErrorAction Stop
}
Import-Module -Name $script:imageServicingModule -Force -ErrorAction Stop

# Resolve the preferred native DISM executable once, before any DISM calls.
$script:DismSelection = Resolve-PreferredDismPath
$script:NativeDismPath = $script:DismSelection.Path

Write-Host ("Selected native DISM: {0} ({1}, {2})" -f $script:NativeDismPath, $script:DismSelection.Version, $script:DismSelection.Source) -ForegroundColor Cyan
Write-Log -msg ("Selected native DISM: {0} | Version: {1} | Source: {2}" -f $script:NativeDismPath, $script:DismSelection.Version, $script:DismSelection.Source)
Write-Log -msg ("Inbox DISM: {0} | Version: {1}" -f $script:DismSelection.SystemPath, $script:DismSelection.SystemVersion)
foreach ($candidate in $script:DismSelection.AdkCandidates) {
    Write-Log -msg ("Detected ADK DISM: {0} | Version: {1} | Architecture: {2}" -f $candidate.Path, $candidate.Version, $candidate.Architecture)
}

function Initialize-WorkDirectory {
    [CmdletBinding()]
    param()

    Write-Host "Checking DISM mount state..." -ForegroundColor Cyan
    Write-Log -msg "Checking DISM mount state"

        Assert-WIDMountState -DismPath $script:NativeDismPath -NoRegisteredMounts | Out-Null
    Write-Log -msg "DISM mount state verified: no registered image mounts"

    # Never reuse or delete a pre-existing C:\WIDmnt directory. Its contents
    # may belong to a stale or unrelated servicing operation.
    if (Test-Path -LiteralPath $script:ImageMountRoot) {
        $mountRootItem = Get-Item -LiteralPath $script:ImageMountRoot -Force -ErrorAction Stop
        if ($mountRootItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            throw "'$script:ImageMountRoot' is a reparse point. Manual inspection is required."
        }
        throw "'$script:ImageMountRoot' already exists. Inspect it and remove it manually before running this script."
    }

    $workRoot = [System.IO.Path]::GetFullPath($script:WorkRoot).TrimEnd('\')

    if (Test-Path -LiteralPath $workRoot) {
        Write-Host "Existing WID temporary workspace found." -ForegroundColor Yellow
        Write-Log -msg "Existing temporary workspace found: $workRoot"

        $workspaceItem = Get-Item -LiteralPath $workRoot -Force -ErrorAction Stop
        if ($workspaceItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            throw "WID temporary workspace is a reparse point. Refusing to modify it."
        }

        Write-Host "Removing previous temporary files..." -ForegroundColor Yellow
        Remove-Item -LiteralPath $workRoot -Recurse -Force -ErrorAction Stop
        Write-Log -msg "Previous temporary workspace removed"
    }

    New-Item -ItemType Directory -Path $workRoot -ErrorAction Stop | Out-Null
    New-Item -ItemType Directory -Path $script:ImageMountRoot -ErrorAction Stop | Out-Null

    Write-Host "Temporary workspace initialized: $workRoot" -ForegroundColor Green
    Write-Host "Physical image mount directory initialized: $script:ImageMountRoot" -ForegroundColor Green
    Write-Log -msg "Temporary workspace initialized: $workRoot"
    Write-Log -msg "Physical image mount directory initialized: $script:ImageMountRoot"
}


# Confirmation Function
function Get-Confirmation {
    param([string]$Question, [bool]$DefaultValue = $true, [string]$Description = "")
    $defaultText = if ($DefaultValue) { "Y" } else { "N" }
    $optionsText = if ($DefaultValue) { "Y/n" } else { "y/N" }
    do {
        Write-Host "$Question" -ForegroundColor Cyan -NoNewline
        if ($Description) { Write-Host " - $Description" -ForegroundColor DarkGray -NoNewline }
        Write-Host " ($optionsText): " -ForegroundColor White -NoNewline
        $answer = Read-Host
        if ([string]::IsNullOrWhiteSpace($answer)) {
            Write-Host "Using default: $defaultText" -ForegroundColor Yellow
            return $DefaultValue
        }
        $answer = $answer.ToUpper()
        if ($answer -eq 'Y') { return $true }
        if ($answer -eq 'N') { return $false }
        Write-Warning "Invalid input. Enter 'Y' for Yes, 'N' for No, or Enter for default ($defaultText)."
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
    Remove-WIDMountDirectory -MountPath $script:ImageMountRoot -DismPath $script:NativeDismPath

    if (Test-Path -LiteralPath $script:WorkRoot) {
        if ($script:PreserveWimPath -and (Test-Path -LiteralPath $script:PreserveWimPath -PathType Leaf)) {
            $preservePath = [System.IO.Path]::GetFullPath($script:PreserveWimPath)
            $stagingRoot = [System.IO.Path]::GetFullPath((Join-Path -Path $script:WorkRoot -ChildPath 'winlite'))
            $sourcesRoot = [System.IO.Path]::GetFullPath((Join-Path -Path $stagingRoot -ChildPath 'sources'))
            $expectedWimPath = [System.IO.Path]::GetFullPath((Join-Path -Path $sourcesRoot -ChildPath 'install.wim'))

            if ($preservePath -ine $expectedWimPath) {
                throw "Refusing to preserve a WIM outside the expected WIM-only workspace: '$preservePath'."
            }

            foreach ($item in @(Get-ChildItem -LiteralPath $script:WorkRoot -Force -ErrorAction Stop)) {
                if ($item.FullName -ine $stagingRoot) {
                    Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop
                }
            }
            foreach ($item in @(Get-ChildItem -LiteralPath $stagingRoot -Force -ErrorAction Stop)) {
                if ($item.FullName -ine $sourcesRoot) {
                    Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop
                }
            }
            foreach ($item in @(Get-ChildItem -LiteralPath $sourcesRoot -Force -ErrorAction Stop)) {
                if ($item.FullName -ine $preservePath) {
                    Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop
                }
            }

            Write-Log -msg "Temporary workspace cleaned; validated WIM retained at: $preservePath"
        }
        else {
            Remove-Item -LiteralPath $script:WorkRoot -Recurse -Force -ErrorAction Stop
            Write-Log -msg "Temporary workspace removed: $script:WorkRoot"
        }
    }

    Stop-Transcript 2>&1 | Write-Log
    $content = Get-Content $transcript | Where-Object { $_ -notmatch "^(Windows PowerShell transcript|Start time:|Username:|RunAs User:|Configuration|Host Application:|Process ID:|PS[A-Z]|BuildVersion:|CLRVersion:|WSManStackVersion:|SerializationVersion:|Transcript started|PS C:\\|^\*{10,}|End time:)" -and $_.Trim() }
    Add-Content $logFilePath -Value ("\n" + "="*50 + "\nTerminal Snapshot - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" + "\n" + "="*50 + "\n" + ($content -join "\n"))
    Remove-Item $transcript -Force -ErrorAction SilentlyContinue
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
        Write-Host "Internet connection not available, Trying in $retryDelay seconds..."
        Start-Sleep -Seconds $retryDelay
    }
    Write-Host "`nInternet connection not available after $maxAttempts attempts." -ForegroundColor Red
    Write-Host "A working internet connection is required to download optional build resources."
    Write-Host "Check your connection and try again."

    while ($true) {
        $internetChoice = Read-Host -Prompt "`nPress 't' to try again or 'q' to quit"
        switch ($internetChoice.ToLower()) {
            't' { return Test-InternetConnection @PSBoundParameters }
            'q' {
                Remove-TempFiles
                Exit
            }
            default { Write-Host "Invalid input. Enter 't' or 'q'." }
        }
    }
}

# Image Info Function
function Get-WimDetails {
    param ( [Parameter(Mandatory = $true)][string]$MountPath )
    try {
        $imageDetails = Get-WIDImageDetails -MountPath $MountPath -DismPath $script:NativeDismPath
        Write-Log -msg "Retrieved offline image details for '$MountPath': Build $($imageDetails.BuildNumber), language $($imageDetails.Language)"
        return $imageDetails
    }
    catch {
        Write-Host "Failed to get WIM info: $($_.Exception.Message)" -ForegroundColor Red
        return $null
    }
}

# Get Image Index Function
function Get-ImageIndex {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$ImagePath
    )

    try {
        # Use structured objects instead of parsing localized native DISM output.
        # This avoids host-dependent code-page decoding differences in Windows PowerShell and pwsh.
        $imageInfo = @(Get-WIDImageInfo -ImagePath $ImagePath)

        if ($imageInfo.Count -eq 0) {
            throw "No images were found in: $ImagePath"
        }

        $images = @(
            foreach ($image in $imageInfo) {
                if ($null -eq $image.ImageIndex -or [string]::IsNullOrWhiteSpace([string]$image.ImageName)) {
                    throw "ImageServicing returned incomplete image metadata for: $ImagePath"
                }

                [PSCustomObject]@{
                    Index = [int]$image.ImageIndex
                    ImageName = [string]$image.ImageName
                }
            }
        )

        Write-Log -msg "Retrieved $($images.Count) image(s) from '$ImagePath' through ImageServicing"
        return $images
    }
    catch {
        Write-Log -msg "Failed to get image information through ImageServicing: $($_.Exception.Message)"
        return $null
    }
}

# Resolve the requested image edition or validate the interactively entered index.
function Resolve-ImageIndex {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]]$Images,

        [string]$Edition,

        [Parameter(Mandatory = $true)]
        [string]$Prompt
    )

    $availableImages = ($Images | ForEach-Object { "$($_.Index). $($_.ImageName)" }) -join "; "

    if (-not [string]::IsNullOrWhiteSpace($Edition)) {
        $matchedImages = @($Images | Where-Object { $_.ImageName -ieq $Edition })
        if ($matchedImages.Count -eq 1) {
            return [int]$matchedImages[0].Index
        }

        $reason = if ($matchedImages.Count -eq 0) { "was not found" } else { "matches multiple images" }
        throw "Requested Windows edition '$Edition' $reason. Available images: $availableImages"
    }

    $availableIndexes = ($Images | ForEach-Object { [string]$_.Index }) -join ", "
    while ($true) {
        $indexInput = Read-Host -Prompt $Prompt
        $parsedIndex = 0

        if ([int]::TryParse([string]$indexInput, [ref]$parsedIndex)) {
            $matchedImages = @($Images | Where-Object { [int]$_.Index -eq $parsedIndex })
            if ($matchedImages.Count -eq 1) {
                return [int]$matchedImages[0].Index
            }
        }

        Write-Warning "Invalid image index. Available indices: $availableIndexes"
    }
}

if ($BuildMode -eq "ISO") {
    # Resolve Oscdimg from installed Windows ADK; retain the workspace copy/download as fallback.
    $script:OscdimgSelection = Resolve-PreferredOscdimgPath
    $OscdimgDownloadPath = Join-Path -Path $script:WorkRoot -ChildPath 'Tools\oscdimg.exe'
    $Oscdimg = $OscdimgDownloadPath
    
    if ($script:OscdimgSelection) {
        $Oscdimg = $script:OscdimgSelection.Path
        Write-Host ("Selected OSCDIMG: {0} ({1})" -f $Oscdimg, $script:OscdimgSelection.Source) -ForegroundColor Cyan
        Write-Log -msg ("Selected OSCDIMG: {0} | Version: {1} | Architecture: {2} | Source: {3}" -f $Oscdimg, $script:OscdimgSelection.Version, $script:OscdimgSelection.Architecture, $script:OscdimgSelection.Source)
    
        foreach ($candidate in $script:OscdimgSelection.Candidates) {
            Write-Log -msg ("Detected ADK OSCDIMG: {0} | Version: {1} | Architecture: {2}" -f $candidate.Path, $candidate.Version, $candidate.Architecture)
        }
    }
    else {
        Write-Log -msg "No installed ADK OSCDIMG executable found. Workspace download fallback will be used if required."
    }
    
    $OscdimgPath = Split-Path -Path $OscdimgDownloadPath -Parent
}

# Autounattend.xml Path
$autounattendXmlPath = Join-Path -Path $scriptDirectory -ChildPath "Autounattend.xml"

# Download Autounattend.xml if not exists
if ($BuildMode -eq "ISO" -and -not (Test-Path $autounattendXmlPath)) {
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

# Save As dialog for the generated ISO
function Select-OutputISOFile {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.SaveFileDialog
    $dialog.InitialDirectory = $scriptDirectory
    $dialog.Filter = "ISO files (*.iso)|*.iso"
    $dialog.Title = "Save modified Windows ISO"
    $dialog.DefaultExt = "iso"
    $dialog.AddExtension = $true
    $dialog.FileName = "$([System.IO.Path]::GetFileNameWithoutExtension($isoFilePath))-Debloated.iso"
    $dialog.OverwritePrompt = $true
    $dialog.CheckPathExists = $true
    $dialog.RestoreDirectory = $true

    try {
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            return $dialog.FileName
        }
        return $null
    }
    finally {
        $dialog.Dispose()
    }
}

# Resolve an explicit output filename or path to an absolute .iso path.
function Resolve-OutputISOPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw "The output ISO path cannot be empty."
    }

    $requestedPath = $Path.Trim()
    if ([System.IO.Path]::GetExtension($requestedPath) -ine ".iso") {
        $requestedPath += ".iso"
    }

    if ([System.IO.Path]::IsPathRooted($requestedPath)) {
        $resolvedPath = [System.IO.Path]::GetFullPath($requestedPath)
    } else {
        $relativeDirectory = Split-Path -Path $requestedPath -Parent
        if ([string]::IsNullOrWhiteSpace($relativeDirectory)) {
            # Keep the original behavior for a filename without a directory: save beside the script.
            $resolvedPath = Join-Path -Path $scriptDirectory -ChildPath $requestedPath
        } else {
            # Relative paths containing a directory are resolved from the caller's working directory.
            $resolvedPath = Join-Path -Path (Get-Location).Path -ChildPath $requestedPath
        }
        $resolvedPath = [System.IO.Path]::GetFullPath($resolvedPath)
    }

    $parentDirectory = Split-Path -Path $resolvedPath -Parent
    if (-not (Test-Path -LiteralPath $parentDirectory -PathType Container)) {
        throw "Output directory does not exist: $parentDirectory"
    }

    return $resolvedPath
}

# Save As dialog for the modified install.wim.
function Select-OutputWIMFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$CurrentWimPath
    )

    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.SaveFileDialog
    $dialog.InitialDirectory = Split-Path -Path $CurrentWimPath -Parent
    $dialog.Filter = "WIM files (*.wim)|*.wim"
    $dialog.Title = "Save modified Windows install.wim"
    $dialog.DefaultExt = "wim"
    $dialog.AddExtension = $true
    $dialog.FileName = "install.wim"
    $dialog.OverwritePrompt = $true
    $dialog.CheckPathExists = $true
    $dialog.RestoreDirectory = $true

    try {
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            return $dialog.FileName
        }
        return $null
    }
    finally {
        $dialog.Dispose()
    }
}

# Resolve an explicit output filename or path to an absolute .wim path.
function Resolve-OutputWIMPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw "The output WIM path cannot be empty."
    }

    $requestedPath = $Path.Trim()
    if ([System.IO.Path]::GetExtension($requestedPath) -ine ".wim") {
        $requestedPath += ".wim"
    }

    if ([System.IO.Path]::IsPathRooted($requestedPath)) {
        $resolvedPath = [System.IO.Path]::GetFullPath($requestedPath)
    }
    else {
        $resolvedPath = [System.IO.Path]::GetFullPath((Join-Path -Path (Get-Location).Path -ChildPath $requestedPath))
    }

    $parentDirectory = Split-Path -Path $resolvedPath -Parent
    if (-not (Test-Path -LiteralPath $parentDirectory -PathType Container)) {
        throw "Output directory does not exist: $parentDirectory"
    }
    if (Test-Path -LiteralPath $resolvedPath -PathType Container) {
        throw "The output WIM path refers to a directory: $resolvedPath"
    }

    return $resolvedPath
}

# Copy and validate before replacing the destination; the source remains intact on failure.
function Move-WIMOutputFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourcePath,

        [Parameter(Mandatory = $true)]
        [string]$DestinationPath,

        [switch]$AllowOverwrite
    )

    $sourceFullPath = [System.IO.Path]::GetFullPath($SourcePath)
    $destinationFullPath = [System.IO.Path]::GetFullPath($DestinationPath)

    if ($sourceFullPath -ieq $destinationFullPath) {
        return $sourceFullPath
    }
    if (-not (Test-Path -LiteralPath $sourceFullPath -PathType Leaf)) {
        throw "The source WIM does not exist: $sourceFullPath"
    }

    $destinationDirectory = Split-Path -Path $destinationFullPath -Parent
    if (-not (Test-Path -LiteralPath $destinationDirectory -PathType Container)) {
        throw "Output directory does not exist: $destinationDirectory"
    }
    if ((Test-Path -LiteralPath $destinationFullPath) -and -not $AllowOverwrite) {
        throw "The destination WIM already exists: $destinationFullPath"
    }

    $token = [guid]::NewGuid().ToString('N')
    $temporaryPath = Join-Path -Path $destinationDirectory -ChildPath (".install.$token.tmp.wim")
    $backupPath = "$temporaryPath.bak"

    try {
        Copy-Item -LiteralPath $sourceFullPath -Destination $temporaryPath -ErrorAction Stop | Out-Null

        $sourceLength = (Get-Item -LiteralPath $sourceFullPath -ErrorAction Stop).Length
        $temporaryLength = (Get-Item -LiteralPath $temporaryPath -ErrorAction Stop).Length
        if ($temporaryLength -ne $sourceLength) {
            throw "Copied WIM size mismatch. Source: $sourceLength bytes; destination: $temporaryLength bytes."
        }

        $validatedImages = @(Test-WIDImage -ImagePath $temporaryPath)
        if ($validatedImages.Count -lt 1) {
            throw "The copied destination WIM did not contain any valid images."
        }

        if (Test-Path -LiteralPath $destinationFullPath -PathType Leaf) {
            [System.IO.File]::Replace($temporaryPath, $destinationFullPath, $backupPath, $true)
        }
        else {
            [System.IO.File]::Move($temporaryPath, $destinationFullPath)
        }

        $destinationLength = (Get-Item -LiteralPath $destinationFullPath -ErrorAction Stop).Length
        if ($destinationLength -ne $sourceLength) {
            throw "Destination WIM size mismatch after replacement."
        }

        if (Test-Path -LiteralPath $backupPath -PathType Leaf) {
            Remove-Item -LiteralPath $backupPath -Force -ErrorAction Stop
        }

        # Delete the source only after the destination has been copied and verified.
        Remove-Item -LiteralPath $sourceFullPath -Force -ErrorAction Stop
        Write-Log -msg "Validated WIM moved from '$sourceFullPath' to '$destinationFullPath'"
        return $destinationFullPath
    }
    catch {
        # Restore a previous destination if replacement did not complete successfully.
        if (Test-Path -LiteralPath $backupPath -PathType Leaf) {
            try {
                if (Test-Path -LiteralPath $destinationFullPath -PathType Leaf) {
                    Remove-Item -LiteralPath $destinationFullPath -Force -ErrorAction Stop
                }
                [System.IO.File]::Move($backupPath, $destinationFullPath)
            }
            catch {
                Write-Log -msg "Could not restore the previous destination WIM from '$backupPath': $($_.Exception.Message)"
            }
        }
        throw
    }
    finally {
        if (Test-Path -LiteralPath $temporaryPath -PathType Leaf) {
            Remove-Item -LiteralPath $temporaryPath -Force -ErrorAction SilentlyContinue
        }
    }
}

if ($isoPath) {$isoFilePath = $isoPath}     # If ISO path is provided as parameter
else {$isoFilePath = Select-ISOFile}        # Prompt user to select ISO file
if ($null -eq $isoFilePath) {
    Write-Host "No file selected. Exiting Script" -ForegroundColor Red
    Write-Log -msg "No file selected"
    Pause
    Exit
}

Write-Host "`nSelected ISO file: " -NoNewline -ForegroundColor Cyan
Write-Host "$isoFilePath"
Write-Log -msg "ISO Path: $isoFilePath"

# Initialize temporary workspace and validate DISM mounts
try {
    Initialize-WorkDirectory
}
catch {
    Write-Host "`nWorkspace initialization failed:" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
    Write-Log -msg "Workspace initialization failed: $($_.Exception.Message)"

    Pause
    Exit 1
}

# Mounting ISO File
try {
    $mountResult = Mount-DiskImage -ImagePath "$isoFilePath" -PassThru -ErrorAction Stop
    if (-not $mountResult) {
        throw "Mount-DiskImage did not return a mounted ISO."
    }

    $sourceDriveLetter = ($mountResult | Get-Volume -ErrorAction Stop).DriveLetter
    if (-not $sourceDriveLetter) {
        throw "The mounted ISO has no accessible drive letter."
    }

    Write-Log -msg "Mounted ISO file to drive $sourceDriveLetter"
}
catch {
    Write-Host "Failed to mount the ISO file: $($_.Exception.Message)" -ForegroundColor Red
    Write-Log -msg "Failed to mount the ISO file: $($_.Exception.Message)"

    try {
        Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null
    }
    catch {
        Write-Log -msg "Failed to dismount source ISO after ISO mount failure: $_"
    }

    try {
        Remove-TempFiles
    }
    catch {
        Write-Log -msg "Temporary workspace or mount directory was preserved after ISO mount failure: $_"
    }

    Pause
    Exit 1
}

$sourceDrive = "${sourceDriveLetter}:\"
$destinationPath = Join-Path -Path $script:WorkRoot -ChildPath 'winlite'
$installMountDir = $script:ImageMountRoot

# Initialize-WorkDirectory created this empty directory after validating DISM state.
if (-not (Test-Path -LiteralPath $installMountDir -PathType Container)) {
    throw "The dedicated image mount directory is missing: '$installMountDir'."
}
if (@(Get-ChildItem -LiteralPath $installMountDir -Force -ErrorAction Stop).Count -gt 0) {
    throw "The dedicated image mount directory is not empty: '$installMountDir'. Manual inspection is required."
}

# Copy Files
Write-Host "`nCopying files from " -NoNewline; Write-Host "`"$sourceDrive`"" -ForegroundColor Yellow -NoNewline; Write-Host " to " -NoNewline; Write-Host "`"$destinationPath`"" -ForegroundColor Yellow; Write-Log -msg "Copying files from $sourceDrive to $destinationPath"
try {
    # Create temporary workspace
    New-Item -ItemType Directory -Path $script:WorkRoot -Force -EA Stop | Out-Null

    Write-Log -msg "Starting file copy operation..."

    if ($BuildMode -eq "WIMOnly") {
        $sourceSourcesDirectory = Join-Path -Path $sourceDrive -ChildPath 'sources'
        $destinationSourcesDirectory = Join-Path -Path $destinationPath -ChildPath 'sources'
        if (-not (Test-Path -LiteralPath $sourceSourcesDirectory -PathType Container)) {
            throw "The source ISO does not contain a sources directory."
        }

        New-Item -ItemType Directory -Path $destinationSourcesDirectory -Force -ErrorAction Stop | Out-Null
        $robocopyOutput = & robocopy.exe $sourceSourcesDirectory $destinationSourcesDirectory "install.wim" "install.esd" /COPY:DAT /R:3 /W:5 /MT:8 /NFL /NDL /NP 2>&1
    }
    else {
        # Full ISO mode preserves the existing whole-media staging behavior.
        if (-not (Test-Path -LiteralPath $destinationPath)) {
            New-Item -ItemType Directory -Path $destinationPath -Force -EA Stop | Out-Null
        }

        $robocopyOutput = & robocopy.exe $sourceDrive $destinationPath /E /COPY:DAT /R:3 /W:5 /MT:8 /NFL /NDL /NP 2>&1
    }

    $robocopyExitCode = $LASTEXITCODE
    $robocopyOutput | Write-Log
    if ($robocopyExitCode -le 7) {
        Write-Host "Copy completed successfully." -ForegroundColor Green
        Write-Log -msg "Copy completed (Exit: $robocopyExitCode)"
        Write-Log -msg "Removing read-only attributes..."
        Get-ChildItem -Path $destinationPath -Recurse | ForEach-Object { $_.Attributes = $_.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly) } | Out-Null
    }
    else { throw "Robocopy failed: $robocopyExitCode" }
} catch {
    Write-Log -msg "Copy failed: $($_.Exception.Message)"
    try {
        Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null
    }
    catch {
        Write-Log -msg "Failed to dismount source ISO after copy failure: $_"
    }
    try {
        Remove-TempFiles
    }
    catch {
        Write-Log -msg "Temporary workspace or mount directory was preserved after copy failure: $_"
    }
    Pause
    Exit 1
}

try { Dismount-DiskImage -ImagePath $isoFilePath -EA Stop | Out-Null}
catch { Write-Log -msg "Dismount failed: $($_.Exception.Message)" }

# Check files availability
$installWimPath = Join-Path $destinationPath "sources\install.wim"
$installEsdPath = Join-Path $destinationPath "sources\install.esd"

# Choose whether to use the native DISM executable instead of DISM PowerShell cmdlets.
$DoUseDISM = Get-ParameterValue -ParameterValue $useDISM -DefaultValue $true -Question "Use dism.exe instead of DISM PowerShell cmdlets?" -Description "Default: Yes. Uses the selected native DISM executable."
Write-Log -msg "Use native DISM executable: $DoUseDISM"

# Choose whether to use DISM's optimized image-mount mode for install.wim and boot.wim.
$DoOptimizeMount = Get-ParameterValue -ParameterValue $OptimizeMount -DefaultValue $true -Question "Use optimized image mounting?" -Description "Default: Yes. Faster initial mount; first file access may take longer."
Write-Log -msg "Optimized DISM image mounting: $DoOptimizeMount"

# Handling install.wim and install.esd
if (-not (Test-Path $installWimPath)) {
    Write-Host "`ninstall.wim not found. Searching for install.esd..."
    if (Test-Path $installEsdPath) {
        Write-Host "`ninstall.esd found at " -NoNewline -ForegroundColor Cyan; Write-Host "$installEsdPath"
        Write-Log -msg "install.esd found. Converting..."
        Write-Host "Details for image: " -NoNewline -ForegroundColor Cyan; Write-Host "$installEsdPath"
        try {
            # Get image info from install.esd
            $esdInfo = Get-ImageIndex -ImagePath $installEsdPath
            if (-not $esdInfo) {
                Write-Host "Error: Could not retrieve image info from WIM file" -ForegroundColor Red
                Remove-TempFiles
                Pause
                Exit
            }
            # Print image details from install.esd
            foreach ($image in $esdInfo) {
                Write-Host "$($image.Index). $($image.ImageName)"
            }
            $sourceIndex = Resolve-ImageIndex -Images $esdInfo -Edition $winEdition -Prompt "`nEnter the index to convert and mount"
            $selectedImage = $esdInfo | Where-Object { $_.Index -eq $sourceIndex } | Select-Object -First 1
            Write-Host "`nMounting image: " -NoNewline -ForegroundColor Cyan; Write-Host "$sourceIndex. $($selectedImage.ImageName)"
            Write-Log -msg "Converting and Mounting image: $sourceIndex. $($selectedImage.ImageName)"

            # Convert ESD to WIM
            Export-WIDImage -SourceImagePath $installEsdPath -SourceIndex $sourceIndex -DestinationImagePath $installWimPath -CompressionType Maximum -DismPath $script:NativeDismPath -CheckIntegrity -UseNativeDism:$DoUseDISM
            # Remove the ESD file after conversion
            Remove-Item $installEsdPath -Force
            # Mount the converted WIM with SourceIndex 1
            Mount-WIDImage -ImagePath $installWimPath -Index 1 -MountPath $installMountDir -DismPath $script:NativeDismPath -Optimize $DoOptimizeMount -UseNativeDism:$DoUseDISM
            $sourceIndex = 1  # After conversion, the new WIM will have only one image
        }
        catch {
            Write-Host "Failed to convert or mount the ESD image: $_" -ForegroundColor Red
            Write-Log -msg "Failed to mount image: $_"
            try { Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null } catch { Write-Log -msg "Failed to dismount source ISO: $_" }
            try { Remove-TempFiles } catch { Write-Log -msg "Temporary workspace or mount directory was preserved: $_" }
            Pause
            Exit 1
        }
    }
    else {
        Write-Host "Neither install.wim nor install.esd found. Make sure to mount the correct ISO" -ForegroundColor Red
        Write-Log -msg "Neither install.wim nor install.esd found"
        try { Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null } catch { Write-Log -msg "Failed to dismount source ISO: $_" }
        try { Remove-TempFiles } catch { Write-Log -msg "Temporary workspace or mount directory was preserved: $_" }
        Pause
        Exit 1
    }
}
else {
    Write-Host "`nDetails for image: " -NoNewline -ForegroundColor Cyan; Write-Host "$installWimPath"
    Write-Log -msg "Getting image info"
    try {
        # Get image info from install.wim
        $wimInfo = Get-ImageIndex -ImagePath $installWimPath
        if (-not $wimInfo) {
            Write-Host "Error: Could not retrieve image info from WIM file" -ForegroundColor Red
            Remove-TempFiles
            Pause
            Exit
        }
        # Print image details from install.wim
        foreach ($image in $wimInfo) {
            Write-Host "$($image.Index). $($image.ImageName)"
        }
        $sourceIndex = Resolve-ImageIndex -Images $wimInfo -Edition $winEdition -Prompt "`nEnter the index to mount"
        $selectedImage = $wimInfo | Where-Object { $_.Index -eq $sourceIndex } | Select-Object -First 1
        Write-Host "`nMounting image: " -NoNewline -ForegroundColor Cyan; Write-Host "$sourceIndex. $($selectedImage.ImageName)"
        Write-Log -msg "Mounting image: $sourceIndex. $($selectedImage.ImageName)"

        Mount-WIDImage -ImagePath $installWimPath -Index $sourceIndex -MountPath $installMountDir -DismPath $script:NativeDismPath -Optimize $DoOptimizeMount -UseNativeDism:$DoUseDISM
    }
    catch {
        Write-Host "Failed to mount the image: $_" -ForegroundColor Red
        Write-Log -msg "Failed to mount image: $_"
        try {
            Remove-TempFiles
        }
        catch {
            Write-Log -msg "Temporary workspace or mount directory was preserved after install.wim mount failure: $_"
        }
        Pause
        Exit 1
    }
}

# Check if wim-mount was successful
if (-not (Test-Path "$installMountDir\Windows")) {
    Write-Host "Error while mounting image. Try again." -ForegroundColor Red
    Write-Log -msg "Mounted image not found. Exiting"
    Remove-TempFiles
    Pause
    Exit
}

# Resolve Image Info
$WimDetails = Get-WimDetails -MountPath $installMountDir
if (-not $WimDetails -or -not $WimDetails.BuildNumber -or -not $WimDetails.Language) {
    Write-Host "Error: Could not retrieve WIM information from mounted path" -ForegroundColor Red
    Remove-TempFiles
    Pause
    Exit
}
$langCode = $WimDetails.Language; Write-Log -msg "Detected Language: $langCode"
$buildNumber = $WimDetails.BuildNumber; Write-Log -msg "Detected Build Number: $buildNumber"

Write-Host
$DoAppxRemove = Get-ParameterValue -ParameterValue $AppxRemove -DefaultValue $true -Question "Remove provisioned AppX applications?" -Description "Choose a keep profile or an interactive selection"
$DoDisableAutoUpdate = Get-ParameterValue -ParameterValue $DisableAutoUpdate -DefaultValue $true -Question "Disable automatic Windows Updates?" -Description "Default: Yes. Sets the Windows Update NoAutoUpdate policy."
$DoNetherlandsRegion = Get-ParameterValue -ParameterValue $NetherlandsRegion -DefaultValue $true -Question "Set Netherlands as the default OOBE region?" -Description "Default: Yes. Sets the OOBE default location to Netherlands (GeoID 176)."
$DoCapabilitiesRemove = Get-ParameterValue -ParameterValue $CapabilitiesRemove -DefaultValue $false -Question "Remove optional Windows capabilities?" -Description "Choose a capability keep profile; known optional capabilities not kept are removed."
$DoWindowsPackagesRemove = Get-ParameterValue -ParameterValue $WindowsPackagesRemove -DefaultValue $false -Question "Remove optional Windows packages?" -Description "Default: No. Uses a package keep profile; only known Installed packages are eligible for removal."
$DoAIRemove = $false
if ($buildNumber -ge 22000) {
    $DoAIRemove = Get-ParameterValue -ParameterValue $AIRemove -DefaultValue $true -Question "Remove optional AI components?" -Description "Default: Yes. Removes provisioned AI apps and applies related app restrictions."
}
$DoTPMBypass = $false
if ($BuildMode -eq "ISO") {
    $DoTPMBypass = Get-ParameterValue -ParameterValue $TPMBypass -DefaultValue $true -Question "Bypass Windows Setup hardware checks?" -Description "Default: Yes. Applies LabConfig overrides; hardware remains unsupported if it does not meet requirements."
}
else {
    Write-Log -msg "TPM bypass skipped because WIM-only mode does not modify boot.wim"
}
$DoDisableDeviceEncryption = Get-ParameterValue -ParameterValue $DisableDeviceEncryption -DefaultValue $true -Question "Prevent automatic Device Encryption?" -Description "Default: Yes. Does not decrypt already-encrypted drives."
$DoUserFoldersEnable = Get-ParameterValue -ParameterValue $UserFoldersEnable -DefaultValue $true -Question "Enable user folders?" -Description "Recommended: Enables Desktop, Documents, etc."
$DoDriverIntegrate = Get-ParameterValue -ParameterValue $DriverIntegrate -DefaultValue $false -Question "Integrate Intel RST/VMD drivers?" -Description "Optional: Helps with Intel VMD storage controllers"
if ($BuildMode -eq "WIMOnly") {
    $DoESDConvert = Get-ParameterValue -ParameterValue $ESDConvert -DefaultValue $false -Question "Use recovery compression for the exported WIM?" -Description "Slower export with stronger compression."
}
else {
    $DoESDConvert = Get-ParameterValue -ParameterValue $ESDConvert -DefaultValue $false -Question "Compress the ISO?" -Description "Recommended but slow: Reduces ISO file size"
}

$DoUseOscdimg = $false
if ($BuildMode -eq "ISO") {
    $DoUseOscdimg = Get-ParameterValue -ParameterValue $useOscdimg -DefaultValue $true -Question "Use Oscdimg for ISO creation?" -Description "Recommended: Oscdimg is more reliable"
}

# Windows capabilities are handled by the inventory/catalog/profile workflow below.

# Windows package removal is handled by the inventory/catalog/profile workflow below.

# Resolve bundled AppX data files. When the script is launched without its
# repository folder (for example through irm | iex), cache the files locally.
function Resolve-AppxDataFile {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RelativePath)

    $localPath = Join-Path -Path $scriptDirectory -ChildPath $RelativePath
    if (Test-Path -LiteralPath $localPath -PathType Leaf) {
        return (Get-Item -LiteralPath $localPath).FullName
    }

    # A per-run cache avoids silently reusing stale catalogs after a script update.
    $cacheRoot = Join-Path -Path (Join-Path -Path $script:WIDRoot -ChildPath "AppXData") -ChildPath $runId
    $cachePath = Join-Path -Path $cacheRoot -ChildPath $RelativePath

    $cacheDirectory = Split-Path -Path $cachePath -Parent
    New-Item -ItemType Directory -Path $cacheDirectory -Force -ErrorAction Stop | Out-Null
    $relativeUrlPath = $RelativePath -replace "\\", "/"

    foreach ($ref in @("main", "feature/appx-keep-profile")) {
        $url = "https://raw.githubusercontent.com/YAGOPOP/Windows-ISO-Debloater/$ref/$relativeUrlPath"
        $downloadPath = "$cachePath.download"
        try {
            Invoke-WebRequest -Uri $url -OutFile $downloadPath -UseBasicParsing -ErrorAction Stop
            if (-not (Test-Path -LiteralPath $downloadPath -PathType Leaf)) {
                throw "Download completed without creating the expected file."
            }
            Move-Item -LiteralPath $downloadPath -Destination $cachePath -Force -ErrorAction Stop
            Write-Log -msg "Downloaded AppX data file '$RelativePath' from repository ref '$ref'."
            return $cachePath
        }
        catch {
            Remove-Item -LiteralPath $downloadPath -Force -ErrorAction SilentlyContinue
            Write-Log -msg "Unable to download AppX data file '$RelativePath' from '$ref': $($_.Exception.Message)"
        }
    }

    throw "AppX data file '$RelativePath' was not found locally and could not be downloaded."
}



# Recommended profiles, not catalogs, define the default keep selection.
# Catalogs contain package metadata and hard protection rules only.
function Import-RecommendedKeepProfile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$ProfileType,
        [Parameter(Mandatory = $true)][hashtable]$CatalogById
    )

    $profile = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    if ($profile.SchemaVersion -ne 1 -or $null -eq $profile.PSObject.Properties["Keep"]) {
        throw "$ProfileType Recommended profile '$Path' must use SchemaVersion 1 and contain a Keep array."
    }

    $keepLookup = @{}
    foreach ($profileId in @($profile.Keep)) {
        $id = [string]$profileId
        if ([string]::IsNullOrWhiteSpace($id)) { continue }
        if (-not $CatalogById.ContainsKey($id)) {
            throw "$ProfileType Recommended profile '$Path' contains unknown catalog ID '$id'."
        }
        $keepLookup[$id] = $true
    }

    return [PSCustomObject]@{
        Path = $Path
        Profile = $profile
        KeepLookup = $keepLookup
    }
}

function Resolve-AppxMode {
    [CmdletBinding()]
    param([string]$RequestedMode, [string]$ProfilePath)

    if ($RequestedMode) { return $RequestedMode }
    if ($ProfilePath) { return "CustomProfile" }
    if ($noPrompt) { return "Recommended" }

    Write-Host ([Environment]::NewLine + "AppX selection mode:") -ForegroundColor Cyan
    Write-Host "  [1] Recommended profile (remove known optional apps; keep unknown apps)"
    Write-Host "  [2] Interactive selection (choose what to keep)"
    Write-Host "  [3] Custom profile (load a JSON keep profile)"
    do {
        $choice = Read-Host "Select mode [1]"
        if ([string]::IsNullOrWhiteSpace($choice) -or $choice -eq "1") { return "Recommended" }
        if ($choice -eq "2") { return "Interactive" }
        if ($choice -eq "3") { return "CustomProfile" }
        Write-Warning "Enter 1, 2, or 3."
    } while ($true)
}

function Select-AppxProfileFile {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.InitialDirectory = $scriptDirectory
    $dialog.Filter = "AppX profiles (*.json)|*.json|All files (*.*)|*.*"
    $dialog.Title = "Select AppX keep profile"
    $dialog.CheckFileExists = $true
    try {
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $dialog.FileName }
        return $null
    }
    finally { $dialog.Dispose() }
}

function Show-AppxSelectionDialog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object[]]$Items,
        [Parameter(Mandatory = $true)][hashtable]$RecommendedKeepLookup
    )

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "Windows ISO Debloater - AppX selection"
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
    $form.Size = New-Object System.Drawing.Size(900, 650)
    $form.MinimumSize = New-Object System.Drawing.Size(760, 500)
    $form.ShowInTaskbar = $true

    $description = New-Object System.Windows.Forms.Label
    $description.Location = New-Object System.Drawing.Point(12, 12)
    $description.Size = New-Object System.Drawing.Size(850, 42)
    $description.Text = "Checked applications will be kept. Unchecked catalogued optional apps will be removed. Unknown apps are kept by default; unchecking one is an explicit removal choice."
    $form.Controls.Add($description)

    $list = New-Object System.Windows.Forms.CheckedListBox
    $list.Location = New-Object System.Drawing.Point(12, 60)
    $list.Size = New-Object System.Drawing.Size(860, 475)
    $list.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $list.CheckOnClick = $true
    $list.IntegralHeight = $false
    $list.Tag = $Items

    for ($i = 0; $i -lt $Items.Count; $i++) {
        $item = $Items[$i]
        $kind = if ($item.ManagedByAI) { "AI option" } elseif ($item.Protected) { "PROTECTED" } elseif (-not $item.IsKnown) { "UNKNOWN" } else { $item.Category }
        $displayText = if ($item.Name -eq $item.DisplayName) { "{0}  |  {1}" -f $item.Name, $kind } else { "{0}  |  {1}  |  {2}" -f $item.Name, $kind, $item.DisplayName }
        [void]$list.Items.Add($displayText)
        $defaultChecked = [bool]($item.Protected -or $RecommendedKeepLookup.ContainsKey([string]$item.Id) -or -not $item.IsKnown)
        $list.SetItemChecked($i, $defaultChecked)
    }

    $list.add_ItemCheck({
        param($sender, $eventArgs)
        $entry = $sender.Tag[$eventArgs.Index]
        if ($entry.Protected -and $eventArgs.NewValue -eq [System.Windows.Forms.CheckState]::Unchecked) {
            $eventArgs.NewValue = [System.Windows.Forms.CheckState]::Checked
        }
    })
    $form.Controls.Add($list)

    $keepAll = New-Object System.Windows.Forms.Button
    $keepAll.Text = "Keep all"
    $keepAll.Location = New-Object System.Drawing.Point(12, 545)
    $keepAll.Size = New-Object System.Drawing.Size(100, 30)
    $keepAll.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $keepAll.Tag = $list
    $keepAll.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag
        for ($index = 0; $index -lt $targetList.Items.Count; $index++) { $targetList.SetItemChecked($index, $true) }
    })
    $form.Controls.Add($keepAll)

    $recommended = New-Object System.Windows.Forms.Button
    $recommended.Text = "Recommended"
    $recommended.Location = New-Object System.Drawing.Point(120, 545)
    $recommended.Size = New-Object System.Drawing.Size(115, 30)
    $recommended.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $recommended.Tag = [PSCustomObject]@{ List = $list; KeepLookup = $RecommendedKeepLookup }
    $recommended.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag.List
        $recommendedKeepLookup = $sender.Tag.KeepLookup
        $entries = $targetList.Tag
        for ($index = 0; $index -lt $entries.Count; $index++) {
            $entry = $entries[$index]
            $keep = [bool]($entry.Protected -or $recommendedKeepLookup.ContainsKey([string]$entry.Id) -or -not $entry.IsKnown)
            $targetList.SetItemChecked($index, $keep)
        }
    })
    $form.Controls.Add($recommended)

    $clear = New-Object System.Windows.Forms.Button
    $clear.Text = "Clear optional"
    $clear.Location = New-Object System.Drawing.Point(243, 545)
    $clear.Size = New-Object System.Drawing.Size(110, 30)
    $clear.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $clear.Tag = $list
    $clear.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag
        $entries = $targetList.Tag
        for ($index = 0; $index -lt $entries.Count; $index++) {
            if ($entries[$index].IsKnown -and -not $entries[$index].Protected) { $targetList.SetItemChecked($index, $false) }
        }
    })
    $form.Controls.Add($clear)

    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = "OK"
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ok.Location = New-Object System.Drawing.Point(690, 545)
    $ok.Size = New-Object System.Drawing.Size(85, 30)
    $ok.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
    $form.Controls.Add($ok)

    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = "Cancel"
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $cancel.Location = New-Object System.Drawing.Point(787, 545)
    $cancel.Size = New-Object System.Drawing.Size(85, 30)
    $cancel.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
    $form.Controls.Add($cancel)
    $form.AcceptButton = $ok
    $form.CancelButton = $cancel

    try {
        if ($form.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return $null }

        $keepIds = @()
        $removeIds = @()
        for ($i = 0; $i -lt $Items.Count; $i++) {
            if ($list.GetItemChecked($i)) { $keepIds += [string]$Items[$i].Id }
            elseif (-not $Items[$i].Protected) { $removeIds += [string]$Items[$i].Id }
        }

        $savedProfilePath = $null
        $saveChoice = [System.Windows.Forms.MessageBox]::Show(
            $form,
            "Save this selection as a reusable AppX profile?",
            "Save AppX profile",
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )
        if ($saveChoice -eq [System.Windows.Forms.DialogResult]::Yes) {
            $saveDialog = New-Object System.Windows.Forms.SaveFileDialog
            $saveDialog.InitialDirectory = $scriptDirectory
            $saveDialog.Filter = "AppX profiles (*.json)|*.json"
            $saveDialog.Title = "Save AppX keep profile"
            $saveDialog.FileName = "AppX-Custom.json"
            $saveDialog.DefaultExt = "json"
            $saveDialog.AddExtension = $true
            $saveDialog.OverwritePrompt = $true
            try {
                if ($saveDialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                    $savedProfilePath = $saveDialog.FileName
                    $knownIds = @($Items | Where-Object { $_.IsKnown } | ForEach-Object { [string]$_.Id })
                    $keptKnownIds = @($keepIds | Where-Object { $knownIds -contains $_ })
                    $removeAllKnown = ($knownIds.Count -gt 0 -and $keptKnownIds.Count -eq 0)

                    [PSCustomObject]@{
                        SchemaVersion = 1
                        Name = [System.IO.Path]::GetFileNameWithoutExtension($savedProfilePath)
                        Keep = @($keepIds | Sort-Object)
                        Remove = @($removeIds | Sort-Object)
                        RemoveAllKnown = $removeAllKnown
                    } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $savedProfilePath -Encoding UTF8
                }
            }
            finally { $saveDialog.Dispose() }
        }

        return [PSCustomObject]@{
            Keep = @($keepIds)
            Remove = @($removeIds)
            SavedProfilePath = $savedProfilePath
        }
    }
    finally { $form.Dispose() }
}

function Invoke-AppxRemovalWorkflow {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$MountPath)

    try {
        Write-Host ([Environment]::NewLine + "[INFO] Inventorying provisioned AppX applications...") -ForegroundColor Cyan
        Write-Log -msg "Inventorying provisioned AppX applications"

        $inventory = @(Get-WIDProvisionedAppxPackages -MountPath $MountPath)
        Write-Log -msg "Provisioned AppX inventory contains $($inventory.Count) package records."
        if ($inventory.Count -eq 0) {
            Write-Host "  No provisioned AppX applications were found." -ForegroundColor Yellow
            Write-Log -msg "No provisioned AppX packages found; AppX removal skipped."
            return
        }

        $catalogPath = Resolve-AppxDataFile -RelativePath "Data/AppXCatalog.json"
        $catalogDocument = Get-Content -LiteralPath $catalogPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($catalogDocument.SchemaVersion -ne 1 -or $null -eq $catalogDocument.Apps) {
            throw "Unsupported or invalid AppX catalog schema in '$catalogPath'."
        }

        $catalogByDisplayName = @{}
        $catalogById = @{}
        foreach ($catalogItem in @($catalogDocument.Apps)) {
            if ([string]::IsNullOrWhiteSpace([string]$catalogItem.Id) -or
                [string]::IsNullOrWhiteSpace([string]$catalogItem.Name) -or
                $null -eq $catalogItem.DisplayNames -or @($catalogItem.DisplayNames).Count -eq 0) {
                throw "AppX catalog contains an entry without Id, Name, or DisplayNames."
            }

            $id = [string]$catalogItem.Id
            if ($catalogById.ContainsKey($id)) { throw "Duplicate AppX catalog Id '$id'." }
            $catalogById[$id] = $catalogItem

            foreach ($displayName in @($catalogItem.DisplayNames)) {
                $displayName = [string]$displayName
                if ([string]::IsNullOrWhiteSpace($displayName)) { continue }
                if ($catalogByDisplayName.ContainsKey($displayName)) {
                    throw "DisplayName '$displayName' is assigned to more than one AppX catalog entry."
                }
                $catalogByDisplayName[$displayName] = $catalogItem
            }
        }

        $recommendedProfilePath = Resolve-AppxDataFile -RelativePath "Profiles/AppX/Recommended.json"
        $recommendedProfileData = Import-RecommendedKeepProfile -Path $recommendedProfilePath -ProfileType "AppX" -CatalogById $catalogById

        # AI provisioned packages are handled by the dedicated AIRemove option later.
        # Show them in the AppX inventory, but do not offer a conflicting removal choice here.
        $aiManagedPatterns = @(
            "Microsoft.Windows.Copilot*",
            "Microsoft.Copilot*",
            "MicrosoftWindows.Client.AIX*",
            "MicrosoftWindows.Client.CoPilot*",
            "MicrosoftWindows.Client.CoreAI*",
            "Microsoft.Windows.Ai.Copilot.Provider*",
            "Microsoft.Edge.GameAssist*",
            "Microsoft.Office.ActionsServer*",
            "Microsoft.WritingAssistant*"
        )

        $groups = @{}
        $invalidRecords = 0
        foreach ($package in $inventory) {
            $displayName = [string]$package.DisplayName
            $packageName = [string]$package.PackageName
            if ([string]::IsNullOrWhiteSpace($displayName) -or [string]::IsNullOrWhiteSpace($packageName)) {
                $invalidRecords++
                Write-Log -msg "Preserving an AppX inventory record with missing DisplayName or PackageName."
                continue
            }

            $aiManaged = $false
            foreach ($aiPattern in $aiManagedPatterns) {
                if ($packageName -like $aiPattern) {
                    $aiManaged = $true
                    break
                }
            }

            $catalogItem = if ($catalogByDisplayName.ContainsKey($displayName)) { $catalogByDisplayName[$displayName] } else { $null }
            if ($aiManaged) {
                $logicalId = "display:$displayName"
                $friendlyName = $displayName
                $category = "AI (managed by AI option)"
                $isKnown = $false
                $protected = $true
            }
            elseif ($catalogItem) {
                $logicalId = [string]$catalogItem.Id
                $friendlyName = [string]$catalogItem.Name
                $category = [string]$catalogItem.Category
                $isKnown = $true
                $protected = [bool]$catalogItem.Protected
            }
            else {
                $logicalId = "display:$displayName"
                $friendlyName = $displayName
                $category = "Unknown"
                $isKnown = $false
                $protected = $false
            }

            if (-not $groups.ContainsKey($logicalId)) {
                $groups[$logicalId] = [PSCustomObject]@{
                    Id = $logicalId
                    Name = $friendlyName
                    DisplayName = $displayName
                    Category = $category
                    IsKnown = $isKnown
                    Protected = $protected
                    ManagedByAI = $aiManaged
                    PackageNames = @()
                }
            }

            if ($groups[$logicalId].PackageNames -notcontains $packageName) {
                $groups[$logicalId].PackageNames += $packageName
            }
        }

        if ($groups.Count -eq 0) {
            Write-Host "  No AppX records with usable identifiers were found; nothing will be removed." -ForegroundColor Yellow
            Write-Log -msg "No AppX records with usable DisplayName and PackageName; AppX removal skipped."
            return
        }

        $mode = Resolve-AppxMode -RequestedMode $AppxMode -ProfilePath $AppxProfilePath
        $profileName = $mode
        $keepIds = @()
        $removeIds = @()

        if ($mode -eq "Interactive") {
            $selectionItems = @($groups.Values | Sort-Object Category, Name)
            $selection = Show-AppxSelectionDialog -Items $selectionItems -RecommendedKeepLookup $recommendedProfileData.KeepLookup
            if ($null -eq $selection) {
                Write-Host "  AppX selection cancelled; no AppX packages were removed." -ForegroundColor Yellow
                Write-Log -msg "Interactive AppX selection cancelled."
                return
            }
            $keepIds = @($selection.Keep)
            $removeIds = @($selection.Remove)
            if ($selection.SavedProfilePath) {
                Write-Host "  Saved AppX profile: $($selection.SavedProfilePath)" -ForegroundColor Green
                Write-Log -msg "Saved AppX profile: $($selection.SavedProfilePath)"
            }
            $profileName = "Interactive selection"
        }
        else {
            if ($mode -eq "Recommended") {
                $profilePath = $recommendedProfileData.Path
            }
            elseif ($mode -eq "CustomProfile") {
                $profilePath = $AppxProfilePath
                if (-not $profilePath) { $profilePath = Select-AppxProfileFile }
                if (-not $profilePath) {
                    Write-Host "  No AppX profile selected; no AppX packages were removed." -ForegroundColor Yellow
                    Write-Log -msg "Custom AppX profile selection cancelled."
                    return
                }
                if (-not [System.IO.Path]::IsPathRooted($profilePath)) {
                    $profilePath = Join-Path -Path (Get-Location).Path -ChildPath $profilePath
                }
                $profilePath = (Resolve-Path -LiteralPath $profilePath -ErrorAction Stop).Path
            }
            else { throw "Unsupported AppX mode '$mode'." }

            $profile = if ($mode -eq "Recommended") { $recommendedProfileData.Profile } else { Get-Content -LiteralPath $profilePath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop }
            if ($profile.SchemaVersion -ne 1 -or $null -eq $profile.PSObject.Properties["Keep"]) {
                throw "AppX profile '$profilePath' must use SchemaVersion 1 and contain a Keep array."
            }
            $keepIds = @($profile.Keep | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $availableCatalogIds = @($groups.Values | Where-Object { $_.IsKnown } | ForEach-Object { [string]$_.Id } | Sort-Object -Unique)
            $availableCatalogKeepIds = @($keepIds | Where-Object { $availableCatalogIds -contains $_ })
            if ($mode -eq "CustomProfile" -and $availableCatalogIds.Count -gt 0 -and $availableCatalogKeepIds.Count -eq 0 -and -not [bool]$profile.RemoveAllKnown) {
                throw "AppX profile keeps no catalogued application present in this image. Add RemoveAllKnown=true to explicitly allow removing every known optional app."
            }
            if ($null -ne $profile.Remove) {
                $removeIds = @($profile.Remove | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            }
            # Reject misspelled IDs instead of silently turning them into a broader removal plan.
            # Dynamic display:<name> IDs are allowed for unknown apps explicitly selected in the UI.
            foreach ($id in @($keepIds) + @($removeIds)) {
                if (-not $catalogById.ContainsKey([string]$id) -and [string]$id -notmatch '^display:.+') {
                    throw "AppX profile contains unknown catalog ID '$id'. Check the ID against Data/AppXCatalog.json."
                }
            }
            $profileName = if ($profile.Name) { [string]$profile.Name } else { $mode }

            $keepLookupCheck = @{}
            foreach ($id in $keepIds) { $keepLookupCheck[$id] = $true }
            foreach ($id in $removeIds) {
                if ($keepLookupCheck.ContainsKey($id)) { throw "AppX profile lists '$id' in both Keep and Remove." }
            }
        }

        $keepLookup = @{}
        foreach ($id in $keepIds) { $keepLookup[[string]$id] = $true }
        $removeLookup = @{}
        foreach ($id in $removeIds) { $removeLookup[[string]$id] = $true }

        $removalPlan = @()
        $keptCount = 0
        $unknownCount = 0
        foreach ($group in $groups.Values) {
            if (-not $group.IsKnown -and -not $group.ManagedByAI) { $unknownCount++ }

            if ($group.Protected) {
                $shouldRemove = $false
                if ($removeLookup.ContainsKey($group.Id)) {
                    Write-Log -msg "Ignoring removal request for protected AppX '$($group.Name)'."
                }
            }
            elseif ($group.IsKnown) {
                $shouldRemove = -not $keepLookup.ContainsKey($group.Id)
            }
            else {
                $shouldRemove = $removeLookup.ContainsKey($group.Id)
            }

            if ($shouldRemove) { $removalPlan += $group } else { $keptCount++ }
        }

        $packageInstancesToRemove = 0
        foreach ($group in $removalPlan) { $packageInstancesToRemove += $group.PackageNames.Count }

        Write-Host ([Environment]::NewLine + "[INFO] AppX profile: $profileName") -ForegroundColor Cyan
        Write-Host "  Inventory: $($inventory.Count) package records; $($groups.Count) logical applications; $unknownCount unknown; $invalidRecords preserved." -ForegroundColor DarkGray
        Write-Host "  Plan: keep $keptCount applications; remove $($removalPlan.Count) applications ($packageInstancesToRemove package records)." -ForegroundColor DarkGray
        Write-Log -msg "AppX profile '$profileName': $($groups.Count) logical apps; $keptCount kept; $($removalPlan.Count) selected for removal; $unknownCount unknown; $invalidRecords records preserved."

        if ($removalPlan.Count -eq 0) {
            Write-Host "  No AppX applications are selected for removal." -ForegroundColor Green
            Write-Log -msg "AppX removal plan is empty."
            return
        }

        Write-Host ([Environment]::NewLine + "  AppX removal preview:") -ForegroundColor Yellow
        foreach ($group in @($removalPlan | Sort-Object Category, Name)) {
            Write-Host ("    - {0} ({1} package records)" -f $group.Name, $group.PackageNames.Count)
        }

        if (-not $noPrompt) {
            $confirm = Get-Confirmation -Question "Apply this AppX removal plan?" -DefaultValue $true -Description "$($removalPlan.Count) applications will be removed"
            if (-not $confirm) {
                Write-Host "  AppX removal skipped by user." -ForegroundColor Yellow
                Write-Log -msg "AppX removal plan declined by user."
                return
            }
        }

        $removedApps = 0
        $failedApps = 0
        $removedRecords = 0
        $failedRecords = 0
        $orderedPlan = @($removalPlan | Sort-Object Category, Name)
        for ($index = 0; $index -lt $orderedPlan.Count; $index++) {
            $group = $orderedPlan[$index]
            $counter = "[{0}/{1}]" -f ($index + 1), $orderedPlan.Count
            Write-Host ("  {0} {1}" -f $counter, $group.Name) -NoNewline

            $groupFailures = 0
            foreach ($packageName in $group.PackageNames) {
                try {
                    Remove-WIDProvisionedAppxPackage -MountPath $MountPath -PackageName $packageName -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
                    $removedRecords++
                    Write-Log -msg "Removed AppX '$($group.Name)' (internal package identifier '$packageName')."
                }
                catch {
                    $groupFailures++
                    $failedRecords++
                    Write-Log -msg "Failed to remove AppX '$($group.Name)' (internal package identifier '$packageName'): $($_.Exception.Message)"
                }
            }

            if ($groupFailures -eq 0) {
                $removedApps++
                Write-Host " [REMOVED]" -ForegroundColor Green
            }
            elseif ($groupFailures -lt $group.PackageNames.Count) {
                $failedApps++
                Write-Host " [PARTIAL]" -ForegroundColor Yellow
            }
            else {
                $failedApps++
                Write-Host " [FAILED]" -ForegroundColor Red
            }
        }

        Write-Host ([Environment]::NewLine + ("[INFO] AppX result: {0} applications removed/partially removed; {1} failed; {2} package records removed; {3} package records failed." -f $removedApps, $failedApps, $removedRecords, $failedRecords)) -ForegroundColor Cyan
        Write-Log -msg "AppX removal summary: $removedApps app groups fully removed; $failedApps app groups had failures; $removedRecords package records removed; $failedRecords package records failed."
        return
    }
    catch {
        Write-Host "[ERROR] AppX workflow failed; AppX removal was not completed: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -msg "AppX workflow failed: $($_.Exception.Message)"
        return
    }
}


# Resolve capability catalog/profile data. Repository checkouts use local files;
# standalone script launches cache the data for this run from the feature branch.
function Resolve-CapabilityDataFile {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RelativePath)

    $localPath = Join-Path -Path $scriptDirectory -ChildPath $RelativePath
    if (Test-Path -LiteralPath $localPath -PathType Leaf) {
        return (Get-Item -LiteralPath $localPath).FullName
    }

    $cacheRoot = Join-Path -Path (Join-Path -Path $script:WIDRoot -ChildPath "CapabilityData") -ChildPath $runId
    $cachePath = Join-Path -Path $cacheRoot -ChildPath $RelativePath
    $cacheDirectory = Split-Path -Path $cachePath -Parent
    New-Item -ItemType Directory -Path $cacheDirectory -Force -ErrorAction Stop | Out-Null
    $relativeUrlPath = $RelativePath -replace "\\", "/"

    foreach ($ref in @("main", "feature/capability-keep-profile")) {
        $url = "https://raw.githubusercontent.com/YAGOPOP/Windows-ISO-Debloater/$ref/$relativeUrlPath"
        $downloadPath = "$cachePath.download"
        try {
            Invoke-WebRequest -Uri $url -OutFile $downloadPath -UseBasicParsing -ErrorAction Stop
            if (-not (Test-Path -LiteralPath $downloadPath -PathType Leaf)) {
                throw "Download completed without creating the expected file."
            }
            Move-Item -LiteralPath $downloadPath -Destination $cachePath -Force -ErrorAction Stop
            Write-Log -msg "Downloaded capability data file '$RelativePath' from repository ref '$ref'."
            return $cachePath
        }
        catch {
            Remove-Item -LiteralPath $downloadPath -Force -ErrorAction SilentlyContinue
            Write-Log -msg "Unable to download capability data file '$RelativePath' from '$ref': $($_.Exception.Message)"
        }
    }

    throw "Capability data file '$RelativePath' was not found locally and could not be downloaded."
}

function Resolve-CapabilitiesMode {
    [CmdletBinding()]
    param([string]$RequestedMode, [string]$ProfilePath)

    if ($RequestedMode) { return $RequestedMode }
    if ($ProfilePath) { return "CustomProfile" }
    if ($noPrompt) { return "Recommended" }

    Write-Host ([Environment]::NewLine + "Windows capability selection mode:") -ForegroundColor Cyan
    Write-Host "  [1] Recommended profile (remove known optional capabilities; keep unknown capabilities)"
    Write-Host "  [2] Interactive selection (choose what to keep)"
    Write-Host "  [3] Custom profile (load a JSON keep profile)"
    do {
        $choice = Read-Host "Select mode [1]"
        if ([string]::IsNullOrWhiteSpace($choice) -or $choice -eq "1") { return "Recommended" }
        if ($choice -eq "2") { return "Interactive" }
        if ($choice -eq "3") { return "CustomProfile" }
        Write-Warning "Enter 1, 2, or 3."
    } while ($true)
}

function Select-CapabilitiesProfileFile {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.InitialDirectory = $scriptDirectory
    $dialog.Filter = "Capability profiles (*.json)|*.json|All files (*.*)|*.*"
    $dialog.Title = "Select Windows capability keep profile"
    $dialog.CheckFileExists = $true
    try {
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $dialog.FileName }
        return $null
    }
    finally { $dialog.Dispose() }
}

function Show-CapabilitiesSelectionDialog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object[]]$Items,
        [Parameter(Mandatory = $true)][hashtable]$RecommendedKeepLookup
    )

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "Windows ISO Debloater - Capability selection"
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
    $form.Size = New-Object System.Drawing.Size(900, 650)
    $form.MinimumSize = New-Object System.Drawing.Size(760, 500)
    $form.ShowInTaskbar = $true

    $description = New-Object System.Windows.Forms.Label
    $description.Location = New-Object System.Drawing.Point(12, 12)
    $description.Size = New-Object System.Drawing.Size(850, 42)
    $description.Text = "Checked capabilities will be kept. Unchecked catalogued optional capabilities will be removed. Unknown capabilities are kept by default; unchecking one is an explicit removal choice."
    $form.Controls.Add($description)

    $list = New-Object System.Windows.Forms.CheckedListBox
    $list.Location = New-Object System.Drawing.Point(12, 60)
    $list.Size = New-Object System.Drawing.Size(860, 475)
    $list.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $list.CheckOnClick = $true
    $list.IntegralHeight = $false
    $list.Tag = $Items

    for ($i = 0; $i -lt $Items.Count; $i++) {
        $item = $Items[$i]
        $kind = if ($item.Protected) { "PROTECTED" } elseif (-not $item.IsKnown) { "UNKNOWN" } else { $item.Category }
        $displayText = if ($item.Name -eq $item.DisplayName) { "{0}  |  {1}" -f $item.Name, $kind } else { "{0}  |  {1}  |  {2}" -f $item.Name, $kind, $item.DisplayName }
        [void]$list.Items.Add($displayText)
        $defaultChecked = [bool]($item.Protected -or $RecommendedKeepLookup.ContainsKey([string]$item.Id) -or -not $item.IsKnown)
        $list.SetItemChecked($i, $defaultChecked)
    }

    $list.add_ItemCheck({
        param($sender, $eventArgs)
        $entry = $sender.Tag[$eventArgs.Index]
        if ($entry.Protected -and $eventArgs.NewValue -eq [System.Windows.Forms.CheckState]::Unchecked) {
            $eventArgs.NewValue = [System.Windows.Forms.CheckState]::Checked
        }
    })
    $form.Controls.Add($list)

    $keepAll = New-Object System.Windows.Forms.Button
    $keepAll.Text = "Keep all"
    $keepAll.Location = New-Object System.Drawing.Point(12, 545)
    $keepAll.Size = New-Object System.Drawing.Size(100, 30)
    $keepAll.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $keepAll.Tag = $list
    $keepAll.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag
        for ($index = 0; $index -lt $targetList.Items.Count; $index++) { $targetList.SetItemChecked($index, $true) }
    })
    $form.Controls.Add($keepAll)

    $recommended = New-Object System.Windows.Forms.Button
    $recommended.Text = "Recommended"
    $recommended.Location = New-Object System.Drawing.Point(120, 545)
    $recommended.Size = New-Object System.Drawing.Size(115, 30)
    $recommended.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $recommended.Tag = [PSCustomObject]@{ List = $list; KeepLookup = $RecommendedKeepLookup }
    $recommended.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag.List
        $recommendedKeepLookup = $sender.Tag.KeepLookup
        $entries = $targetList.Tag
        for ($index = 0; $index -lt $entries.Count; $index++) {
            $entry = $entries[$index]
            $keep = [bool]($entry.Protected -or $recommendedKeepLookup.ContainsKey([string]$entry.Id) -or -not $entry.IsKnown)
            $targetList.SetItemChecked($index, $keep)
        }
    })
    $form.Controls.Add($recommended)

    $clear = New-Object System.Windows.Forms.Button
    $clear.Text = "Clear optional"
    $clear.Location = New-Object System.Drawing.Point(243, 545)
    $clear.Size = New-Object System.Drawing.Size(110, 30)
    $clear.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $clear.Tag = $list
    $clear.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag
        $entries = $targetList.Tag
        for ($index = 0; $index -lt $entries.Count; $index++) {
            if ($entries[$index].IsKnown -and -not $entries[$index].Protected) {
                $targetList.SetItemChecked($index, $false)
            }
        }
    })
    $form.Controls.Add($clear)

    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = "OK"
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ok.Location = New-Object System.Drawing.Point(690, 545)
    $ok.Size = New-Object System.Drawing.Size(85, 30)
    $ok.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
    $form.Controls.Add($ok)

    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = "Cancel"
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $cancel.Location = New-Object System.Drawing.Point(787, 545)
    $cancel.Size = New-Object System.Drawing.Size(85, 30)
    $cancel.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
    $form.Controls.Add($cancel)
    $form.AcceptButton = $ok
    $form.CancelButton = $cancel

    try {
        if ($form.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return $null }

        $keepIds = @()
        $removeIds = @()
        for ($i = 0; $i -lt $Items.Count; $i++) {
            if ($list.GetItemChecked($i)) { $keepIds += [string]$Items[$i].Id }
            elseif (-not $Items[$i].Protected) { $removeIds += [string]$Items[$i].Id }
        }

        $savedProfilePath = $null
        $saveChoice = [System.Windows.Forms.MessageBox]::Show(
            $form,
            "Save this selection as a reusable Windows capability profile?",
            "Save capability profile",
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )
        if ($saveChoice -eq [System.Windows.Forms.DialogResult]::Yes) {
            $saveDialog = New-Object System.Windows.Forms.SaveFileDialog
            $saveDialog.InitialDirectory = $scriptDirectory
            $saveDialog.Filter = "Capability profiles (*.json)|*.json"
            $saveDialog.Title = "Save capability keep profile"
            $saveDialog.FileName = "Capabilities-Custom.json"
            $saveDialog.DefaultExt = "json"
            $saveDialog.AddExtension = $true
            $saveDialog.OverwritePrompt = $true
            try {
                if ($saveDialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                    $savedProfilePath = $saveDialog.FileName
                    $knownIds = @($Items | Where-Object { $_.IsKnown } | ForEach-Object { [string]$_.Id })
                    $keptKnownIds = @($keepIds | Where-Object { $knownIds -contains $_ })
                    $removeAllKnown = ($knownIds.Count -gt 0 -and $keptKnownIds.Count -eq 0)

                    [PSCustomObject]@{
                        SchemaVersion = 1
                        Name = [System.IO.Path]::GetFileNameWithoutExtension($savedProfilePath)
                        Keep = @($keepIds | Sort-Object)
                        Remove = @($removeIds | Sort-Object)
                        RemoveAllKnown = $removeAllKnown
                    } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $savedProfilePath -Encoding UTF8
                }
            }
            finally { $saveDialog.Dispose() }
        }

        return [PSCustomObject]@{
            Keep = @($keepIds)
            Remove = @($removeIds)
            SavedProfilePath = $savedProfilePath
        }
    }
    finally { $form.Dispose() }
}


# Resolve bundled Windows package data files. Repository checkouts use local files;
# standalone script launches cache the data for this run from the package feature branch.
function Resolve-WindowsPackageDataFile {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RelativePath)

    $localPath = Join-Path -Path $scriptDirectory -ChildPath $RelativePath
    if (Test-Path -LiteralPath $localPath -PathType Leaf) {
        return (Get-Item -LiteralPath $localPath).FullName
    }

    $cacheRoot = Join-Path -Path (Join-Path -Path $script:WIDRoot -ChildPath "WindowsPackageData") -ChildPath $runId
    $cachePath = Join-Path -Path $cacheRoot -ChildPath $RelativePath
    $cacheDirectory = Split-Path -Path $cachePath -Parent
    New-Item -ItemType Directory -Path $cacheDirectory -Force -ErrorAction Stop | Out-Null
    $relativeUrlPath = $RelativePath -replace "\\", "/"

    foreach ($ref in @("feature/windows-package-keep-profile", "main")) {
        $url = "https://raw.githubusercontent.com/YAGOPOP/Windows-ISO-Debloater/$ref/$relativeUrlPath"
        $downloadPath = "$cachePath.download"
        try {
            Invoke-WebRequest -Uri $url -OutFile $downloadPath -UseBasicParsing -ErrorAction Stop
            if (-not (Test-Path -LiteralPath $downloadPath -PathType Leaf)) {
                throw "Download completed without creating the expected file."
            }
            Move-Item -LiteralPath $downloadPath -Destination $cachePath -Force -ErrorAction Stop
            Write-Log -msg "Downloaded Windows package data file '$RelativePath' from repository ref '$ref'."
            return $cachePath
        }
        catch {
            Remove-Item -LiteralPath $downloadPath -Force -ErrorAction SilentlyContinue
            Write-Log -msg "Unable to download Windows package data file '$RelativePath' from '$ref': $($_.Exception.Message)"
        }
    }

    throw "Windows package data file '$RelativePath' was not found locally and could not be downloaded."
}

function Resolve-WindowsPackagesMode {
    [CmdletBinding()]
    param([string]$RequestedMode, [string]$ProfilePath)

    if ($RequestedMode) { return $RequestedMode }
    if ($ProfilePath) { return "CustomProfile" }
    if ($noPrompt) { return "Recommended" }

    Write-Host ([Environment]::NewLine + "Windows package selection mode:") -ForegroundColor Cyan
    Write-Host "  [1] Recommended profile (remove known optional Installed packages; preserve unknown packages)"
    Write-Host "  [2] Interactive selection (choose what to keep)"
    Write-Host "  [3] Custom profile (load a JSON keep profile)"
    do {
        $choice = Read-Host "Select mode [1]"
        if ([string]::IsNullOrWhiteSpace($choice) -or $choice -eq "1") { return "Recommended" }
        if ($choice -eq "2") { return "Interactive" }
        if ($choice -eq "3") { return "CustomProfile" }
        Write-Warning "Enter 1, 2, or 3."
    } while ($true)
}

function Select-WindowsPackageProfileFile {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.InitialDirectory = $scriptDirectory
    $dialog.Filter = "Windows package profiles (*.json)|*.json|All files (*.*)|*.*"
    $dialog.Title = "Select Windows package keep profile"
    $dialog.CheckFileExists = $true
    try {
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $dialog.FileName }
        return $null
    }
    finally { $dialog.Dispose() }
}

function Show-WindowsPackageSelectionDialog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object[]]$Items,
        [Parameter(Mandatory = $true)][hashtable]$RecommendedKeepLookup
    )

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "Windows ISO Debloater - Windows package selection"
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
    $form.Size = New-Object System.Drawing.Size(940, 660)
    $form.MinimumSize = New-Object System.Drawing.Size(780, 520)
    $form.ShowInTaskbar = $true

    $description = New-Object System.Windows.Forms.Label
    $description.Location = New-Object System.Drawing.Point(12, 12)
    $description.Size = New-Object System.Drawing.Size(900, 48)
    $description.Text = "Checked packages will be kept. Only catalogued optional packages with Installed records can be removed. Unknown packages and non-Installed package states are always preserved."
    $form.Controls.Add($description)

    $list = New-Object System.Windows.Forms.CheckedListBox
    $list.Location = New-Object System.Drawing.Point(12, 66)
    $list.Size = New-Object System.Drawing.Size(900, 470)
    $list.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $list.CheckOnClick = $true
    $list.IntegralHeight = $false
    $list.Tag = $Items

    for ($i = 0; $i -lt $Items.Count; $i++) {
        $item = $Items[$i]
        $kind = if ($item.Protected) { "PROTECTED" } else { $item.Category }
        $releaseText = if ($item.ReleaseTypes.Count -gt 0) { $item.ReleaseTypes -join ", " } else { "Release type unavailable" }
        $displayText = "{0}  |  {1}  |  {2} Installed record(s)  |  {3}" -f $item.Name, $kind, $item.PackageNames.Count, $releaseText
        [void]$list.Items.Add($displayText)
        $defaultChecked = [bool]($item.Protected -or $RecommendedKeepLookup.ContainsKey([string]$item.Id))
        $list.SetItemChecked($i, $defaultChecked)
    }

    $list.add_ItemCheck({
        param($sender, $eventArgs)
        $entry = $sender.Tag[$eventArgs.Index]
        if ($entry.Protected -and $eventArgs.NewValue -eq [System.Windows.Forms.CheckState]::Unchecked) {
            $eventArgs.NewValue = [System.Windows.Forms.CheckState]::Checked
        }
    })
    $form.Controls.Add($list)

    $keepAll = New-Object System.Windows.Forms.Button
    $keepAll.Text = "Keep all"
    $keepAll.Location = New-Object System.Drawing.Point(12, 548)
    $keepAll.Size = New-Object System.Drawing.Size(100, 30)
    $keepAll.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $keepAll.Tag = $list
    $keepAll.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag
        for ($index = 0; $index -lt $targetList.Items.Count; $index++) { $targetList.SetItemChecked($index, $true) }
    })
    $form.Controls.Add($keepAll)

    $recommended = New-Object System.Windows.Forms.Button
    $recommended.Text = "Recommended"
    $recommended.Location = New-Object System.Drawing.Point(120, 548)
    $recommended.Size = New-Object System.Drawing.Size(115, 30)
    $recommended.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $recommended.Tag = [PSCustomObject]@{ List = $list; KeepLookup = $RecommendedKeepLookup }
    $recommended.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag.List
        $recommendedKeepLookup = $sender.Tag.KeepLookup
        $entries = $targetList.Tag
        for ($index = 0; $index -lt $entries.Count; $index++) {
            $entry = $entries[$index]
            $keep = [bool]($entry.Protected -or $recommendedKeepLookup.ContainsKey([string]$entry.Id))
            $targetList.SetItemChecked($index, $keep)
        }
    })
    $form.Controls.Add($recommended)

    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = "OK"
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ok.Location = New-Object System.Drawing.Point(728, 548)
    $ok.Size = New-Object System.Drawing.Size(85, 30)
    $ok.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
    $form.Controls.Add($ok)

    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = "Cancel"
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $cancel.Location = New-Object System.Drawing.Point(827, 548)
    $cancel.Size = New-Object System.Drawing.Size(85, 30)
    $cancel.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
    $form.Controls.Add($cancel)
    $form.AcceptButton = $ok
    $form.CancelButton = $cancel

    try {
        if ($form.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return $null }

        $keepIds = @()
        for ($i = 0; $i -lt $Items.Count; $i++) {
            if ($list.GetItemChecked($i)) { $keepIds += [string]$Items[$i].Id }
        }

        $savedProfilePath = $null
        $saveChoice = [System.Windows.Forms.MessageBox]::Show(
            $form,
            "Save this selection as a reusable Windows package profile?",
            "Save Windows package profile",
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )
        if ($saveChoice -eq [System.Windows.Forms.DialogResult]::Yes) {
            $saveDialog = New-Object System.Windows.Forms.SaveFileDialog
            $saveDialog.InitialDirectory = $scriptDirectory
            $saveDialog.Filter = "Windows package profiles (*.json)|*.json"
            $saveDialog.Title = "Save Windows package keep profile"
            $saveDialog.FileName = "WindowsPackages-Custom.json"
            $saveDialog.DefaultExt = "json"
            $saveDialog.AddExtension = $true
            $saveDialog.OverwritePrompt = $true
            try {
                if ($saveDialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                    $savedProfilePath = $saveDialog.FileName
                    $knownIds = @($Items | ForEach-Object { [string]$_.Id })
                    $keptKnownIds = @($keepIds | Where-Object { $knownIds -contains $_ })
                    $removeAllKnown = ($knownIds.Count -gt 0 -and $keptKnownIds.Count -eq 0)

                    [PSCustomObject]@{
                        SchemaVersion = 1
                        Name = [System.IO.Path]::GetFileNameWithoutExtension($savedProfilePath)
                        Keep = @($keepIds | Sort-Object)
                        RemoveAllKnown = $removeAllKnown
                    } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $savedProfilePath -Encoding UTF8
                }
            }
            finally { $saveDialog.Dispose() }
        }

        return [PSCustomObject]@{
            Keep = @($keepIds)
            SavedProfilePath = $savedProfilePath
        }
    }
    finally { $form.Dispose() }
}

function Invoke-WindowsPackageRemovalWorkflow {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$MountPath, [string]$Language)

    try {
        Write-Host ([Environment]::NewLine + "[INFO] Inventorying Windows packages...") -ForegroundColor Cyan
        Write-Log -msg "Inventorying Windows packages"

        $allPackages = @(Get-WIDWindowsPackages -MountPath $MountPath)
        $installedPackages = @($allPackages | Where-Object { ([string]$_.PackageState).Trim() -ieq "Installed" })
        $nonInstalledPackages = @($allPackages | Where-Object { ([string]$_.PackageState).Trim() -ine "Installed" })
        Write-Log -msg "Windows package inventory contains $($allPackages.Count) records; $($installedPackages.Count) Installed; $($nonInstalledPackages.Count) in other states."

        if ($allPackages.Count -eq 0) {
            Write-Host "  No Windows package records were returned by DISM." -ForegroundColor Yellow
            Write-Log -msg "Windows package inventory was empty; package removal skipped."
            return
        }

        $catalogPath = Resolve-WindowsPackageDataFile -RelativePath "Data/WindowsPackageCatalog.json"
        $catalogDocument = Get-Content -LiteralPath $catalogPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($catalogDocument.SchemaVersion -ne 1 -or $null -eq $catalogDocument.PSObject.Properties["Packages"]) {
            throw "Unsupported or invalid Windows package catalog schema in '$catalogPath'."
        }

        $catalogById = @{}
        foreach ($catalogItem in @($catalogDocument.Packages)) {
            if ([string]::IsNullOrWhiteSpace([string]$catalogItem.Id) -or
                [string]::IsNullOrWhiteSpace([string]$catalogItem.Name) -or
                $null -eq $catalogItem.NamePatterns -or @($catalogItem.NamePatterns).Count -eq 0) {
                throw "Windows package catalog contains an entry without Id, Name, or NamePatterns."
            }

            $id = [string]$catalogItem.Id
            if ($catalogById.ContainsKey($id)) { throw "Duplicate Windows package catalog Id '$id'." }
            $catalogById[$id] = $catalogItem
        }

        $recommendedProfilePath = Resolve-WindowsPackageDataFile -RelativePath "Profiles/WindowsPackages/Recommended.json"
        $recommendedProfileData = Import-RecommendedKeepProfile -Path $recommendedProfilePath -ProfileType "Windows package" -CatalogById $catalogById

        $groups = @{}
        $unknownInstalled = 0
        $invalidRecords = 0
        $ambiguousInstalled = 0
        $nonInstalledStates = @{}

        foreach ($package in $allPackages) {
            $packageName = [string]$package.PackageName
            $packageState = ([string]$package.PackageState).Trim()
            if ([string]::IsNullOrWhiteSpace($packageName) -or [string]::IsNullOrWhiteSpace($packageState)) {
                $invalidRecords++
                Write-Log -msg "Preserving a Windows package record with missing PackageName or PackageState."
                continue
            }

            if ($packageState -ine "Installed") {
                if (-not $nonInstalledStates.ContainsKey($packageState)) { $nonInstalledStates[$packageState] = 0 }
                $nonInstalledStates[$packageState]++
            }

            $matchedCatalog = @()
            foreach ($catalogItem in @($catalogDocument.Packages)) {
                $matched = $false
                foreach ($patternTemplate in @($catalogItem.NamePatterns)) {
                    $pattern = ([string]$patternTemplate).Replace("{Language}", [string]$Language)
                    if ($packageName -like $pattern) {
                        $matched = $true
                        break
                    }
                }
                if ($matched) { $matchedCatalog += $catalogItem }
            }

            if ($matchedCatalog.Count -gt 1) {
                if ($packageState -ieq "Installed") { $ambiguousInstalled++ }
                Write-Log -msg "Windows package '$packageName' matched multiple catalog entries; preserving it as ambiguous."
                continue
            }
            if ($matchedCatalog.Count -eq 0) {
                if ($packageState -ieq "Installed") { $unknownInstalled++ }
                continue
            }
            if ($packageState -ine "Installed") {
                Write-Log -msg "Preserving catalogued Windows package '$packageName' because its state is '$packageState', not Installed."
                continue
            }

            $catalogItem = $matchedCatalog[0]
            $logicalId = [string]$catalogItem.Id
            if (-not $groups.ContainsKey($logicalId)) {
                $groups[$logicalId] = [PSCustomObject]@{
                    Id = $logicalId
                    Name = [string]$catalogItem.Name
                    Category = if ([string]::IsNullOrWhiteSpace([string]$catalogItem.Category)) { "Other" } else { [string]$catalogItem.Category }
                    Description = [string]$catalogItem.Description
                    IsKnown = $true
                    Protected = [bool]$catalogItem.Protected
                    PackageNames = @()
                    ReleaseTypes = @()
                }
            }

            if ($groups[$logicalId].PackageNames -notcontains $packageName) {
                $groups[$logicalId].PackageNames += $packageName
            }
            $releaseType = [string]$package.ReleaseType
            if (-not [string]::IsNullOrWhiteSpace($releaseType) -and $groups[$logicalId].ReleaseTypes -notcontains $releaseType) {
                $groups[$logicalId].ReleaseTypes += $releaseType
            }
        }

        $stateSummary = @($nonInstalledStates.Keys | Sort-Object | ForEach-Object { "$_=$($nonInstalledStates[$_])" }) -join ", "
        if (-not $stateSummary) { $stateSummary = "none" }

        Write-Host ([Environment]::NewLine + "[INFO] Windows package inventory") -ForegroundColor Cyan
        Write-Host "  Records: $($allPackages.Count); Installed: $($installedPackages.Count); other states: $($nonInstalledPackages.Count) ($stateSummary)" -ForegroundColor DarkGray
        Write-Host "  Unknown Installed records preserved: $unknownInstalled; ambiguous Installed records preserved: $ambiguousInstalled; invalid records preserved: $invalidRecords." -ForegroundColor DarkGray
        Write-Log -msg "Windows package inventory summary: $($allPackages.Count) total; $($installedPackages.Count) Installed; other states: $stateSummary; $unknownInstalled unknown Installed; $ambiguousInstalled ambiguous Installed; $invalidRecords invalid."

        if ($groups.Count -eq 0) {
            Write-Host "  No catalogued Installed Windows packages are eligible for removal." -ForegroundColor Yellow
            Write-Log -msg "No catalogued Installed Windows package groups found; removal skipped."
            return
        }

        $mode = Resolve-WindowsPackagesMode -RequestedMode $WindowsPackagesMode -ProfilePath $WindowsPackagesProfilePath
        $profileName = $mode
        $keepIds = @()

        if ($mode -eq "Interactive") {
            $selectionItems = @($groups.Values | Sort-Object Category, Name)
            $selection = Show-WindowsPackageSelectionDialog -Items $selectionItems -RecommendedKeepLookup $recommendedProfileData.KeepLookup
            if ($null -eq $selection) {
                Write-Host "  Windows package selection cancelled; no packages were removed." -ForegroundColor Yellow
                Write-Log -msg "Interactive Windows package selection cancelled."
                return
            }
            $keepIds = @($selection.Keep)
            if ($selection.SavedProfilePath) {
                Write-Host "  Saved Windows package profile: $($selection.SavedProfilePath)" -ForegroundColor Green
                Write-Log -msg "Saved Windows package profile: $($selection.SavedProfilePath)"
            }
            $profileName = "Interactive selection"
        }
        else {
            if ($mode -eq "Recommended") {
                $profilePath = $recommendedProfileData.Path
            }
            elseif ($mode -eq "CustomProfile") {
                $profilePath = $WindowsPackagesProfilePath
                if (-not $profilePath) { $profilePath = Select-WindowsPackageProfileFile }
                if (-not $profilePath) {
                    Write-Host "  No Windows package profile selected; no packages were removed." -ForegroundColor Yellow
                    Write-Log -msg "Custom Windows package profile selection cancelled."
                    return
                }
                if (-not [System.IO.Path]::IsPathRooted($profilePath)) {
                    $profilePath = Join-Path -Path (Get-Location).Path -ChildPath $profilePath
                }
                $profilePath = (Resolve-Path -LiteralPath $profilePath -ErrorAction Stop).Path
            }
            else {
                throw "Unsupported Windows package mode '$mode'."
            }

            $profile = if ($mode -eq "Recommended") { $recommendedProfileData.Profile } else { Get-Content -LiteralPath $profilePath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop }
            if ($profile.SchemaVersion -ne 1 -or $null -eq $profile.PSObject.Properties["Keep"]) {
                throw "Windows package profile '$profilePath' must use SchemaVersion 1 and contain a Keep array."
            }

            $keepIds = @($profile.Keep | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $availableCatalogIds = @($groups.Values | ForEach-Object { [string]$_.Id } | Sort-Object -Unique)
            $availableKeepIds = @($keepIds | Where-Object { $availableCatalogIds -contains $_ })
            if ($mode -eq "CustomProfile" -and $availableCatalogIds.Count -gt 0 -and $availableKeepIds.Count -eq 0 -and -not [bool]$profile.RemoveAllKnown) {
                throw "Windows package profile keeps no catalogued package present in this image. Add RemoveAllKnown=true to explicitly allow removing every known optional package."
            }

            foreach ($id in $keepIds) {
                if (-not $catalogById.ContainsKey([string]$id)) {
                    throw "Windows package profile contains unknown catalog ID '$id'. Check the ID against Data/WindowsPackageCatalog.json."
                }
            }
            $profileName = if ($profile.Name) { [string]$profile.Name } else { $mode }
        }

        $keepLookup = @{}
        foreach ($id in $keepIds) { $keepLookup[[string]$id] = $true }

        $removalPlan = @()
        $keptCount = 0
        foreach ($group in $groups.Values) {
            $shouldRemove = (-not $keepLookup.ContainsKey([string]$group.Id)) -and (-not $group.Protected)
            if ($shouldRemove) { $removalPlan += $group } else { $keptCount++ }
        }

        $packageInstancesToRemove = 0
        foreach ($group in $removalPlan) { $packageInstancesToRemove += $group.PackageNames.Count }

        Write-Host ([Environment]::NewLine + "[INFO] Windows package profile: $profileName") -ForegroundColor Cyan
        Write-Host "  Plan: keep $keptCount logical packages; remove $($removalPlan.Count) logical packages ($packageInstancesToRemove Installed package records)." -ForegroundColor DarkGray
        Write-Log -msg "Windows package profile '$profileName': $($groups.Count) catalogued Installed logical packages; $keptCount kept; $($removalPlan.Count) selected for removal; $packageInstancesToRemove Installed records."

        if ($removalPlan.Count -eq 0) {
            Write-Host "  No Windows packages are selected for removal." -ForegroundColor Green
            Write-Log -msg "Windows package removal plan is empty."
            return
        }

        Write-Host ([Environment]::NewLine + "  Windows package removal preview:") -ForegroundColor Yellow
        foreach ($group in @($removalPlan | Sort-Object Category, Name)) {
            $releaseText = if ($group.ReleaseTypes.Count -gt 0) { $group.ReleaseTypes -join ", " } else { "Release type unavailable" }
            Write-Host ("    - {0} ({1} Installed record(s); {2})" -f $group.Name, $group.PackageNames.Count, $releaseText)
        }

        if (-not $noPrompt) {
            $confirm = Get-Confirmation -Question "Apply this Windows package removal plan?" -DefaultValue $true -Description "$($removalPlan.Count) logical packages / $packageInstancesToRemove Installed records will be removed"
            if (-not $confirm) {
                Write-Host "  Windows package removal skipped by user." -ForegroundColor Yellow
                Write-Log -msg "Windows package removal plan declined by user."
                return
            }
        }

        $removedGroups = 0
        $partialGroups = 0
        $failedGroups = 0
        $removedRecords = 0
        $failedRecords = 0
        $orderedPlan = @($removalPlan | Sort-Object Category, Name)

        for ($index = 0; $index -lt $orderedPlan.Count; $index++) {
            $group = $orderedPlan[$index]
            $counter = "[{0}/{1}]" -f ($index + 1), $orderedPlan.Count
            Write-Host ("  {0} {1}" -f $counter, $group.Name) -NoNewline

            $groupFailures = 0
            $lastFailureMessage = $null
            foreach ($packageName in @($group.PackageNames | Sort-Object)) {
                try {
                    Remove-WIDWindowsPackage -MountPath $MountPath -PackageName $packageName -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
                    $removedRecords++
                    Write-Log -msg "Removed Windows package '$($group.Name)' (internal identity '$packageName')."
                }
                catch {
                    $groupFailures++
                    $failedRecords++
                    $lastFailureMessage = $_.Exception.Message
                    Write-Log -msg "Failed to remove Windows package '$($group.Name)' (internal identity '$packageName'): $lastFailureMessage"
                }
            }

            if ($groupFailures -eq 0) {
                $removedGroups++
                Write-Host " [REMOVED]" -ForegroundColor Green
            }
            elseif ($groupFailures -lt $group.PackageNames.Count) {
                $partialGroups++
                $shortFailure = ($lastFailureMessage -replace '\s+', ' ').Trim()
                if ($shortFailure.Length -gt 110) { $shortFailure = $shortFailure.Substring(0, 107) + "..." }
                Write-Host (" [PARTIAL: {0}]" -f $shortFailure) -ForegroundColor Yellow
            }
            else {
                $failedGroups++
                $shortFailure = ($lastFailureMessage -replace '\s+', ' ').Trim()
                if ($shortFailure.Length -gt 110) { $shortFailure = $shortFailure.Substring(0, 107) + "..." }
                Write-Host (" [FAILED: {0}]" -f $shortFailure) -ForegroundColor Red
            }
        }

        Write-Host ([Environment]::NewLine + ("[INFO] Windows package result: {0} groups removed; {1} partial; {2} failed; {3} package records removed; {4} failed." -f $removedGroups, $partialGroups, $failedGroups, $removedRecords, $failedRecords)) -ForegroundColor Cyan
        Write-Log -msg "Windows package removal summary: $removedGroups groups removed; $partialGroups partial; $failedGroups failed; $removedRecords records removed; $failedRecords records failed."
        return
    }
    catch {
        Write-Host "[ERROR] Windows package workflow failed; package removal was not completed: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -msg "Windows package workflow failed: $($_.Exception.Message)"
        return
    }
}


function Invoke-CapabilityRemovalWorkflow {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$MountPath, [string]$Language)

    try {
        Write-Host ([Environment]::NewLine + "[INFO] Inventorying installed Windows capabilities...") -ForegroundColor Cyan
        Write-Log -msg "Inventorying Windows capabilities"

        $allCapabilities = @(Get-WIDWindowsCapabilities -MountPath $MountPath)
        $inventory = @($allCapabilities | Where-Object { [string]$_.State -eq "Installed" })
        $notInstalledCount = $allCapabilities.Count - $inventory.Count
        Write-Log -msg "Windows capability inventory contains $($allCapabilities.Count) records; $($inventory.Count) installed; $notInstalledCount not installed."

        if ($inventory.Count -eq 0) {
            Write-Host "  No installed Windows capabilities were found." -ForegroundColor Yellow
            Write-Log -msg "No installed capabilities found; capability removal skipped."
            return
        }

        $catalogPath = Resolve-CapabilityDataFile -RelativePath "Data/CapabilityCatalog.json"
        $catalogDocument = Get-Content -LiteralPath $catalogPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($catalogDocument.SchemaVersion -ne 1 -or $null -eq $catalogDocument.Capabilities) {
            throw "Unsupported or invalid capability catalog schema in '$catalogPath'."
        }

        $catalogById = @{}
        foreach ($catalogItem in @($catalogDocument.Capabilities)) {
            if ([string]::IsNullOrWhiteSpace([string]$catalogItem.Id) -or
                [string]::IsNullOrWhiteSpace([string]$catalogItem.Name) -or
                $null -eq $catalogItem.NamePatterns -or @($catalogItem.NamePatterns).Count -eq 0) {
                throw "Capability catalog contains an entry without Id, Name, or NamePatterns."
            }

            $id = [string]$catalogItem.Id
            if ($catalogById.ContainsKey($id)) { throw "Duplicate capability catalog Id '$id'." }
            $catalogById[$id] = $catalogItem
        }

        $recommendedProfilePath = Resolve-CapabilityDataFile -RelativePath "Profiles/Capabilities/Recommended.json"
        $recommendedProfileData = Import-RecommendedKeepProfile -Path $recommendedProfilePath -ProfileType "Windows capability" -CatalogById $catalogById

        $groups = @{}
        $invalidRecords = 0
        $ambiguousRecords = 0
        foreach ($capability in $inventory) {
            $capabilityName = [string]$capability.Name
            if ([string]::IsNullOrWhiteSpace($capabilityName)) {
                $invalidRecords++
                Write-Log -msg "Preserving an installed capability record with a missing Name."
                continue
            }

            $matchedCatalog = @()
            foreach ($catalogItem in @($catalogDocument.Capabilities)) {
                $matched = $false
                foreach ($patternTemplate in @($catalogItem.NamePatterns)) {
                    $pattern = ([string]$patternTemplate).Replace("{Language}", [string]$Language)
                    if ($capabilityName -like $pattern) {
                        $matched = $true
                        break
                    }
                }
                if ($matched) { $matchedCatalog += $catalogItem }
            }

            if ($matchedCatalog.Count -gt 1) {
                $ambiguousRecords++
                Write-Log -msg "Capability '$capabilityName' matched multiple catalog entries; preserving it as unknown."
                $catalogItem = $null
            }
            elseif ($matchedCatalog.Count -eq 1) {
                $catalogItem = $matchedCatalog[0]
            }
            else {
                $catalogItem = $null
            }

            if ($catalogItem) {
                $logicalId = [string]$catalogItem.Id
                $friendlyName = [string]$catalogItem.Name
                $category = [string]$catalogItem.Category
                $isKnown = $true
                $protected = [bool]$catalogItem.Protected
            }
            else {
                $logicalId = "capability:$capabilityName"
                $actualDisplayName = [string]$capability.DisplayName
                if ([string]::IsNullOrWhiteSpace($actualDisplayName)) { $actualDisplayName = $capabilityName }
                $friendlyName = $actualDisplayName
                $category = "Unknown"
                $isKnown = $false
                $protected = $false
            }

            if (-not $groups.ContainsKey($logicalId)) {
                $resolvedCategory = if ([string]::IsNullOrWhiteSpace($category)) { "Other" } else { $category }
                $groups[$logicalId] = [PSCustomObject]@{
                    Id = $logicalId
                    Name = $friendlyName
                    DisplayName = $capabilityName
                    Category = $resolvedCategory
                    IsKnown = $isKnown
                    Protected = $protected
                    CapabilityNames = @()
                }
            }

            if ($groups[$logicalId].CapabilityNames -notcontains $capabilityName) {
                $groups[$logicalId].CapabilityNames += $capabilityName
            }
        }

        if ($groups.Count -eq 0) {
            Write-Host "  No installed capability records with usable identifiers were found; nothing will be removed." -ForegroundColor Yellow
            Write-Log -msg "No installed capabilities with usable Name values; capability removal skipped."
            return
        }

        $mode = Resolve-CapabilitiesMode -RequestedMode $CapabilitiesMode -ProfilePath $CapabilitiesProfilePath
        $profileName = $mode
        $keepIds = @()
        $removeIds = @()

        if ($mode -eq "Interactive") {
            $selectionItems = @($groups.Values | Sort-Object Category, Name)
            $selection = Show-CapabilitiesSelectionDialog -Items $selectionItems -RecommendedKeepLookup $recommendedProfileData.KeepLookup
            if ($null -eq $selection) {
                Write-Host "  Capability selection cancelled; no capabilities were removed." -ForegroundColor Yellow
                Write-Log -msg "Interactive capability selection cancelled."
                return
            }
            $keepIds = @($selection.Keep)
            $removeIds = @($selection.Remove)
            if ($selection.SavedProfilePath) {
                Write-Host "  Saved capability profile: $($selection.SavedProfilePath)" -ForegroundColor Green
                Write-Log -msg "Saved capability profile: $($selection.SavedProfilePath)"
            }
            $profileName = "Interactive selection"
        }
        else {
            if ($mode -eq "Recommended") {
                $profilePath = $recommendedProfileData.Path
            }
            elseif ($mode -eq "CustomProfile") {
                $profilePath = $CapabilitiesProfilePath
                if (-not $profilePath) { $profilePath = Select-CapabilitiesProfileFile }
                if (-not $profilePath) {
                    Write-Host "  No capability profile selected; no capabilities were removed." -ForegroundColor Yellow
                    Write-Log -msg "Custom capability profile selection cancelled."
                    return
                }
                if (-not [System.IO.Path]::IsPathRooted($profilePath)) {
                    $profilePath = Join-Path -Path (Get-Location).Path -ChildPath $profilePath
                }
                $profilePath = (Resolve-Path -LiteralPath $profilePath -ErrorAction Stop).Path
            }
            else { throw "Unsupported capabilities mode '$mode'." }

            $profile = if ($mode -eq "Recommended") { $recommendedProfileData.Profile } else { Get-Content -LiteralPath $profilePath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop }
            if ($profile.SchemaVersion -ne 1 -or $null -eq $profile.PSObject.Properties["Keep"]) {
                throw "Capability profile '$profilePath' must use SchemaVersion 1 and contain a Keep array."
            }

            $keepIds = @($profile.Keep | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $availableCatalogIds = @($groups.Values | Where-Object { $_.IsKnown } | ForEach-Object { [string]$_.Id } | Sort-Object -Unique)
            $availableCatalogKeepIds = @($keepIds | Where-Object { $availableCatalogIds -contains $_ })
            if ($mode -eq "CustomProfile" -and $availableCatalogIds.Count -gt 0 -and $availableCatalogKeepIds.Count -eq 0 -and -not [bool]$profile.RemoveAllKnown) {
                throw "Capability profile keeps no catalogued capability present in this image. Add RemoveAllKnown=true to explicitly allow removing every known optional capability."
            }

            if ($null -ne $profile.Remove) {
                $removeIds = @($profile.Remove | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            }

            foreach ($id in @($keepIds) + @($removeIds)) {
                if (-not $catalogById.ContainsKey([string]$id) -and [string]$id -notmatch '^capability:.+') {
                    throw "Capability profile contains unknown catalog ID '$id'. Check the ID against Data/CapabilityCatalog.json."
                }
            }

            $profileName = if ($profile.Name) { [string]$profile.Name } else { $mode }
            $keepLookupCheck = @{}
            foreach ($id in $keepIds) { $keepLookupCheck[[string]$id] = $true }
            foreach ($id in $removeIds) {
                if ($keepLookupCheck.ContainsKey([string]$id)) {
                    throw "Capability profile lists '$id' in both Keep and Remove."
                }
            }
        }

        $keepLookup = @{}
        foreach ($id in $keepIds) { $keepLookup[[string]$id] = $true }
        $removeLookup = @{}
        foreach ($id in $removeIds) { $removeLookup[[string]$id] = $true }

        $removalPlan = @()
        $keptCount = 0
        $unknownCount = 0
        foreach ($group in $groups.Values) {
            if (-not $group.IsKnown) { $unknownCount++ }

            if ($group.Protected) {
                $shouldRemove = $false
                if ($removeLookup.ContainsKey([string]$group.Id)) {
                    Write-Log -msg "Ignoring removal request for protected capability '$($group.Name)'."
                }
            }
            elseif ($group.IsKnown) {
                $shouldRemove = -not $keepLookup.ContainsKey([string]$group.Id)
            }
            else {
                $shouldRemove = $removeLookup.ContainsKey([string]$group.Id)
            }

            if ($shouldRemove) { $removalPlan += $group } else { $keptCount++ }
        }

        $capabilityInstancesToRemove = 0
        foreach ($group in $removalPlan) { $capabilityInstancesToRemove += $group.CapabilityNames.Count }

        Write-Host ([Environment]::NewLine + "[INFO] Windows capability profile: $profileName") -ForegroundColor Cyan
        Write-Host "  Inventory: $($allCapabilities.Count) capability records; $($inventory.Count) installed; $($groups.Count) logical capabilities; $unknownCount unknown; $invalidRecords invalid; $ambiguousRecords ambiguous (preserved)." -ForegroundColor DarkGray
        Write-Host "  Plan: keep $keptCount capabilities; remove $($removalPlan.Count) capabilities ($capabilityInstancesToRemove installed records)." -ForegroundColor DarkGray
        Write-Log -msg "Capability profile '$profileName': $($groups.Count) logical capabilities; $keptCount kept; $($removalPlan.Count) selected for removal; $unknownCount unknown; $invalidRecords invalid; $ambiguousRecords ambiguous."

        if ($removalPlan.Count -eq 0) {
            Write-Host "  No Windows capabilities are selected for removal." -ForegroundColor Green
            Write-Log -msg "Capability removal plan is empty."
            return
        }

        Write-Host ([Environment]::NewLine + "  Capability removal preview:") -ForegroundColor Yellow
        foreach ($group in @($removalPlan | Sort-Object Category, Name)) {
            Write-Host ("    - {0} ({1} installed capability records)" -f $group.Name, $group.CapabilityNames.Count)
        }

        if (-not $noPrompt) {
            $confirm = Get-Confirmation -Question "Apply this Windows capability removal plan?" -DefaultValue $true -Description "$($removalPlan.Count) capabilities will be removed"
            if (-not $confirm) {
                Write-Host "  Capability removal skipped by user." -ForegroundColor Yellow
                Write-Log -msg "Capability removal plan declined by user."
                return
            }
        }

        $removedCapabilities = 0
        $failedCapabilities = 0
        $removedRecords = 0
        $failedRecords = 0
        $orderedPlan = @($removalPlan | Sort-Object Category, Name)
        for ($index = 0; $index -lt $orderedPlan.Count; $index++) {
            $group = $orderedPlan[$index]
            $counter = "[{0}/{1}]" -f ($index + 1), $orderedPlan.Count
            Write-Host ("  {0} {1}" -f $counter, $group.Name) -NoNewline

            $groupFailures = 0
            foreach ($capabilityName in $group.CapabilityNames) {
                try {
                    Remove-WIDWindowsCapability -MountPath $MountPath -CapabilityName $capabilityName -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
                    $removedRecords++
                    Write-Log -msg "Removed capability '$($group.Name)' (internal capability identifier '$capabilityName')."
                }
                catch {
                    $groupFailures++
                    $failedRecords++
                    Write-Log -msg "Failed to remove capability '$($group.Name)' (internal capability identifier '$capabilityName'): $($_.Exception.Message)"
                }
            }

            if ($groupFailures -eq 0) {
                $removedCapabilities++
                Write-Host " [REMOVED]" -ForegroundColor Green
            }
            elseif ($groupFailures -lt $group.CapabilityNames.Count) {
                $failedCapabilities++
                Write-Host " [PARTIAL]" -ForegroundColor Yellow
            }
            else {
                $failedCapabilities++
                Write-Host " [FAILED]" -ForegroundColor Red
            }
        }

        Write-Host ([Environment]::NewLine + ("[INFO] Capability result: {0} capabilities removed/partially removed; {1} failed; {2} records removed; {3} records failed." -f $removedCapabilities, $failedCapabilities, $removedRecords, $failedRecords)) -ForegroundColor Cyan
        Write-Log -msg "Capability removal summary: $removedCapabilities groups fully removed; $failedCapabilities groups had failures; $removedRecords records removed; $failedRecords records failed."
        return
    }
    catch {
        Write-Host "[ERROR] Capability workflow failed; capability removal was not completed: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -msg "Capability workflow failed: $($_.Exception.Message)"
        return
    }
}


# Remove AppX applications using an inventory-driven keep profile.
if ($DoAppxRemove) {
    Invoke-AppxRemovalWorkflow -MountPath $installMountDir 
} else {
    Write-Log -msg "Skipped AppX removal"
}

# Remove Windows capabilities using their independent inventory/catalog/profile workflow.
if ($DoCapabilitiesRemove) {
    Invoke-CapabilityRemovalWorkflow -MountPath $installMountDir -Language $langCode 
} else {
    Write-Log -msg "Skipped Windows capability removal"
}

# Windows Packages use their own inventory/catalog/keep-profile workflow.
if ($DoWindowsPackagesRemove) {
    Invoke-WindowsPackageRemovalWorkflow -MountPath $installMountDir -Language $langCode 
} else {
    Write-Log -msg "Skipped Windows package removal"
}


# Remove AI components
if ($buildNumber -ge 22000) {
    if ($DoAIRemove) {
        Write-Host ("`n[INFO] Removing AI components...") -ForegroundColor Cyan
        Write-Log -msg "Removing AI components"

        # Remove AI Packages
        # AI-related provisioned packages (case-insensitive alphabetical order).
        $AIpatterns = @(
            "Microsoft.Copilot*",
            "Microsoft.Edge.GameAssist*",
            "Microsoft.Office.ActionsServer*",
            "Microsoft.Windows.Ai.Copilot.Provider*",
            "Microsoft.Windows.Copilot*",
            "Microsoft.WritingAssistant*",
            "MicrosoftWindows.Client.AIX*",
            "MicrosoftWindows.Client.CoPilot*",
            "MicrosoftWindows.Client.CoreAI*"
        )
        Write-Host "  - Removing Provisioned AI packages..." -ForegroundColor DarkGray
        Write-Log -msg "Removing Provisioned AI packages"

        # Enumerate provisioned AppX packages once, then match every AI pattern
        # against the same object inventory.
        $aiInventoryAvailable = $true
        try {
            $aiInventory = @(Get-WIDProvisionedAppxPackages -MountPath $installMountDir)
            Write-Log -msg "Enumerated $($aiInventory.Count) provisioned AppX objects for AI component matching."
        }
        catch {
            $aiInventoryAvailable = $false
            Write-Log -msg "Failed to enumerate provisioned AppX packages for AI removal: $($_.Exception.Message)"
            Write-Host "  [ERROR] Unable to enumerate provisioned AI packages; package removal skipped." -ForegroundColor Red
        }

        if ($aiInventoryAvailable) {
            $aiPatternResults = @()
            $aiCandidates = @{}

            for ($i = 0; $i -lt $AIpatterns.Count; $i++) {
                $pattern = $AIpatterns[$i]
                $matchedPackages = @(
                    $aiInventory | Where-Object {
                        $null -ne $_.PackageName -and $_.PackageName -like $pattern
                    }
                )

                $aiPatternResults += [PSCustomObject]@{
                    Pattern = $pattern
                    Matches = $matchedPackages.Count
                    Removed = 0
                    Failed = 0
                }

                foreach ($package in $matchedPackages) {
                    $packageName = [string]$package.PackageName
                    if ([string]::IsNullOrWhiteSpace($packageName)) {
                        continue
                    }

                    if (-not $aiCandidates.ContainsKey($packageName)) {
                        $aiCandidates[$packageName] = [PSCustomObject]@{
                            Package = $package
                            Name = $packageName
                            PatternIndexes = @()
                        }
                    }

                    $candidate = $aiCandidates[$packageName]
                    if ($candidate.PatternIndexes -notcontains $i) {
                        $candidate.PatternIndexes += $i
                    }
                }
            }

            $aiRemoved = 0
            $aiFailed = 0

            foreach ($candidate in $aiCandidates.Values) {
                try {
                    Remove-WIDProvisionedAppxPackage -MountPath $installMountDir -PackageName $candidate.Name -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM

                    $aiRemoved++
                    foreach ($patternIndex in $candidate.PatternIndexes) {
                        $aiPatternResults[$patternIndex].Removed++
                    }
                }
                catch {
                    $aiFailed++
                    Write-Log -msg "Removing provisioned AI package '$($candidate.Name)' failed: $($_.Exception.Message)"
                    foreach ($patternIndex in $candidate.PatternIndexes) {
                        $aiPatternResults[$patternIndex].Failed++
                    }
                }
            }

            for ($i = 0; $i -lt $aiPatternResults.Count; $i++) {
                $result = $aiPatternResults[$i]
                if ($result.Matches -eq 0) {
                    Write-Log -msg "AI package pattern not found: $($result.Pattern)"
                }
                elseif ($result.Failed -gt 0) {
                    Write-Log -msg "AI package pattern '$($result.Pattern)': $($result.Removed) removed, $($result.Failed) failed."
                }
                else {
                    Write-Log -msg "AI package pattern '$($result.Pattern)': $($result.Removed) removed."
                }
            }

            $aiAbsentPatterns = @($aiPatternResults | Where-Object { $_.Matches -eq 0 }).Count
            Write-Log -msg "AI AppX summary: $($aiInventory.Count) objects enumerated; $($aiCandidates.Count) unique matches; $aiRemoved removed; $aiFailed failed; $aiAbsentPatterns patterns not found."
        }
        # Modifying reg keys
        Write-Host "  - Tweaking registry..." -ForegroundColor DarkGray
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
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint" /v "DisableImageCreator" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint" /v "DisableGenerativeFill" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint" /v "DisableGenerativeErase" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint" /v "DisableRemoveBackground" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Disable AI in other apps
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\AppPrivacy" /v "LetAppsAccessSystemAIModels" /t REG_DWORD /d "2" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\AppPrivacy" /v "LetAppsAccessGenerativeAI" /t REG_DWORD /d "2" /f 2>&1 | Write-Log
            # Disable AI access
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\generativeAI" /v "Value" /t REG_SZ /d "Deny" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\systemAIModels" /v "Value" /t REG_SZ /d "Deny" /f 2>&1 | Write-Log
            # Disable AI in Edge
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "HubsSidebarEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "CopilotPageContext" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "CopilotCDPPageContext" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "EdgeHistoryAISearchEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "BuiltInAIAPIsEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "AIGenThemesEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "ShareBrowsingHistoryWithCopilotSearchAllowed" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            # Disable AI in Search
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "DisableClickToDo" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Disable WSAIFabricSvc directly in the offline SYSTEM hive using reg.exe only.
            # Check every stored control set, including LastKnownGood.
            $controlSetQuery = & reg.exe query "HKLM\zSYSTEM" 2>&1
            $controlSetQueryExitCode = $LASTEXITCODE
            $controlSetQuery | Write-Log

            if ($controlSetQueryExitCode -ne 0) {
                throw "Failed to enumerate control sets in the offline SYSTEM hive (reg.exe exit code $controlSetQueryExitCode)."
            }

            $offlineControlSetNames = @(
                foreach ($line in $controlSetQuery) {
                    if ([string]$line -match '^HKEY_LOCAL_MACHINE\\zSYSTEM\\(ControlSet[0-9]{3})$') {
                        $Matches[1]
                    }
                }
            )

            if ($offlineControlSetNames.Count -eq 0) {
                throw "No ControlSet### keys were found in the offline SYSTEM hive."
            }

            $wsaifabricControlSets = @(
                foreach ($controlSetName in $offlineControlSetNames) {
                    $servicesKey = "HKLM\zSYSTEM\$controlSetName\Services"
                    $servicesQuery = & reg.exe query $servicesKey /s /f "WSAIFabricSvc" /k /e 2>&1
                    $servicesQueryExitCode = $LASTEXITCODE
                    $servicesQuery | Write-Log

                    if ($servicesQueryExitCode -eq 0) {
                        foreach ($line in $servicesQuery) {
                            if ([string]$line -match '^HKEY_LOCAL_MACHINE\\zSYSTEM\\ControlSet[0-9]{3}\\Services\\WSAIFabricSvc$') {
                                $controlSetName
                                break
                            }
                        }
                    }
                    elseif ($servicesQueryExitCode -ne 1) {
                        throw "Failed to search services in $controlSetName (reg.exe exit code $servicesQueryExitCode)."
                    }
                }
            )

            if ($wsaifabricControlSets.Count -eq 0) {
                Write-Log -msg "WSAIFabricSvc was not present in the offline SYSTEM hive; no service change was needed."
            }
            else {
                foreach ($controlSetName in $wsaifabricControlSets) {
                    $serviceKey = "HKLM\zSYSTEM\$controlSetName\Services\WSAIFabricSvc"
                    $regOutput = & reg.exe add $serviceKey /v Start /t REG_DWORD /d 4 /f 2>&1
                    $regExitCode = $LASTEXITCODE
                    $regOutput | Write-Log

                    if ($regExitCode -ne 0) {
                        throw "Failed to disable WSAIFabricSvc in $controlSetName (reg.exe exit code $regExitCode)."
                    }

                    Write-Log -msg "Disabled WSAIFabricSvc in offline SYSTEM hive: $controlSetName"
                }
            }
            # Hide AI components from Settings
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v "SettingsPageVisibility" /t REG_SZ /d "hide:aicomponents" /f 2>&1 | Write-Log
            # Disable AI from Explorer
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\WindowsCopilot" /v "AllowCopilotRuntime" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "ShowCopilotButton" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband\AuxilliaryPins" /v "CopilotPWAPin" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband\AuxilliaryPins" /v "RecallPin" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            # Prevent Copilot PWA from auto-reinstalling
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\AutoInstalledPWAs" /v "CopilotPWAPreinstallCompleted" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Block Copilot background access
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications\Microsoft.Copilot_8wekyb3d8bbwe" /v "Disabled" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications\Microsoft.Copilot_8wekyb3d8bbwe" /v "DisabledByUser" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Remove Ask Copilot from right-click context menu
            reg add "HKLM\zNTUSER\SOFTWARE\Microsoft\Windows\CurrentVersion\Shell Extensions\Blocked" /v "{CB3B0003-8088-4EDE-8769-8B354AB2FF8C}" /t REG_SZ /d "Ask Copilot" /f 2>&1 | Write-Log
            # Prevent Copilot from auto-opening on large screens
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Notifications\Settings" /v "AutoOpenCopilotLargeScreens" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            # Prevent Copilot Appx from reinstalling via store policy
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Appx\RemoveDefaultMicrosoftStorePackages" /v "Enabled" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Appx\RemoveDefaultMicrosoftStorePackages\Microsoft.Copilot_8wekyb3d8bbwe" /v "RemovePackage" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Disable Copilot in Microsoft Office apps
            reg add "HKLM\zNTUSER\Software\Microsoft\Office\16.0\Word\Options" /v "EnableCopilot" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Office\16.0\Excel\Options" /v "EnableCopilot" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Office\16.0\OneNote\Options\Copilot" /v "CopilotEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\office\16.0\common\privacy" /v "controllerconnectedservicesenabled" /t REG_DWORD /d "2" /f 2>&1 | Write-Log
            # Disable Copilot and Recall system-wide
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsCopilot" /v "TurnOffWindowsCopilot" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "DisableAIDataAnalysis" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "AllowRecallEnablement" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "TurnOffSavingSnapshots" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "DisableSettingsAgent" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\Shell\Copilot" /v "IsCopilotAvailable" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\Shell\Copilot" /v "CopilotDisabledReason" /t REG_SZ /d "FeatureIsDisabled" /f 2>&1 | Write-Log
            # Disable Copilot and Recall for New Users
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsCopilot" /v "TurnOffWindowsCopilot" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "DisableAIDataAnalysis" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "AllowRecallEnablement" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "TurnOffSavingSnapshots" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "DisableSettingsAgent" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "DisableClickToDo" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\Shell\Copilot" /v "IsCopilotAvailable" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\Shell\Copilot" /v "CopilotDisabledReason" /t REG_SZ /d "FeatureIsDisabled" /f 2>&1 | Write-Log
            # Disable Recall on first logon
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce" /v "DisableRecall" /t REG_SZ /d "dism.exe /online /disable-feature /FeatureName:recall" /f 2>&1 | Write-Log
        }
        catch {
            Write-Log -msg "Error modifying registry: $_"
        }
        finally {
            # Always unload registry hives regardless of errors
            reg unload HKLM\zSOFTWARE 2>&1 | Write-Log
            reg unload HKLM\zSYSTEM 2>&1 | Write-Log
            reg unload HKLM\zNTUSER 2>&1 | Write-Log
        }
        Write-Host ("[OK] AI Components removed") -ForegroundColor Green
        Write-Log -msg "AI Components removal completed"
    } else {
        Write-Log -msg "AI Components removal skipped"
    }
}

# Registry Tweaks
Write-Host ("`n[INFO] Loading Registry...") -ForegroundColor Cyan
Write-Log -msg "Loading registry"
reg load HKLM\zCOMPONENTS "$installMountDir\Windows\System32\config\COMPONENTS" 2>&1 | Write-Log
reg load HKLM\zDEFAULT "$installMountDir\Windows\System32\config\default" 2>&1 | Write-Log
reg load HKLM\zNTUSER "$installMountDir\Users\Default\ntuser.dat" 2>&1 | Write-Log
reg load HKLM\zSOFTWARE "$installMountDir\Windows\System32\config\SOFTWARE" 2>&1 | Write-Log
reg load HKLM\zSYSTEM "$installMountDir\Windows\System32\config\SYSTEM" 2>&1 | Write-Log

Write-Host ("[OK] Registry loaded") -ForegroundColor Green

# Modify registry settings
# Keep status alignment independent from package inventory and profiles.
$statusColumn = 88
Write-Host ("`n[INFO] Performing Registry Tweaks...") -ForegroundColor Cyan
Write-Log -msg "Performing Registry Tweaks"

# Disable Sponsored Apps
Write-Host -NoNewline ("  Disabling Sponsored Apps".PadRight($statusColumn))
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
reg delete "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\Subscriptions" /f 2>&1 | Write-Log
reg delete "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SuggestedApps" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Disable Telemetry
Write-Host -NoNewline ("  Disabling Telemetry".PadRight($statusColumn))
Write-Log -msg "Disabling Telemetry"
# Diagnostic data off (0) is supported on Enterprise, Education, and Server editions only.
# Read EditionID from the offline SOFTWARE hive of the image currently being modified.
$telemetryLevel = 1
try {
    $editionId = (Get-ItemProperty -LiteralPath 'Registry::HKEY_LOCAL_MACHINE\zSOFTWARE\Microsoft\Windows NT\CurrentVersion' -Name 'EditionID' -ErrorAction Stop).EditionID
    if ([string]::IsNullOrWhiteSpace([string]$editionId)) {
        throw "EditionID is empty in the mounted Windows image."
    }

    if ([string]$editionId -match '^(Enterprise|Education|Server)') {
        $telemetryLevel = 0
    }

    Write-Log -msg "Mounted image EditionID: $editionId; AllowTelemetry: $telemetryLevel"
}
catch {
    # Use Required diagnostic data if the edition cannot be identified safely.
    $telemetryLevel = 1
    Write-Log -msg "Could not read mounted image EditionID; defaulting AllowTelemetry to 1. Error: $($_.Exception.Message)"
}
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\DataCollection" /v "AllowTelemetry" /t REG_DWORD /d "$telemetryLevel" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Personalization\Settings" /v "AcceptedPrivacyPolicy" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Privacy" /v "TailoredExperiencesWithDiagnosticDataEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy" /v "HasAccepted" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\InputPersonalization" /v "RestrictImplicitInkCollection" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\InputPersonalization" /v "RestrictImplicitTextCollection" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\InputPersonalization\TrainedDataStore" /v "HarvestContacts" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" /v "Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zSYSTEM\ControlSet001\Services\dmwappushservice" /v "Start" /t REG_DWORD /d "4" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\DataCollection" /v "DisableTelemetryOptInSettingsUx" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Disable Mouse Acceleration
Write-Host -NoNewline ("  Disabling Mouse Acceleration".PadRight($statusColumn))
Write-Log -msg "Disabling Mouse Acceleration"
reg add "HKLM\zNTUSER\Control Panel\Mouse" /v "MouseSpeed" /t REG_SZ /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Control Panel\Mouse" /v "MouseThreshold1" /t REG_SZ /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Control Panel\Mouse" /v "MouseThreshold2" /t REG_SZ /d "0" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Disable Meet Now icon
Write-Host -NoNewline ("  Disabling Meet".PadRight($statusColumn))
Write-Log -msg "Disabling Meet"
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v "HideSCAMeetNow" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v "AllowOnlineTips" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Limit advertising personalization and consumer suggestions
Write-Host -NoNewline ("  Disabling Ads and Stuffs".PadRight($statusColumn))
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
# Prevent the legacy Windows Mail app from running.
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Windows Mail" /v "PreventRun" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Disable automatic Windows Update when selected.
if ($DoDisableAutoUpdate) {
    Write-Host -NoNewline ("  Disabling automatic Windows Updates".PadRight($statusColumn))
    Write-Log -msg "Disabling automatic Windows Updates"
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" /v "NoAutoUpdate" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
    Write-Host "[DONE]" -ForegroundColor Green
}
else {
    Write-Log -msg "Automatic Windows Update policy was not modified"
}

# Prevent automatic Device Encryption when explicitly selected in the main menu.
if ($DoDisableDeviceEncryption) {
    Write-Host -NoNewline ("  Preventing automatic Device Encryption".PadRight($statusColumn))
    Write-Log -msg "Preventing automatic Device Encryption"
    reg add "HKLM\zSYSTEM\ControlSet001\Control\BitLocker" /v "PreventDeviceEncryption" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
    Write-Host "[DONE]" -ForegroundColor Green
}
else {
    Write-Log -msg "Automatic Device Encryption policy was not modified"
}

# Apply OneDrive sync restrictions; OneDrive itself is not uninstalled.
Write-Host -NoNewline ("  Restricting OneDrive sync and folder backup".PadRight($statusColumn))
Write-Log -msg "Applying OneDrive sync restrictions"
reg delete "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Run" /v "OneDriveSetup" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\OneDrive" /v "DisableLibrariesDefaultSaveToOneDrive" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\OneDrive" /v "DisableFileSyncNGSC" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\OneDrive" /v "KFMBlockOptIn" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Disable GameDVR capture and related recording services
Write-Host -NoNewline ("  Disabling GameDVR and Components".PadRight($statusColumn))
Write-Log -msg "Disabling GameDVR and Components"
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\GameDVR" /v "AppCaptureEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\System\GameConfigStore" /v "GameDVR_Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\GameDVR" /v "AllowGameDVR" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
reg add "HKLM\zSYSTEM\ControlSet001\Services\BcastDVRUserService" /v "Start" /t REG_DWORD /d 4 /f 2>&1 | Write-Log
reg add "HKLM\zSYSTEM\ControlSet001\Services\GameBarPresenceWriter" /v "Start" /t REG_DWORD /d 4 /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Set the default user's automatic Game Mode preference
Write-Host -NoNewline ("  Setting Game Mode preference".PadRight($statusColumn))
Write-Log -msg "Setting default Game Mode preference"
reg add "HKLM\zNTUSER\Software\Microsoft\GameBar" /v "AutoGameModeEnabled" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Configure OOBE account and network setup behavior
Write-Host -NoNewline ("  Tweaking OOBE Settings".PadRight($statusColumn))
Write-Log -msg "Tweaking OOBE Settings"
# Prevent the privacy settings experience from launching for new users on first sign-in.
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\OOBE" /v "DisablePrivacyExperience" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\OOBE" /v "BypassNRO" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\OOBE" /v "BypassNROGatherOptions" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Disable the Microsoft Store source in WinGet without disabling WinGet itself.
Write-Host -NoNewline ("  Disabling WinGet Microsoft Store source".PadRight($statusColumn))
Write-Log -msg "Disabling WinGet Microsoft Store source"
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\AppInstaller" /v "EnableMicrosoftStoreSource" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Autounattend.xml is only included in a full ISO build.
if ($BuildMode -eq "ISO") {
    if (Test-Path -LiteralPath $autounattendXmlPath -PathType Leaf) {
        Write-Host -NoNewline ("  Copying Autounattend.xml".PadRight($statusColumn))
        Write-Log -msg "Copying Autounattend.xml"
        Copy-Item -LiteralPath $autounattendXmlPath -Destination $destinationPath -Force -ErrorAction Stop
        Write-Host "[DONE]" -ForegroundColor Green
    }
    else {
        Write-Host -NoNewline ("  Autounattend.xml not found".PadRight($statusColumn))
        Write-Log -msg "Autounattend.xml not found at $autounattendXmlPath"
        Write-Host "[SKIPPED]" -ForegroundColor Yellow
    }
}
else {
    Write-Log -msg "Autounattend.xml copy skipped in WIM-only mode"
}

# Optionally set the default country/region on the Windows OOBE region-selection page.
# Oobe.xml expects a decimal GeoID; the Netherlands is GeoID 176 (0xB0).
if ($DoNetherlandsRegion) {
    Write-Host -NoNewline ("  Setting Netherlands as the default OOBE region".PadRight($statusColumn))
    Write-Log -msg "Setting Netherlands as the default OOBE region (GeoID 176)"

    $oobeInfoDirectory = Join-Path $installMountDir "Windows\System32\Oobe\Info"
    $oobeXmlPath = Join-Path $oobeInfoDirectory "Oobe.xml"
    try {
        New-Item -ItemType Directory -Path $oobeInfoDirectory -Force -ErrorAction Stop | Out-Null
        $oobeXml = @'
<?xml version="1.0" encoding="utf-8"?>
<FirstExperience>
    <oobe>
        <defaults>
            <location>176</location>
        </defaults>
    </oobe>
</FirstExperience>
'@
        Set-Content -LiteralPath $oobeXmlPath -Value $oobeXml -Encoding UTF8 -ErrorAction Stop
        Write-Log -msg "Created Oobe.xml with Netherlands default location at '$oobeXmlPath'."
        Write-Host "[DONE]" -ForegroundColor Green
    }
    catch {
        Write-Log -msg "Failed to create Netherlands Oobe.xml: $($_.Exception.Message)"
        throw
    }
}
else {
    Write-Log -msg "Default OOBE region was not changed"
}

# Hide the Windows Chat taskbar icon
Write-Host -NoNewline ("  Hiding the Windows Chat taskbar icon".PadRight($statusColumn))
Write-Log -msg "Hiding the Windows Chat taskbar icon"
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Windows Chat" /v "ChatIcon" /t REG_DWORD /d "3" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Scheduled tasks are left intact; do not edit the internal TaskCache database.

# boot.wim servicing is intentionally deferred until install.wim is fully committed and exported.
if (-not $DoTPMBypass) {
    Write-Log -msg "Windows Setup hardware-check bypass skipped"
}

# Bring back user folders
if ($buildNumber -ge 22000) {
    if ($DoUserFoldersEnable) {
        Write-Host ("`n[INFO] Restoring User Folders...") -ForegroundColor Cyan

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

        Write-Host ("[OK] User Folders Restored") -ForegroundColor Green
        Write-Log -msg "User folders restored successfully"
    } else {
        Write-Log -msg "User folders restoration cancelled"
    }
}

Write-Host ("`n[INFO] Unloading Registry...") -ForegroundColor Cyan
Write-Log -msg "Unloading registry"
reg unload HKLM\zCOMPONENTS 2>&1 | Write-Log
reg unload HKLM\zDEFAULT 2>&1 | Write-Log
reg unload HKLM\zNTUSER 2>&1 | Write-Log
reg unload HKLM\zSOFTWARE 2>&1 | Write-Log
reg unload HKLM\zSYSTEM 2>&1 | Write-Log
Write-Host ("[OK] Success") -ForegroundColor Green

# Integrate Intel RST/VMD Drivers into install.wim first.
# The same extracted source is retained for the later, separate boot.wim mount.
$driverTempPath = $null
$driverSourcePath = $null

if ($DoDriverIntegrate) {
    Write-Host "Preparing Intel RST/VMD Drivers..." -ForegroundColor Cyan
    if ($BuildMode -eq "ISO") {
        Write-Host "Drivers will be added to install.wim now and boot.wim after install.wim is released." -ForegroundColor DarkGray
        Write-Log -msg "Starting sequential Intel RST/VMD driver integration"
    }
    else {
        Write-Host "Drivers will be added to install.wim only." -ForegroundColor DarkGray
        Write-Log -msg "Starting Intel RST/VMD driver integration for WIM-only output"
    }

    $driverTempPath = Join-Path -Path $script:WorkRoot -ChildPath 'drivers'
    $driverZipPath = Join-Path -Path $driverTempPath -ChildPath 'drivers.zip'
    $driverExtractPath = Join-Path -Path $driverTempPath -ChildPath 'extracted'
    $DriverURL = "https://github.com/itsNileshHere/Windows-ISO-Debloater/archive/refs/heads/main.zip"

    try {
        Test-InternetConnection | Out-Null

        New-Item -ItemType Directory -Path $driverTempPath -Force -ErrorAction Stop | Out-Null
        New-Item -ItemType Directory -Path $driverExtractPath -Force -ErrorAction Stop | Out-Null

        Write-Host "Downloading drivers..." -ForegroundColor DarkGray
        $previousProgressPreference = $ProgressPreference
        try {
            $ProgressPreference = 'SilentlyContinue'
            Invoke-WebRequest -Uri $DriverURL -OutFile $driverZipPath -UseBasicParsing -ErrorAction Stop
        }
        finally {
            $ProgressPreference = $previousProgressPreference
        }

        if (-not (Test-Path -LiteralPath $driverZipPath -PathType Leaf)) {
            throw "Driver archive was not downloaded to '$driverZipPath'."
        }
        Write-Log -msg "Drivers downloaded to $driverZipPath"

        Write-Host "Extracting drivers..." -ForegroundColor DarkGray
        Expand-Archive -LiteralPath $driverZipPath -DestinationPath $driverExtractPath -Force -ErrorAction Stop
        Write-Log -msg "Drivers extracted to $driverExtractPath"

        $driverSourcePath = Join-Path $driverExtractPath "Windows-ISO-Debloater-main\Drivers"
        if (-not (Test-Path -LiteralPath $driverSourcePath -PathType Container)) {
            throw "Driver folder was not found at '$driverSourcePath'."
        }
        Write-Log -msg "Driver source path verified: $driverSourcePath"

        Write-Host "Adding drivers to install.wim..." -ForegroundColor DarkGray
        Add-WIDWindowsDriver -MountPath $installMountDir -DriverPath $driverSourcePath -DismPath $script:NativeDismPath -Recurse -ForceUnsigned -UseNativeDism:$DoUseDISM
        Write-Log -msg "Drivers added to install.wim"
    }
    catch {
        Write-Host "Driver preparation or install.wim integration failed: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -msg "Driver preparation or install.wim integration failed: $($_.Exception.Message)"

        try {
            Dismount-WIDImage -MountPath $installMountDir -Mode Discard -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
            Write-Log -msg "Discarded install.wim after driver integration failure"
        }
        catch {
            Write-Log -msg "Failed to discard install.wim after driver integration failure: $_"
        }

        try {
            Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null
        }
        catch {
            Write-Log -msg "Failed to dismount the source ISO after driver integration failure: $_"
        }

        try {
            Remove-TempFiles
        }
        catch {
            Write-Log -msg "Temporary files or mount directory were preserved after driver integration failure: $_"
        }

        Pause
        Exit 1
    }
}
else {
    Write-Log -msg "Driver integration skipped"
}

# Unmounting and cleaning up the image
Write-Host ("`n[INFO] Cleaning up image...") -ForegroundColor Cyan
Write-Log -msg "Cleaning up image"
Invoke-WIDComponentCleanup -MountPath $installMountDir -DismPath $script:NativeDismPath -StartComponentCleanup -ResetBase -UseNativeDism:$DoUseDISM

Write-Host ("`n[INFO] Unmounting and Exporting image...") -ForegroundColor Cyan
Write-Log -msg "Unmounting image"
try {
    Dismount-WIDImage -MountPath $installMountDir -Mode Save -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
    Write-Log -msg "Image unmounted successfully"
}
catch {
    Write-Host "`n`nFailed to Unmount the Image. Check Logs for more info." -ForegroundColor Red
    Write-Host "Close any File Explorer windows or processes accessing C:\WIDmnt before manual recovery."
    Write-Host "Run the following code in Powershell(as admin) to unmount the broken image: "
    Write-Host "Dismount-WindowsImage -Path $installMountDir -Discard" -ForegroundColor Yellow
    Write-Log -msg "Failed to unmount image: $_"
    try {
        Remove-TempFiles
    }
    catch {
        Write-Log -msg "Temporary workspace or mount directory was preserved after install.wim unmount failure: $_"
    }
    Pause
    Exit 1
}

Write-Log -msg "Exporting image"
$tempWimPath = "$destinationPath\sources\install_temp.wim"
$exportSuccess = $false

if ($DoESDConvert) {
    Write-Host ("`n[INFO] Compressing image to esd...") -ForegroundColor Cyan
    Write-Log -msg "Compressing image to esd"
    try {
        Export-WIDImage -SourceImagePath "$destinationPath\sources\install.wim" -SourceIndex $sourceIndex -DestinationImagePath $tempWimPath -CompressionType Recovery -DismPath $script:NativeDismPath -CheckIntegrity -UseNativeDism
        $exportSuccess = $true
        Write-Host ("[OK] Compression completed") -ForegroundColor Green
        Write-Log -msg "Compression completed"
    } catch {
        Write-Host "Compression failed with error: $_" -ForegroundColor Red
        Write-Log -msg "Compression failed with error: $_"
    }
}
else {
    Write-Host ("`n[INFO] Exporting image to wim...") -ForegroundColor Cyan
    Write-Log -msg "Exporting image to wim"
    try {
        Export-WIDImage -SourceImagePath "$destinationPath\sources\install.wim" -SourceIndex $sourceIndex -DestinationImagePath $tempWimPath -CompressionType Maximum -DismPath $script:NativeDismPath -CheckIntegrity -UseNativeDism:$DoUseDISM
        if (Test-Path $tempWimPath) {
            $exportSuccess = $true
            Write-Host ("[OK] Export completed successfully") -ForegroundColor Green
            Write-Log -msg "Export completed successfully"
        } else {
            Write-Host "Export failed - temp WIM not found" -ForegroundColor Red
            Write-Log -msg "Export failed - temp WIM not found"
        }
    } catch {
        Write-Host "Export failed with error: $_" -ForegroundColor Red
        Write-Log -msg "Export failed with error: $_"
    }
}

if ($exportSuccess) {
    Remove-Item -Path "$destinationPath\sources\install.wim" -Force
    Move-Item -Path $tempWimPath -Destination "$destinationPath\sources\install.wim" -Force

    if (-not (Test-Path "$destinationPath\sources\install.wim")) {
        Write-Host "Error: Unable to create the WIM file. Check logs for details." -ForegroundColor Red
        Write-Log -msg "Final install.wim missing"
        Remove-TempFiles
        Pause
        Exit
    } else {
        Write-Log -msg "WIM file successfully replaced"
    }
} else {
    Write-Host "Error: Unable to export modified WIM file. Check logs for details." -ForegroundColor Red
    Write-Log -msg "WIM export failed, original WIM file preserved"
    Remove-TempFiles
    Pause
    Exit
}

# Validate the exported install.wim before allowing any later servicing or ISO creation.
try {
    $wimPath = @(Test-WIDImage -ImagePath (Join-Path $destinationPath 'sources\install.wim'))
    Write-Host ("[OK] WIM file validation successful: $($wimPath.Count) images found") -ForegroundColor Green
    Write-Log -msg "WIM validation passed: $($wimPath.Count) image(s) found"

    # Preserve the existing post-export filesystem sync and settling delay.
    [System.IO.File]::OpenWrite((Join-Path $destinationPath 'sources\install.wim')).Close()
    Start-Sleep -Seconds 3
}
catch {
    Write-Host "Error: WIM file validation failed - $($_.Exception.Message)" -ForegroundColor Red
    Write-Log -msg "WIM validation failed; aborting before boot.wim servicing and ISO creation: $($_.Exception.Message)"

    try {
        Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null
    }
    catch {
        Write-Log -msg "Failed to dismount the source ISO after WIM validation failure: $_"
    }

    try {
        Remove-TempFiles
    }
    catch {
        Write-Log -msg "Temporary workspace or mount directory was preserved after WIM validation failure: $_"
    }

    Pause
    Exit 1
}

if ($BuildMode -eq "WIMOnly") {
    $workspaceWimPath = Join-Path -Path $destinationPath -ChildPath 'sources\install.wim'
    $finalWimPath = $workspaceWimPath
    $script:PreserveWimPath = $workspaceWimPath
    $wimMoveFailed = $false

    if (-not [string]::IsNullOrWhiteSpace($WimOutputPath)) {
        try {
            # An explicit output path is an instruction to move without further prompts.
            # Replace an existing destination atomically only after the copied WIM validates.
            $resolvedWimOutputPath = Resolve-OutputWIMPath -Path $WimOutputPath
            $finalWimPath = Move-WIMOutputFile -SourcePath $workspaceWimPath -DestinationPath $resolvedWimOutputPath -AllowOverwrite

            if ($finalWimPath -ine [System.IO.Path]::GetFullPath($workspaceWimPath)) {
                $script:PreserveWimPath = $null
            }
            Write-Host "Validated install.wim moved to: $finalWimPath" -ForegroundColor Green
        }
        catch {
            $wimMoveFailed = $true
            Write-Host "Failed to move install.wim: $($_.Exception.Message)" -ForegroundColor Red
            Write-Log -msg "WIM output move failed; original WIM retained at '$workspaceWimPath': $($_.Exception.Message)"
        }
    }
    elseif (-not $noPrompt) {
        Write-Host ([Environment]::NewLine + "install.wim has been successfully created. What would you like to do?") -ForegroundColor Cyan
        Write-Host "  1. Keep the file in its current location."
        Write-Host "  2. Move the file to another location."

        $moveWim = $false
        while ($true) {
            $wimAction = (Read-Host "Choose 1 or 2 (default: 1)").Trim()
            if ([string]::IsNullOrWhiteSpace($wimAction) -or $wimAction -eq "1") {
                break
            }
            if ($wimAction -eq "2") {
                $moveWim = $true
                break
            }
            Write-Warning "Invalid input. Enter 1 to keep the file or 2 to move it."
        }

        if ($moveWim) {
            $selectedWimOutputPath = Select-OutputWIMFile -CurrentWimPath $workspaceWimPath
            if (-not [string]::IsNullOrWhiteSpace($selectedWimOutputPath)) {
                try {
                    $resolvedWimOutputPath = Resolve-OutputWIMPath -Path $selectedWimOutputPath
                    $finalWimPath = Move-WIMOutputFile -SourcePath $workspaceWimPath -DestinationPath $resolvedWimOutputPath -AllowOverwrite
                    if ($finalWimPath -ine [System.IO.Path]::GetFullPath($workspaceWimPath)) {
                        $script:PreserveWimPath = $null
                    }
                    Write-Host "Validated install.wim moved to: $finalWimPath" -ForegroundColor Green
                }
                catch {
                    $wimMoveFailed = $true
                    Write-Host "Failed to move install.wim: $($_.Exception.Message)" -ForegroundColor Red
                    Write-Log -msg "WIM output move failed; original WIM retained at '$workspaceWimPath': $($_.Exception.Message)"
                }
            }
            else {
                Write-Host "Move cancelled. The WIM will remain in its current location." -ForegroundColor Yellow
                Write-Log -msg "WIM output dialog was cancelled; retaining '$workspaceWimPath'"
            }
        }
        else {
            Write-Log -msg "User chose to keep install.wim at '$workspaceWimPath'"
        }
    }
    else {
        Write-Log -msg "NoPrompt is active and WimOutputPath was not supplied; retaining '$workspaceWimPath'"
    }

    if ($script:PreserveWimPath) {
        Write-Log -msg "Retaining WIM as the only persistent item in the temporary workspace: $script:PreserveWimPath"
    }

    Write-Log -msg "Cleaning up WIM-only build resources"
    try {
        Remove-TempFiles
    }
    catch {
        Write-Log -msg "WIM-only cleanup failed: $($_.Exception.Message)"
    }

    if ($wimMoveFailed) {
        Write-Host "WIM-only build finished with an output move error. The original install.wim remains available at: $workspaceWimPath" -ForegroundColor Yellow
        Pause
        Exit 1
    }

    Write-Host ([Environment]::NewLine + "WIM-only build completed successfully.") -ForegroundColor Green
    Write-Host "install.wim: $finalWimPath" -ForegroundColor Cyan
    Write-Log -msg "WIM-only build completed successfully: $finalWimPath"
    Write-Host
    Pause
    Exit 0
}

# Service boot.wim only after install.wim has been fully committed,
# exported, and validated. TPM bypass and driver injection share one mount.
$bootServicingRequested = ($BuildMode -eq "ISO" -and ($DoTPMBypass -or $DoDriverIntegrate))

if ($bootServicingRequested) {
    Write-Host "Servicing boot.wim..." -ForegroundColor Cyan
    Write-Log -msg "Starting boot.wim servicing after install.wim was released"

    $bootWimPath = Join-Path $destinationPath "sources\boot.wim"
    $bootMountDir = $script:ImageMountRoot
    $bootImageMounted = $false
    $systemHiveLoaded = $false
    $bootServiceFailure = $null
    $bootUnmountFailure = $null

    $labConfigValues = @(
        "BypassTPMCheck",
        "BypassSecureBootCheck",
        "BypassStorageCheck",
        "BypassCPUCheck",
        "BypassRAMCheck"
    )

    try {
        if (-not (Test-Path -LiteralPath $bootMountDir -PathType Container)) {
            throw "The dedicated boot.wim mount directory is missing: '$bootMountDir'."
        }

        Mount-WIDImage -ImagePath $bootWimPath -Index 2 -MountPath $bootMountDir -DismPath $script:NativeDismPath -Optimize $DoOptimizeMount -UseNativeDism:$DoUseDISM
        $bootImageMounted = $true

        if ($DoTPMBypass) {
            Write-Host "Applying Windows Setup hardware-check bypass..." -ForegroundColor DarkGray
            $regOutput = & reg.exe load HKLM\xSYSTEM "$bootMountDir\Windows\System32\config\SYSTEM" 2>&1
            $regExitCode = $LASTEXITCODE
            $regOutput | Write-Log
            if ($regExitCode -ne 0) {
                throw "Failed to load the boot.wim SYSTEM registry hive (exit code $regExitCode)."
            }
            $systemHiveLoaded = $true

            foreach ($valueName in $labConfigValues) {
                $regOutput = & reg.exe add "HKLM\xSYSTEM\Setup\LabConfig" /v $valueName /t REG_DWORD /d 1 /f 2>&1
                $regExitCode = $LASTEXITCODE
                $regOutput | Write-Log
                if ($regExitCode -ne 0) {
                    throw "Failed to set LabConfig value '$valueName' (exit code $regExitCode)."
                }
            }

            Write-Log -msg "Windows Setup hardware-check bypass values applied to boot.wim"
        }

        if ($DoDriverIntegrate) {
            if ([string]::IsNullOrWhiteSpace($driverSourcePath) -or -not (Test-Path -LiteralPath $driverSourcePath -PathType Container)) {
                throw "The extracted driver source is unavailable: '$driverSourcePath'."
            }

            Write-Host "Adding drivers to boot.wim..." -ForegroundColor DarkGray
            Add-WIDWindowsDriver -MountPath $bootMountDir -DriverPath $driverSourcePath -DismPath $script:NativeDismPath -Recurse -ForceUnsigned -UseNativeDism:$DoUseDISM
            Write-Log -msg "Drivers added to boot.wim"
        }
    }
    catch {
        $bootServiceFailure = $_
        Write-Log -msg "boot.wim servicing failed: $($_.Exception.Message)"
    }
    finally {
        if ($systemHiveLoaded) {
            $regOutput = & reg.exe unload HKLM\xSYSTEM 2>&1
            $regExitCode = $LASTEXITCODE
            $regOutput | Write-Log

            if ($regExitCode -ne 0) {
                $hiveFailure = "Failed to unload boot.wim SYSTEM registry hive (exit code $regExitCode)."
                Write-Log -msg $hiveFailure
                if (-not $bootServiceFailure) {
                    $bootServiceFailure = $hiveFailure
                }
            }
            else {
                $systemHiveLoaded = $false
            }
        }

        if ($bootImageMounted) {
            try {
                if ($bootServiceFailure) {
                    Dismount-WIDImage -MountPath $bootMountDir -Mode Discard -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
                    Write-Log -msg "Discarded boot.wim after servicing failure"
                }
                else {
                    Dismount-WIDImage -MountPath $bootMountDir -Mode Save -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
                    Write-Log -msg "boot.wim changes committed successfully"
                }

                $bootImageMounted = $false
            }
            catch {
                $unmountFailure = $_
                if (-not $bootServiceFailure) {
                    $bootServiceFailure = $unmountFailure
                }
                Write-Log -msg "Failed to release boot.wim mount: $($_.Exception.Message)"

                try {
                    Dismount-WIDImage -MountPath $bootMountDir -Mode Discard -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
                    $bootImageMounted = $false
                    Write-Log -msg "Discard fallback released boot.wim mount"
                }
                catch {
                    $bootUnmountFailure = $_
                    Write-Log -msg "Discard fallback failed; boot.wim mount remains registered: $($_.Exception.Message)"
                }
            }
        }
    }

    if ($driverTempPath -and (Test-Path -LiteralPath $driverTempPath)) {
        Remove-Item -LiteralPath $driverTempPath -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
    }

    if ($bootServiceFailure -or $bootImageMounted) {
        Write-Host "boot.wim servicing failed. ISO creation has been aborted." -ForegroundColor Red
        Write-Log -msg "Aborting ISO creation after boot.wim servicing failure. Mount still registered: $bootImageMounted"

        try {
            Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null
        }
        catch {
            Write-Log -msg "Failed to dismount the source ISO after boot.wim servicing failure: $_"
        }

        if ($bootImageMounted) {
            Write-Log -msg "Preserving '$bootMountDir' because DISM may still have a boot.wim mount registered. Manual recovery is required."
        }
        else {
            try {
                Remove-TempFiles
            }
            catch {
                Write-Log -msg "Temporary files or mount directory were preserved after boot.wim servicing failure: $_"
            }
        }

        Pause
        Exit 1
    }

    Write-Host "boot.wim servicing completed" -ForegroundColor Green
    Write-Log -msg "boot.wim servicing completed successfully"
}
else {
    Write-Log -msg "boot.wim servicing skipped"
}

Write-Log -msg "Checking required files"
if ($outputISO) {
    $requestedISOPath = $outputISO
} else {
    $requestedISOPath = Select-OutputISOFile
    if ([string]::IsNullOrWhiteSpace($requestedISOPath)) {
        Write-Host ([Environment]::NewLine + "No output location selected. Exiting...") -ForegroundColor Yellow
        Write-Log -msg "Output ISO selection cancelled"
        Remove-TempFiles
        Pause
        Exit 1
    }
}

try {
    $ISOFile = Resolve-OutputISOPath -Path $requestedISOPath
} catch {
    Write-Host ([Environment]::NewLine + "Invalid output ISO path: $($_.Exception.Message)") -ForegroundColor Red
    Write-Log -msg "Invalid output ISO path: $($_.Exception.Message)"
    Remove-TempFiles
    Pause
    Exit 1
}

$selectedEditionName = ""
if ($selectedImage) {
    $selectedEditionName = [string]$selectedImage.ImageName
}

if ([string]::IsNullOrWhiteSpace($selectedEditionName)) {
    Write-Host "`nError: Unable to determine the selected Windows edition for the ISO volume label." -ForegroundColor Red
    Write-Log -msg "ISO creation aborted: selected Windows edition name is unavailable"
    Remove-TempFiles
    Pause
    Exit 1
}

# Use the selected Windows edition as the ISO volume label, normalized for OSCDIMG.
$isoVolumeLabel = [regex]::Replace($selectedEditionName.Trim(), '[^\p{L}\p{N} _-]+', '-')
$isoVolumeLabel = [regex]::Replace($isoVolumeLabel, '\s+', ' ')
$trimVolumeLabelCharacters = [char[]]@(' ', '-')
$isoVolumeLabel = $isoVolumeLabel.Trim($trimVolumeLabelCharacters)

if ($isoVolumeLabel.Length -gt 32) {
    $isoVolumeLabel = $isoVolumeLabel.Substring(0, 32).TrimEnd($trimVolumeLabelCharacters)
}

if ([string]::IsNullOrWhiteSpace($isoVolumeLabel)) {
    Write-Host "`nError: The selected Windows edition cannot be used as an ISO volume label." -ForegroundColor Red
    Write-Log -msg "ISO creation aborted: normalized ISO volume label is empty"
    Remove-TempFiles
    Pause
    Exit 1
}

Write-Log -msg "Selected Windows edition for ISO volume label: $selectedEditionName"
Write-Log -msg "ISO volume label (maximum 32 characters): $isoVolumeLabel"
Write-Log -msg "ISO output path set to: $ISOFile"

if ($DoUseOscdimg) {
    if (-not (Test-Path -Path $Oscdimg)) {
        $missingOscdimgPath = $Oscdimg
        $Oscdimg = $OscdimgDownloadPath
        $OscdimgPath = Split-Path -Path $OscdimgDownloadPath -Parent

        Write-Log -msg "Oscdimg.exe not found at '$missingOscdimgPath'; workspace download fallback will be used."
        Write-Host "`nOscdimg.exe not found at '$missingOscdimgPath'." -ForegroundColor Red
        Write-Host "`nTrying to Download oscdimg.exe..." -ForegroundColor Cyan

        Test-InternetConnection | Out-Null

        # Downloading Oscdimg.exe
        # Courtesy: https://github.com/p0w3rsh3ll/ADK
        $ADKfolder = Join-Path -Path $script:WorkRoot -ChildPath 'ADKDownload'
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
                Write-Host "Oscdimg.exe downloaded successfully" -ForegroundColor Green
                Write-Log -msg "Oscdimg.exe successfully placed in: $OscdimgPath"
            }
            else {
                Write-Log -msg "Error: Extracted file not found!"
            }
        }
        else {
            Write-Host "Error: Failed to download Oscdimg.exe" -ForegroundColor Red
            Write-Log -msg "Failed to resolve ADK download link. HTTP Status: $($RedirectResponse.StatusCode)"
            Remove-TempFiles
            Pause
            Exit
        }
    }

    # Generate ISO
    Write-Host ("`n[INFO] Generating ISO...") -ForegroundColor Cyan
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
            "`"-l$isoVolumeLabel`"",   # Set volume label from the selected Windows edition
            "`"$destinationPath`"",
            "`"$ISOFile`""
        )

        Write-Log -msg "OSCDIMG command: $Oscdimg $($oscdimgArgs -join ' ')"
        $oscdimgProcess = Start-Process -FilePath "$Oscdimg" -ArgumentList $oscdimgArgs -PassThru -Wait -NoNewWindow

        if ($oscdimgProcess.ExitCode -eq 0) {
            Write-Host ("[OK] ISO creation successful") -ForegroundColor Green
            Write-Log -msg "ISO successfully created with exit code 0"
        } else {
            Write-Warning "ISO creation finished with errors"
            Write-Log -msg "OSCDIMG exited with code: $($oscdimgProcess.ExitCode)"
        }
    }
    catch {
        Write-Log -msg "Failed to generate ISO with exit code: $_"
    }
}
else {
    Write-Host "`n[INFO] Preparing ISO creation..." -ForegroundColor Cyan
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

    $comObjects = @()
    $isoCreationSucceeded = $false

    try {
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
            VolumeName = $isoVolumeLabel
        }
        $comObjects += $FSImage

        Write-Log -msg "Creating ISO structure"
        $FSImage.Root.AddTree($destinationPath, $false)
        $FSImage.BootImageOptions = $bootOptions

        Write-Host "[INFO] Generating ISO..." -ForegroundColor Cyan
        Write-Log -msg "Generating ISO using ISOWriter"
        $resultImage = $FSImage.CreateResultImage()
        $comObjects += $resultImage

        $writerSucceeded = [ISOWriter]::Create($ISOFile, [ref]$resultImage.ImageStream, $resultImage.BlockSize, $resultImage.TotalBlocks)
        if (-not $writerSucceeded) {
            throw "The ISO writer did not report success."
        }

        if (-not (Test-Path -LiteralPath $ISOFile -PathType Leaf)) {
            throw "The ISO writer did not create the expected output file: $ISOFile"
        }

        $expectedLength = [long]$resultImage.BlockSize * [long]$resultImage.TotalBlocks
        $actualLength = (Get-Item -LiteralPath $ISOFile -ErrorAction Stop).Length
        if ($actualLength -ne $expectedLength) {
            throw "The created ISO has an unexpected size. Expected $expectedLength bytes; found $actualLength bytes."
        }

        $isoCreationSucceeded = $true
        Write-Log -msg "ISO successfully created at: $ISOFile ($actualLength bytes)"
    }
    catch {
        Write-Host "ISO creation failed: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -msg "ISO creation failed: $($_.Exception.Message)"
    }
    finally {
        foreach ($obj in $comObjects) {
            if ($obj) {
                while ([Runtime.InteropServices.Marshal]::ReleaseComObject($obj) -gt 0) { }
            }
        }
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()

        if ($isoCreationSucceeded) {
            Write-Host "[OK] ISO creation successful" -ForegroundColor Green
        }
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
            Write-Host "`nError: Created ISO is missing critical files" -ForegroundColor Red
            Write-Log -msg "ISO verification failed - missing files: $($missingFiles -join ', ')"
        }
        else {
            Write-Host "`nScript Completed. Can find the ISO at `"$ISOFile`"" -ForegroundColor Green
            Write-Log -msg "ISO verification successful"
        }
    }
    catch {
        Write-Warning "`nUnable to verify ISO integrity"
        Write-Log -msg "Failed to verify ISO: $_"
    }
} else {
    Write-Host "`nError: ISO file wasn't created" -ForegroundColor Red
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
) {
            $BuildMode = "WIMOnly"
            break
        }
        Write-Warning "Invalid input. Enter 'y' for WIM-only or 'n' for a full ISO (default: n)."
    }
}

if ($BuildMode -eq "ISO" -and -not [string]::IsNullOrWhiteSpace($WimOutputPath)) {
    Write-Error "-WimOutputPath can only be used with -BuildMode WIMOnly."
    Exit 1
}

$PSDefaultParameterValues['Out-File:Encoding'] = 'utf8'
$PSDefaultParameterValues['*:Encoding'] = 'utf8'
$scriptDirectory = "$PSScriptRoot"
if ([string]::IsNullOrWhiteSpace($scriptDirectory)) { $scriptDirectory = (Get-Location).Path }

# Temporary workspace and logs
$script:WIDRoot = Join-Path -Path $env:TEMP -ChildPath 'WID'
$script:WorkRoot = Join-Path -Path $script:WIDRoot -ChildPath 'Work'
$script:ImageMountRoot = 'C:\WIDmnt'
$script:LogRoot = Join-Path -Path $script:WIDRoot -ChildPath 'Logs'

New-Item -ItemType Directory -Path $script:LogRoot -Force -ErrorAction Stop |
    Out-Null

$runId = "$(Get-Date -Format 'yyyyMMdd_HHmmss')_$([guid]::NewGuid().ToString('N'))"
$logFilePath = Join-Path -Path $script:LogRoot -ChildPath "script_log_$runId.txt"
$transcript = Join-Path -Path $script:LogRoot -ChildPath "transcript_$runId.txt"

Start-Transcript $transcript -Append -ErrorAction SilentlyContinue 2>&1 | Out-Null

# Get system information
$osInfo = Get-WmiObject -Class Win32_OperatingSystem
$logEntry = @"
$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') - Script started
- Launched As: $((Get-CimInstance Win32_Process -Filter "ProcessId = $PID").CommandLine)
- Build Mode: $BuildMode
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
            $lines = @($content -split '\n' | Where-Object { $_.Trim() })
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


# Resolve Windows ADK tools through dedicated modules.
$script:dismResolverModule = Join-Path -Path $PSScriptRoot -ChildPath 'Modules\DismResolver\DismResolver.psm1'
$script:oscdimgResolverModule = Join-Path -Path $PSScriptRoot -ChildPath 'Modules\OscdimgResolver\OscdimgResolver.psm1'
$script:imageServicingModule = Join-Path -Path $PSScriptRoot -ChildPath 'Modules\ImageServicing\ImageServicing.psm1'

$requiredModules = @($script:dismResolverModule, $script:imageServicingModule)
if ($BuildMode -eq "ISO") {
    $requiredModules += $script:oscdimgResolverModule
}

foreach ($modulePath in $requiredModules) {
    if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) {
        throw "Required module was not found: '$modulePath'."
    }
}

Import-Module -Name $script:dismResolverModule -Force -ErrorAction Stop
if ($BuildMode -eq "ISO") {
    Import-Module -Name $script:oscdimgResolverModule -Force -ErrorAction Stop
}
Import-Module -Name $script:imageServicingModule -Force -ErrorAction Stop

# Resolve the preferred native DISM executable once, before any DISM calls.
$script:DismSelection = Resolve-PreferredDismPath
$script:NativeDismPath = $script:DismSelection.Path

Write-Host ("Selected native DISM: {0} ({1}, {2})" -f $script:NativeDismPath, $script:DismSelection.Version, $script:DismSelection.Source) -ForegroundColor Cyan
Write-Log -msg ("Selected native DISM: {0} | Version: {1} | Source: {2}" -f $script:NativeDismPath, $script:DismSelection.Version, $script:DismSelection.Source)
Write-Log -msg ("Inbox DISM: {0} | Version: {1}" -f $script:DismSelection.SystemPath, $script:DismSelection.SystemVersion)
foreach ($candidate in $script:DismSelection.AdkCandidates) {
    Write-Log -msg ("Detected ADK DISM: {0} | Version: {1} | Architecture: {2}" -f $candidate.Path, $candidate.Version, $candidate.Architecture)
}

function Initialize-WorkDirectory {
    [CmdletBinding()]
    param()

    Write-Host "Checking DISM mount state..." -ForegroundColor Cyan
    Write-Log -msg "Checking DISM mount state"

        Assert-WIDMountState -DismPath $script:NativeDismPath -NoRegisteredMounts | Out-Null
    Write-Log -msg "DISM mount state verified: no registered image mounts"

    # Never reuse or delete a pre-existing C:\WIDmnt directory. Its contents
    # may belong to a stale or unrelated servicing operation.
    if (Test-Path -LiteralPath $script:ImageMountRoot) {
        $mountRootItem = Get-Item -LiteralPath $script:ImageMountRoot -Force -ErrorAction Stop
        if ($mountRootItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            throw "'$script:ImageMountRoot' is a reparse point. Manual inspection is required."
        }
        throw "'$script:ImageMountRoot' already exists. Inspect it and remove it manually before running this script."
    }

    $workRoot = [System.IO.Path]::GetFullPath($script:WorkRoot).TrimEnd('\')

    if (Test-Path -LiteralPath $workRoot) {
        Write-Host "Existing WID temporary workspace found." -ForegroundColor Yellow
        Write-Log -msg "Existing temporary workspace found: $workRoot"

        $workspaceItem = Get-Item -LiteralPath $workRoot -Force -ErrorAction Stop
        if ($workspaceItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            throw "WID temporary workspace is a reparse point. Refusing to modify it."
        }

        Write-Host "Removing previous temporary files..." -ForegroundColor Yellow
        Remove-Item -LiteralPath $workRoot -Recurse -Force -ErrorAction Stop
        Write-Log -msg "Previous temporary workspace removed"
    }

    New-Item -ItemType Directory -Path $workRoot -ErrorAction Stop | Out-Null
    New-Item -ItemType Directory -Path $script:ImageMountRoot -ErrorAction Stop | Out-Null

    Write-Host "Temporary workspace initialized: $workRoot" -ForegroundColor Green
    Write-Host "Physical image mount directory initialized: $script:ImageMountRoot" -ForegroundColor Green
    Write-Log -msg "Temporary workspace initialized: $workRoot"
    Write-Log -msg "Physical image mount directory initialized: $script:ImageMountRoot"
}


# Confirmation Function
function Get-Confirmation {
    param([string]$Question, [bool]$DefaultValue = $true, [string]$Description = "")
    $defaultText = if ($DefaultValue) { "Y" } else { "N" }
    $optionsText = if ($DefaultValue) { "Y/n" } else { "y/N" }
    do {
        Write-Host "$Question" -ForegroundColor Cyan -NoNewline
        if ($Description) { Write-Host " - $Description" -ForegroundColor DarkGray -NoNewline }
        Write-Host " ($optionsText): " -ForegroundColor White -NoNewline
        $answer = Read-Host
        if ([string]::IsNullOrWhiteSpace($answer)) {
            Write-Host "Using default: $defaultText" -ForegroundColor Yellow
            return $DefaultValue
        }
        $answer = $answer.ToUpper()
        if ($answer -eq 'Y') { return $true }
        if ($answer -eq 'N') { return $false }
        Write-Warning "Invalid input. Enter 'Y' for Yes, 'N' for No, or Enter for default ($defaultText)."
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
    Remove-WIDMountDirectory -MountPath $script:ImageMountRoot -DismPath $script:NativeDismPath

    if (Test-Path -LiteralPath $script:WorkRoot) {
        if ($script:PreserveWimPath -and (Test-Path -LiteralPath $script:PreserveWimPath -PathType Leaf)) {
            $preservePath = [System.IO.Path]::GetFullPath($script:PreserveWimPath)
            $stagingRoot = [System.IO.Path]::GetFullPath((Join-Path -Path $script:WorkRoot -ChildPath 'winlite'))
            $sourcesRoot = [System.IO.Path]::GetFullPath((Join-Path -Path $stagingRoot -ChildPath 'sources'))
            $expectedWimPath = [System.IO.Path]::GetFullPath((Join-Path -Path $sourcesRoot -ChildPath 'install.wim'))

            if ($preservePath -ine $expectedWimPath) {
                throw "Refusing to preserve a WIM outside the expected WIM-only workspace: '$preservePath'."
            }

            foreach ($item in @(Get-ChildItem -LiteralPath $script:WorkRoot -Force -ErrorAction Stop)) {
                if ($item.FullName -ine $stagingRoot) {
                    Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop
                }
            }
            foreach ($item in @(Get-ChildItem -LiteralPath $stagingRoot -Force -ErrorAction Stop)) {
                if ($item.FullName -ine $sourcesRoot) {
                    Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop
                }
            }
            foreach ($item in @(Get-ChildItem -LiteralPath $sourcesRoot -Force -ErrorAction Stop)) {
                if ($item.FullName -ine $preservePath) {
                    Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop
                }
            }

            Write-Log -msg "Temporary workspace cleaned; validated WIM retained at: $preservePath"
        }
        else {
            Remove-Item -LiteralPath $script:WorkRoot -Recurse -Force -ErrorAction Stop
            Write-Log -msg "Temporary workspace removed: $script:WorkRoot"
        }
    }

    Stop-Transcript 2>&1 | Write-Log
    $content = Get-Content $transcript | Where-Object { $_ -notmatch "^(Windows PowerShell transcript|Start time:|Username:|RunAs User:|Configuration|Host Application:|Process ID:|PS[A-Z]|BuildVersion:|CLRVersion:|WSManStackVersion:|SerializationVersion:|Transcript started|PS C:\\|^\*{10,}|End time:)" -and $_.Trim() }
    Add-Content $logFilePath -Value ("\n" + "="*50 + "\nTerminal Snapshot - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" + "\n" + "="*50 + "\n" + ($content -join "\n"))
    Remove-Item $transcript -Force -ErrorAction SilentlyContinue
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
        Write-Host "Internet connection not available, Trying in $retryDelay seconds..."
        Start-Sleep -Seconds $retryDelay
    }
    Write-Host "`nInternet connection not available after $maxAttempts attempts." -ForegroundColor Red
    Write-Host "A working internet connection is required to download optional build resources."
    Write-Host "Check your connection and try again."

    while ($true) {
        $internetChoice = Read-Host -Prompt "`nPress 't' to try again or 'q' to quit"
        switch ($internetChoice.ToLower()) {
            't' { return Test-InternetConnection @PSBoundParameters }
            'q' {
                Remove-TempFiles
                Exit
            }
            default { Write-Host "Invalid input. Enter 't' or 'q'." }
        }
    }
}

# Image Info Function
function Get-WimDetails {
    param ( [Parameter(Mandatory = $true)][string]$MountPath )
    try {
        $imageDetails = Get-WIDImageDetails -MountPath $MountPath -DismPath $script:NativeDismPath
        Write-Log -msg "Retrieved offline image details for '$MountPath': Build $($imageDetails.BuildNumber), language $($imageDetails.Language)"
        return $imageDetails
    }
    catch {
        Write-Host "Failed to get WIM info: $($_.Exception.Message)" -ForegroundColor Red
        return $null
    }
}

# Get Image Index Function
function Get-ImageIndex {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$ImagePath
    )

    try {
        # Use structured objects instead of parsing localized native DISM output.
        # This avoids host-dependent code-page decoding differences in Windows PowerShell and pwsh.
        $imageInfo = @(Get-WIDImageInfo -ImagePath $ImagePath)

        if ($imageInfo.Count -eq 0) {
            throw "No images were found in: $ImagePath"
        }

        $images = @(
            foreach ($image in $imageInfo) {
                if ($null -eq $image.ImageIndex -or [string]::IsNullOrWhiteSpace([string]$image.ImageName)) {
                    throw "ImageServicing returned incomplete image metadata for: $ImagePath"
                }

                [PSCustomObject]@{
                    Index = [int]$image.ImageIndex
                    ImageName = [string]$image.ImageName
                }
            }
        )

        Write-Log -msg "Retrieved $($images.Count) image(s) from '$ImagePath' through ImageServicing"
        return $images
    }
    catch {
        Write-Log -msg "Failed to get image information through ImageServicing: $($_.Exception.Message)"
        return $null
    }
}

# Resolve the requested image edition or validate the interactively entered index.
function Resolve-ImageIndex {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]]$Images,

        [string]$Edition,

        [Parameter(Mandatory = $true)]
        [string]$Prompt
    )

    $availableImages = ($Images | ForEach-Object { "$($_.Index). $($_.ImageName)" }) -join "; "

    if (-not [string]::IsNullOrWhiteSpace($Edition)) {
        $matchedImages = @($Images | Where-Object { $_.ImageName -ieq $Edition })
        if ($matchedImages.Count -eq 1) {
            return [int]$matchedImages[0].Index
        }

        $reason = if ($matchedImages.Count -eq 0) { "was not found" } else { "matches multiple images" }
        throw "Requested Windows edition '$Edition' $reason. Available images: $availableImages"
    }

    $availableIndexes = ($Images | ForEach-Object { [string]$_.Index }) -join ", "
    while ($true) {
        $indexInput = Read-Host -Prompt $Prompt
        $parsedIndex = 0

        if ([int]::TryParse([string]$indexInput, [ref]$parsedIndex)) {
            $matchedImages = @($Images | Where-Object { [int]$_.Index -eq $parsedIndex })
            if ($matchedImages.Count -eq 1) {
                return [int]$matchedImages[0].Index
            }
        }

        Write-Warning "Invalid image index. Available indices: $availableIndexes"
    }
}

if ($BuildMode -eq "ISO") {
    # Resolve Oscdimg from installed Windows ADK; retain the workspace copy/download as fallback.
    $script:OscdimgSelection = Resolve-PreferredOscdimgPath
    $OscdimgDownloadPath = Join-Path -Path $script:WorkRoot -ChildPath 'Tools\oscdimg.exe'
    $Oscdimg = $OscdimgDownloadPath
    
    if ($script:OscdimgSelection) {
        $Oscdimg = $script:OscdimgSelection.Path
        Write-Host ("Selected OSCDIMG: {0} ({1})" -f $Oscdimg, $script:OscdimgSelection.Source) -ForegroundColor Cyan
        Write-Log -msg ("Selected OSCDIMG: {0} | Version: {1} | Architecture: {2} | Source: {3}" -f $Oscdimg, $script:OscdimgSelection.Version, $script:OscdimgSelection.Architecture, $script:OscdimgSelection.Source)
    
        foreach ($candidate in $script:OscdimgSelection.Candidates) {
            Write-Log -msg ("Detected ADK OSCDIMG: {0} | Version: {1} | Architecture: {2}" -f $candidate.Path, $candidate.Version, $candidate.Architecture)
        }
    }
    else {
        Write-Log -msg "No installed ADK OSCDIMG executable found. Workspace download fallback will be used if required."
    }
    
    $OscdimgPath = Split-Path -Path $OscdimgDownloadPath -Parent
}

# Autounattend.xml Path
$autounattendXmlPath = Join-Path -Path $scriptDirectory -ChildPath "Autounattend.xml"

# Download Autounattend.xml if not exists
if ($BuildMode -eq "ISO" -and -not (Test-Path $autounattendXmlPath)) {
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

# Save As dialog for the generated ISO
function Select-OutputISOFile {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.SaveFileDialog
    $dialog.InitialDirectory = $scriptDirectory
    $dialog.Filter = "ISO files (*.iso)|*.iso"
    $dialog.Title = "Save modified Windows ISO"
    $dialog.DefaultExt = "iso"
    $dialog.AddExtension = $true
    $dialog.FileName = "$([System.IO.Path]::GetFileNameWithoutExtension($isoFilePath))-Debloated.iso"
    $dialog.OverwritePrompt = $true
    $dialog.CheckPathExists = $true
    $dialog.RestoreDirectory = $true

    try {
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            return $dialog.FileName
        }
        return $null
    }
    finally {
        $dialog.Dispose()
    }
}

# Resolve an explicit output filename or path to an absolute .iso path.
function Resolve-OutputISOPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw "The output ISO path cannot be empty."
    }

    $requestedPath = $Path.Trim()
    if ([System.IO.Path]::GetExtension($requestedPath) -ine ".iso") {
        $requestedPath += ".iso"
    }

    if ([System.IO.Path]::IsPathRooted($requestedPath)) {
        $resolvedPath = [System.IO.Path]::GetFullPath($requestedPath)
    } else {
        $relativeDirectory = Split-Path -Path $requestedPath -Parent
        if ([string]::IsNullOrWhiteSpace($relativeDirectory)) {
            # Keep the original behavior for a filename without a directory: save beside the script.
            $resolvedPath = Join-Path -Path $scriptDirectory -ChildPath $requestedPath
        } else {
            # Relative paths containing a directory are resolved from the caller's working directory.
            $resolvedPath = Join-Path -Path (Get-Location).Path -ChildPath $requestedPath
        }
        $resolvedPath = [System.IO.Path]::GetFullPath($resolvedPath)
    }

    $parentDirectory = Split-Path -Path $resolvedPath -Parent
    if (-not (Test-Path -LiteralPath $parentDirectory -PathType Container)) {
        throw "Output directory does not exist: $parentDirectory"
    }

    return $resolvedPath
}

# Save As dialog for the modified install.wim.
function Select-OutputWIMFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$CurrentWimPath
    )

    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.SaveFileDialog
    $dialog.InitialDirectory = Split-Path -Path $CurrentWimPath -Parent
    $dialog.Filter = "WIM files (*.wim)|*.wim"
    $dialog.Title = "Save modified Windows install.wim"
    $dialog.DefaultExt = "wim"
    $dialog.AddExtension = $true
    $dialog.FileName = "install.wim"
    $dialog.OverwritePrompt = $true
    $dialog.CheckPathExists = $true
    $dialog.RestoreDirectory = $true

    try {
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            return $dialog.FileName
        }
        return $null
    }
    finally {
        $dialog.Dispose()
    }
}

# Resolve an explicit output filename or path to an absolute .wim path.
function Resolve-OutputWIMPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw "The output WIM path cannot be empty."
    }

    $requestedPath = $Path.Trim()
    if ([System.IO.Path]::GetExtension($requestedPath) -ine ".wim") {
        $requestedPath += ".wim"
    }

    if ([System.IO.Path]::IsPathRooted($requestedPath)) {
        $resolvedPath = [System.IO.Path]::GetFullPath($requestedPath)
    }
    else {
        $resolvedPath = [System.IO.Path]::GetFullPath((Join-Path -Path (Get-Location).Path -ChildPath $requestedPath))
    }

    $parentDirectory = Split-Path -Path $resolvedPath -Parent
    if (-not (Test-Path -LiteralPath $parentDirectory -PathType Container)) {
        throw "Output directory does not exist: $parentDirectory"
    }
    if (Test-Path -LiteralPath $resolvedPath -PathType Container) {
        throw "The output WIM path refers to a directory: $resolvedPath"
    }

    return $resolvedPath
}

# Copy and validate before replacing the destination; the source remains intact on failure.
function Move-WIMOutputFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourcePath,

        [Parameter(Mandatory = $true)]
        [string]$DestinationPath,

        [switch]$AllowOverwrite
    )

    $sourceFullPath = [System.IO.Path]::GetFullPath($SourcePath)
    $destinationFullPath = [System.IO.Path]::GetFullPath($DestinationPath)

    if ($sourceFullPath -ieq $destinationFullPath) {
        return $sourceFullPath
    }
    if (-not (Test-Path -LiteralPath $sourceFullPath -PathType Leaf)) {
        throw "The source WIM does not exist: $sourceFullPath"
    }

    $destinationDirectory = Split-Path -Path $destinationFullPath -Parent
    if (-not (Test-Path -LiteralPath $destinationDirectory -PathType Container)) {
        throw "Output directory does not exist: $destinationDirectory"
    }
    if ((Test-Path -LiteralPath $destinationFullPath) -and -not $AllowOverwrite) {
        throw "The destination WIM already exists: $destinationFullPath"
    }

    $token = [guid]::NewGuid().ToString('N')
    $temporaryPath = Join-Path -Path $destinationDirectory -ChildPath (".install.$token.tmp.wim")
    $backupPath = "$temporaryPath.bak"

    try {
        Copy-Item -LiteralPath $sourceFullPath -Destination $temporaryPath -ErrorAction Stop | Out-Null

        $sourceLength = (Get-Item -LiteralPath $sourceFullPath -ErrorAction Stop).Length
        $temporaryLength = (Get-Item -LiteralPath $temporaryPath -ErrorAction Stop).Length
        if ($temporaryLength -ne $sourceLength) {
            throw "Copied WIM size mismatch. Source: $sourceLength bytes; destination: $temporaryLength bytes."
        }

        $validatedImages = @(Test-WIDImage -ImagePath $temporaryPath)
        if ($validatedImages.Count -lt 1) {
            throw "The copied destination WIM did not contain any valid images."
        }

        if (Test-Path -LiteralPath $destinationFullPath -PathType Leaf) {
            [System.IO.File]::Replace($temporaryPath, $destinationFullPath, $backupPath, $true)
        }
        else {
            [System.IO.File]::Move($temporaryPath, $destinationFullPath)
        }

        $destinationLength = (Get-Item -LiteralPath $destinationFullPath -ErrorAction Stop).Length
        if ($destinationLength -ne $sourceLength) {
            throw "Destination WIM size mismatch after replacement."
        }

        if (Test-Path -LiteralPath $backupPath -PathType Leaf) {
            Remove-Item -LiteralPath $backupPath -Force -ErrorAction Stop
        }

        # Delete the source only after the destination has been copied and verified.
        Remove-Item -LiteralPath $sourceFullPath -Force -ErrorAction Stop
        Write-Log -msg "Validated WIM moved from '$sourceFullPath' to '$destinationFullPath'"
        return $destinationFullPath
    }
    catch {
        # Restore a previous destination if replacement did not complete successfully.
        if (Test-Path -LiteralPath $backupPath -PathType Leaf) {
            try {
                if (Test-Path -LiteralPath $destinationFullPath -PathType Leaf) {
                    Remove-Item -LiteralPath $destinationFullPath -Force -ErrorAction Stop
                }
                [System.IO.File]::Move($backupPath, $destinationFullPath)
            }
            catch {
                Write-Log -msg "Could not restore the previous destination WIM from '$backupPath': $($_.Exception.Message)"
            }
        }
        throw
    }
    finally {
        if (Test-Path -LiteralPath $temporaryPath -PathType Leaf) {
            Remove-Item -LiteralPath $temporaryPath -Force -ErrorAction SilentlyContinue
        }
    }
}

if ($isoPath) {$isoFilePath = $isoPath}     # If ISO path is provided as parameter
else {$isoFilePath = Select-ISOFile}        # Prompt user to select ISO file
if ($null -eq $isoFilePath) {
    Write-Host "No file selected. Exiting Script" -ForegroundColor Red
    Write-Log -msg "No file selected"
    Pause
    Exit
}

Write-Host "`nSelected ISO file: " -NoNewline -ForegroundColor Cyan
Write-Host "$isoFilePath"
Write-Log -msg "ISO Path: $isoFilePath"

# Initialize temporary workspace and validate DISM mounts
try {
    Initialize-WorkDirectory
}
catch {
    Write-Host "`nWorkspace initialization failed:" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
    Write-Log -msg "Workspace initialization failed: $($_.Exception.Message)"

    Pause
    Exit 1
}

# Mounting ISO File
try {
    $mountResult = Mount-DiskImage -ImagePath "$isoFilePath" -PassThru -ErrorAction Stop
    if (-not $mountResult) {
        throw "Mount-DiskImage did not return a mounted ISO."
    }

    $sourceDriveLetter = ($mountResult | Get-Volume -ErrorAction Stop).DriveLetter
    if (-not $sourceDriveLetter) {
        throw "The mounted ISO has no accessible drive letter."
    }

    Write-Log -msg "Mounted ISO file to drive $sourceDriveLetter"
}
catch {
    Write-Host "Failed to mount the ISO file: $($_.Exception.Message)" -ForegroundColor Red
    Write-Log -msg "Failed to mount the ISO file: $($_.Exception.Message)"

    try {
        Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null
    }
    catch {
        Write-Log -msg "Failed to dismount source ISO after ISO mount failure: $_"
    }

    try {
        Remove-TempFiles
    }
    catch {
        Write-Log -msg "Temporary workspace or mount directory was preserved after ISO mount failure: $_"
    }

    Pause
    Exit 1
}

$sourceDrive = "${sourceDriveLetter}:\"
$destinationPath = Join-Path -Path $script:WorkRoot -ChildPath 'winlite'
$installMountDir = $script:ImageMountRoot

# Initialize-WorkDirectory created this empty directory after validating DISM state.
if (-not (Test-Path -LiteralPath $installMountDir -PathType Container)) {
    throw "The dedicated image mount directory is missing: '$installMountDir'."
}
if (@(Get-ChildItem -LiteralPath $installMountDir -Force -ErrorAction Stop).Count -gt 0) {
    throw "The dedicated image mount directory is not empty: '$installMountDir'. Manual inspection is required."
}

# Copy Files
Write-Host "`nCopying files from " -NoNewline; Write-Host "`"$sourceDrive`"" -ForegroundColor Yellow -NoNewline; Write-Host " to " -NoNewline; Write-Host "`"$destinationPath`"" -ForegroundColor Yellow; Write-Log -msg "Copying files from $sourceDrive to $destinationPath"
try {
    # Create temporary workspace
    New-Item -ItemType Directory -Path $script:WorkRoot -Force -EA Stop | Out-Null

    Write-Log -msg "Starting file copy operation..."

    if ($BuildMode -eq "WIMOnly") {
        $sourceSourcesDirectory = Join-Path -Path $sourceDrive -ChildPath 'sources'
        $destinationSourcesDirectory = Join-Path -Path $destinationPath -ChildPath 'sources'
        if (-not (Test-Path -LiteralPath $sourceSourcesDirectory -PathType Container)) {
            throw "The source ISO does not contain a sources directory."
        }

        New-Item -ItemType Directory -Path $destinationSourcesDirectory -Force -ErrorAction Stop | Out-Null
        $robocopyOutput = & robocopy.exe $sourceSourcesDirectory $destinationSourcesDirectory "install.wim" "install.esd" /COPY:DAT /R:3 /W:5 /MT:8 /NFL /NDL /NP 2>&1
    }
    else {
        # Full ISO mode preserves the existing whole-media staging behavior.
        if (-not (Test-Path -LiteralPath $destinationPath)) {
            New-Item -ItemType Directory -Path $destinationPath -Force -EA Stop | Out-Null
        }

        $robocopyOutput = & robocopy.exe $sourceDrive $destinationPath /E /COPY:DAT /R:3 /W:5 /MT:8 /NFL /NDL /NP 2>&1
    }

    $robocopyExitCode = $LASTEXITCODE
    $robocopyOutput | Write-Log
    if ($robocopyExitCode -le 7) {
        Write-Host "Copy completed successfully." -ForegroundColor Green
        Write-Log -msg "Copy completed (Exit: $robocopyExitCode)"
        Write-Log -msg "Removing read-only attributes..."
        Get-ChildItem -Path $destinationPath -Recurse | ForEach-Object { $_.Attributes = $_.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly) } | Out-Null
    }
    else { throw "Robocopy failed: $robocopyExitCode" }
} catch {
    Write-Log -msg "Copy failed: $($_.Exception.Message)"
    try {
        Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null
    }
    catch {
        Write-Log -msg "Failed to dismount source ISO after copy failure: $_"
    }
    try {
        Remove-TempFiles
    }
    catch {
        Write-Log -msg "Temporary workspace or mount directory was preserved after copy failure: $_"
    }
    Pause
    Exit 1
}

try { Dismount-DiskImage -ImagePath $isoFilePath -EA Stop | Out-Null}
catch { Write-Log -msg "Dismount failed: $($_.Exception.Message)" }

# Check files availability
$installWimPath = Join-Path $destinationPath "sources\install.wim"
$installEsdPath = Join-Path $destinationPath "sources\install.esd"

# Choose whether to use the native DISM executable instead of DISM PowerShell cmdlets.
$DoUseDISM = Get-ParameterValue -ParameterValue $useDISM -DefaultValue $true -Question "Use dism.exe instead of DISM PowerShell cmdlets?" -Description "Default: Yes. Uses the selected native DISM executable."
Write-Log -msg "Use native DISM executable: $DoUseDISM"

# Choose whether to use DISM's optimized image-mount mode for install.wim and boot.wim.
$DoOptimizeMount = Get-ParameterValue -ParameterValue $OptimizeMount -DefaultValue $true -Question "Use optimized image mounting?" -Description "Default: Yes. Faster initial mount; first file access may take longer."
Write-Log -msg "Optimized DISM image mounting: $DoOptimizeMount"

# Handling install.wim and install.esd
if (-not (Test-Path $installWimPath)) {
    Write-Host "`ninstall.wim not found. Searching for install.esd..."
    if (Test-Path $installEsdPath) {
        Write-Host "`ninstall.esd found at " -NoNewline -ForegroundColor Cyan; Write-Host "$installEsdPath"
        Write-Log -msg "install.esd found. Converting..."
        Write-Host "Details for image: " -NoNewline -ForegroundColor Cyan; Write-Host "$installEsdPath"
        try {
            # Get image info from install.esd
            $esdInfo = Get-ImageIndex -ImagePath $installEsdPath
            if (-not $esdInfo) {
                Write-Host "Error: Could not retrieve image info from WIM file" -ForegroundColor Red
                Remove-TempFiles
                Pause
                Exit
            }
            # Print image details from install.esd
            foreach ($image in $esdInfo) {
                Write-Host "$($image.Index). $($image.ImageName)"
            }
            $sourceIndex = Resolve-ImageIndex -Images $esdInfo -Edition $winEdition -Prompt "`nEnter the index to convert and mount"
            $selectedImage = $esdInfo | Where-Object { $_.Index -eq $sourceIndex } | Select-Object -First 1
            Write-Host "`nMounting image: " -NoNewline -ForegroundColor Cyan; Write-Host "$sourceIndex. $($selectedImage.ImageName)"
            Write-Log -msg "Converting and Mounting image: $sourceIndex. $($selectedImage.ImageName)"

            # Convert ESD to WIM
            Export-WIDImage -SourceImagePath $installEsdPath -SourceIndex $sourceIndex -DestinationImagePath $installWimPath -CompressionType Maximum -DismPath $script:NativeDismPath -CheckIntegrity -UseNativeDism:$DoUseDISM
            # Remove the ESD file after conversion
            Remove-Item $installEsdPath -Force
            # Mount the converted WIM with SourceIndex 1
            Mount-WIDImage -ImagePath $installWimPath -Index 1 -MountPath $installMountDir -DismPath $script:NativeDismPath -Optimize $DoOptimizeMount -UseNativeDism:$DoUseDISM
            $sourceIndex = 1  # After conversion, the new WIM will have only one image
        }
        catch {
            Write-Host "Failed to convert or mount the ESD image: $_" -ForegroundColor Red
            Write-Log -msg "Failed to mount image: $_"
            try { Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null } catch { Write-Log -msg "Failed to dismount source ISO: $_" }
            try { Remove-TempFiles } catch { Write-Log -msg "Temporary workspace or mount directory was preserved: $_" }
            Pause
            Exit 1
        }
    }
    else {
        Write-Host "Neither install.wim nor install.esd found. Make sure to mount the correct ISO" -ForegroundColor Red
        Write-Log -msg "Neither install.wim nor install.esd found"
        try { Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null } catch { Write-Log -msg "Failed to dismount source ISO: $_" }
        try { Remove-TempFiles } catch { Write-Log -msg "Temporary workspace or mount directory was preserved: $_" }
        Pause
        Exit 1
    }
}
else {
    Write-Host "`nDetails for image: " -NoNewline -ForegroundColor Cyan; Write-Host "$installWimPath"
    Write-Log -msg "Getting image info"
    try {
        # Get image info from install.wim
        $wimInfo = Get-ImageIndex -ImagePath $installWimPath
        if (-not $wimInfo) {
            Write-Host "Error: Could not retrieve image info from WIM file" -ForegroundColor Red
            Remove-TempFiles
            Pause
            Exit
        }
        # Print image details from install.wim
        foreach ($image in $wimInfo) {
            Write-Host "$($image.Index). $($image.ImageName)"
        }
        $sourceIndex = Resolve-ImageIndex -Images $wimInfo -Edition $winEdition -Prompt "`nEnter the index to mount"
        $selectedImage = $wimInfo | Where-Object { $_.Index -eq $sourceIndex } | Select-Object -First 1
        Write-Host "`nMounting image: " -NoNewline -ForegroundColor Cyan; Write-Host "$sourceIndex. $($selectedImage.ImageName)"
        Write-Log -msg "Mounting image: $sourceIndex. $($selectedImage.ImageName)"

        Mount-WIDImage -ImagePath $installWimPath -Index $sourceIndex -MountPath $installMountDir -DismPath $script:NativeDismPath -Optimize $DoOptimizeMount -UseNativeDism:$DoUseDISM
    }
    catch {
        Write-Host "Failed to mount the image: $_" -ForegroundColor Red
        Write-Log -msg "Failed to mount image: $_"
        try {
            Remove-TempFiles
        }
        catch {
            Write-Log -msg "Temporary workspace or mount directory was preserved after install.wim mount failure: $_"
        }
        Pause
        Exit 1
    }
}

# Check if wim-mount was successful
if (-not (Test-Path "$installMountDir\Windows")) {
    Write-Host "Error while mounting image. Try again." -ForegroundColor Red
    Write-Log -msg "Mounted image not found. Exiting"
    Remove-TempFiles
    Pause
    Exit
}

# Resolve Image Info
$WimDetails = Get-WimDetails -MountPath $installMountDir
if (-not $WimDetails -or -not $WimDetails.BuildNumber -or -not $WimDetails.Language) {
    Write-Host "Error: Could not retrieve WIM information from mounted path" -ForegroundColor Red
    Remove-TempFiles
    Pause
    Exit
}
$langCode = $WimDetails.Language; Write-Log -msg "Detected Language: $langCode"
$buildNumber = $WimDetails.BuildNumber; Write-Log -msg "Detected Build Number: $buildNumber"

Write-Host
$DoAppxRemove = Get-ParameterValue -ParameterValue $AppxRemove -DefaultValue $true -Question "Remove provisioned AppX applications?" -Description "Choose a keep profile or an interactive selection"
$DoDisableAutoUpdate = Get-ParameterValue -ParameterValue $DisableAutoUpdate -DefaultValue $true -Question "Disable automatic Windows Updates?" -Description "Default: Yes. Sets the Windows Update NoAutoUpdate policy."
$DoNetherlandsRegion = Get-ParameterValue -ParameterValue $NetherlandsRegion -DefaultValue $true -Question "Set Netherlands as the default OOBE region?" -Description "Default: Yes. Sets the OOBE default location to Netherlands (GeoID 176)."
$DoCapabilitiesRemove = Get-ParameterValue -ParameterValue $CapabilitiesRemove -DefaultValue $false -Question "Remove optional Windows capabilities?" -Description "Choose a capability keep profile; known optional capabilities not kept are removed."
$DoWindowsPackagesRemove = Get-ParameterValue -ParameterValue $WindowsPackagesRemove -DefaultValue $false -Question "Remove optional Windows packages?" -Description "Default: No. Uses a package keep profile; only known Installed packages are eligible for removal."
$DoAIRemove = $false
if ($buildNumber -ge 22000) {
    $DoAIRemove = Get-ParameterValue -ParameterValue $AIRemove -DefaultValue $true -Question "Remove optional AI components?" -Description "Default: Yes. Removes provisioned AI apps and applies related app restrictions."
}
$DoTPMBypass = $false
if ($BuildMode -eq "ISO") {
    $DoTPMBypass = Get-ParameterValue -ParameterValue $TPMBypass -DefaultValue $true -Question "Bypass Windows Setup hardware checks?" -Description "Default: Yes. Applies LabConfig overrides; hardware remains unsupported if it does not meet requirements."
}
else {
    Write-Log -msg "TPM bypass skipped because WIM-only mode does not modify boot.wim"
}
$DoDisableDeviceEncryption = Get-ParameterValue -ParameterValue $DisableDeviceEncryption -DefaultValue $true -Question "Prevent automatic Device Encryption?" -Description "Default: Yes. Does not decrypt already-encrypted drives."
$DoUserFoldersEnable = Get-ParameterValue -ParameterValue $UserFoldersEnable -DefaultValue $true -Question "Enable user folders?" -Description "Recommended: Enables Desktop, Documents, etc."
$DoDriverIntegrate = Get-ParameterValue -ParameterValue $DriverIntegrate -DefaultValue $false -Question "Integrate Intel RST/VMD drivers?" -Description "Optional: Helps with Intel VMD storage controllers"
if ($BuildMode -eq "WIMOnly") {
    $DoESDConvert = Get-ParameterValue -ParameterValue $ESDConvert -DefaultValue $false -Question "Use recovery compression for the exported WIM?" -Description "Slower export with stronger compression."
}
else {
    $DoESDConvert = Get-ParameterValue -ParameterValue $ESDConvert -DefaultValue $false -Question "Compress the ISO?" -Description "Recommended but slow: Reduces ISO file size"
}

$DoUseOscdimg = $false
if ($BuildMode -eq "ISO") {
    $DoUseOscdimg = Get-ParameterValue -ParameterValue $useOscdimg -DefaultValue $true -Question "Use Oscdimg for ISO creation?" -Description "Recommended: Oscdimg is more reliable"
}

# Windows capabilities are handled by the inventory/catalog/profile workflow below.

# Windows package removal is handled by the inventory/catalog/profile workflow below.

# Resolve bundled AppX data files. When the script is launched without its
# repository folder (for example through irm | iex), cache the files locally.
function Resolve-AppxDataFile {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RelativePath)

    $localPath = Join-Path -Path $scriptDirectory -ChildPath $RelativePath
    if (Test-Path -LiteralPath $localPath -PathType Leaf) {
        return (Get-Item -LiteralPath $localPath).FullName
    }

    # A per-run cache avoids silently reusing stale catalogs after a script update.
    $cacheRoot = Join-Path -Path (Join-Path -Path $script:WIDRoot -ChildPath "AppXData") -ChildPath $runId
    $cachePath = Join-Path -Path $cacheRoot -ChildPath $RelativePath

    $cacheDirectory = Split-Path -Path $cachePath -Parent
    New-Item -ItemType Directory -Path $cacheDirectory -Force -ErrorAction Stop | Out-Null
    $relativeUrlPath = $RelativePath -replace "\\", "/"

    foreach ($ref in @("main", "feature/appx-keep-profile")) {
        $url = "https://raw.githubusercontent.com/YAGOPOP/Windows-ISO-Debloater/$ref/$relativeUrlPath"
        $downloadPath = "$cachePath.download"
        try {
            Invoke-WebRequest -Uri $url -OutFile $downloadPath -UseBasicParsing -ErrorAction Stop
            if (-not (Test-Path -LiteralPath $downloadPath -PathType Leaf)) {
                throw "Download completed without creating the expected file."
            }
            Move-Item -LiteralPath $downloadPath -Destination $cachePath -Force -ErrorAction Stop
            Write-Log -msg "Downloaded AppX data file '$RelativePath' from repository ref '$ref'."
            return $cachePath
        }
        catch {
            Remove-Item -LiteralPath $downloadPath -Force -ErrorAction SilentlyContinue
            Write-Log -msg "Unable to download AppX data file '$RelativePath' from '$ref': $($_.Exception.Message)"
        }
    }

    throw "AppX data file '$RelativePath' was not found locally and could not be downloaded."
}



# Recommended profiles, not catalogs, define the default keep selection.
# Catalogs contain package metadata and hard protection rules only.
function Import-RecommendedKeepProfile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$ProfileType,
        [Parameter(Mandatory = $true)][hashtable]$CatalogById
    )

    $profile = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    if ($profile.SchemaVersion -ne 1 -or $null -eq $profile.PSObject.Properties["Keep"]) {
        throw "$ProfileType Recommended profile '$Path' must use SchemaVersion 1 and contain a Keep array."
    }

    $keepLookup = @{}
    foreach ($profileId in @($profile.Keep)) {
        $id = [string]$profileId
        if ([string]::IsNullOrWhiteSpace($id)) { continue }
        if (-not $CatalogById.ContainsKey($id)) {
            throw "$ProfileType Recommended profile '$Path' contains unknown catalog ID '$id'."
        }
        $keepLookup[$id] = $true
    }

    return [PSCustomObject]@{
        Path = $Path
        Profile = $profile
        KeepLookup = $keepLookup
    }
}

function Resolve-AppxMode {
    [CmdletBinding()]
    param([string]$RequestedMode, [string]$ProfilePath)

    if ($RequestedMode) { return $RequestedMode }
    if ($ProfilePath) { return "CustomProfile" }
    if ($noPrompt) { return "Recommended" }

    Write-Host ([Environment]::NewLine + "AppX selection mode:") -ForegroundColor Cyan
    Write-Host "  [1] Recommended profile (remove known optional apps; keep unknown apps)"
    Write-Host "  [2] Interactive selection (choose what to keep)"
    Write-Host "  [3] Custom profile (load a JSON keep profile)"
    do {
        $choice = Read-Host "Select mode [1]"
        if ([string]::IsNullOrWhiteSpace($choice) -or $choice -eq "1") { return "Recommended" }
        if ($choice -eq "2") { return "Interactive" }
        if ($choice -eq "3") { return "CustomProfile" }
        Write-Warning "Enter 1, 2, or 3."
    } while ($true)
}

function Select-AppxProfileFile {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.InitialDirectory = $scriptDirectory
    $dialog.Filter = "AppX profiles (*.json)|*.json|All files (*.*)|*.*"
    $dialog.Title = "Select AppX keep profile"
    $dialog.CheckFileExists = $true
    try {
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $dialog.FileName }
        return $null
    }
    finally { $dialog.Dispose() }
}

function Show-AppxSelectionDialog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object[]]$Items,
        [Parameter(Mandatory = $true)][hashtable]$RecommendedKeepLookup
    )

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "Windows ISO Debloater - AppX selection"
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
    $form.Size = New-Object System.Drawing.Size(900, 650)
    $form.MinimumSize = New-Object System.Drawing.Size(760, 500)
    $form.ShowInTaskbar = $true

    $description = New-Object System.Windows.Forms.Label
    $description.Location = New-Object System.Drawing.Point(12, 12)
    $description.Size = New-Object System.Drawing.Size(850, 42)
    $description.Text = "Checked applications will be kept. Unchecked catalogued optional apps will be removed. Unknown apps are kept by default; unchecking one is an explicit removal choice."
    $form.Controls.Add($description)

    $list = New-Object System.Windows.Forms.CheckedListBox
    $list.Location = New-Object System.Drawing.Point(12, 60)
    $list.Size = New-Object System.Drawing.Size(860, 475)
    $list.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $list.CheckOnClick = $true
    $list.IntegralHeight = $false
    $list.Tag = $Items

    for ($i = 0; $i -lt $Items.Count; $i++) {
        $item = $Items[$i]
        $kind = if ($item.ManagedByAI) { "AI option" } elseif ($item.Protected) { "PROTECTED" } elseif (-not $item.IsKnown) { "UNKNOWN" } else { $item.Category }
        $displayText = if ($item.Name -eq $item.DisplayName) { "{0}  |  {1}" -f $item.Name, $kind } else { "{0}  |  {1}  |  {2}" -f $item.Name, $kind, $item.DisplayName }
        [void]$list.Items.Add($displayText)
        $defaultChecked = [bool]($item.Protected -or $RecommendedKeepLookup.ContainsKey([string]$item.Id) -or -not $item.IsKnown)
        $list.SetItemChecked($i, $defaultChecked)
    }

    $list.add_ItemCheck({
        param($sender, $eventArgs)
        $entry = $sender.Tag[$eventArgs.Index]
        if ($entry.Protected -and $eventArgs.NewValue -eq [System.Windows.Forms.CheckState]::Unchecked) {
            $eventArgs.NewValue = [System.Windows.Forms.CheckState]::Checked
        }
    })
    $form.Controls.Add($list)

    $keepAll = New-Object System.Windows.Forms.Button
    $keepAll.Text = "Keep all"
    $keepAll.Location = New-Object System.Drawing.Point(12, 545)
    $keepAll.Size = New-Object System.Drawing.Size(100, 30)
    $keepAll.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $keepAll.Tag = $list
    $keepAll.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag
        for ($index = 0; $index -lt $targetList.Items.Count; $index++) { $targetList.SetItemChecked($index, $true) }
    })
    $form.Controls.Add($keepAll)

    $recommended = New-Object System.Windows.Forms.Button
    $recommended.Text = "Recommended"
    $recommended.Location = New-Object System.Drawing.Point(120, 545)
    $recommended.Size = New-Object System.Drawing.Size(115, 30)
    $recommended.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $recommended.Tag = [PSCustomObject]@{ List = $list; KeepLookup = $RecommendedKeepLookup }
    $recommended.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag.List
        $recommendedKeepLookup = $sender.Tag.KeepLookup
        $entries = $targetList.Tag
        for ($index = 0; $index -lt $entries.Count; $index++) {
            $entry = $entries[$index]
            $keep = [bool]($entry.Protected -or $recommendedKeepLookup.ContainsKey([string]$entry.Id) -or -not $entry.IsKnown)
            $targetList.SetItemChecked($index, $keep)
        }
    })
    $form.Controls.Add($recommended)

    $clear = New-Object System.Windows.Forms.Button
    $clear.Text = "Clear optional"
    $clear.Location = New-Object System.Drawing.Point(243, 545)
    $clear.Size = New-Object System.Drawing.Size(110, 30)
    $clear.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $clear.Tag = $list
    $clear.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag
        $entries = $targetList.Tag
        for ($index = 0; $index -lt $entries.Count; $index++) {
            if ($entries[$index].IsKnown -and -not $entries[$index].Protected) { $targetList.SetItemChecked($index, $false) }
        }
    })
    $form.Controls.Add($clear)

    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = "OK"
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ok.Location = New-Object System.Drawing.Point(690, 545)
    $ok.Size = New-Object System.Drawing.Size(85, 30)
    $ok.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
    $form.Controls.Add($ok)

    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = "Cancel"
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $cancel.Location = New-Object System.Drawing.Point(787, 545)
    $cancel.Size = New-Object System.Drawing.Size(85, 30)
    $cancel.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
    $form.Controls.Add($cancel)
    $form.AcceptButton = $ok
    $form.CancelButton = $cancel

    try {
        if ($form.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return $null }

        $keepIds = @()
        $removeIds = @()
        for ($i = 0; $i -lt $Items.Count; $i++) {
            if ($list.GetItemChecked($i)) { $keepIds += [string]$Items[$i].Id }
            elseif (-not $Items[$i].Protected) { $removeIds += [string]$Items[$i].Id }
        }

        $savedProfilePath = $null
        $saveChoice = [System.Windows.Forms.MessageBox]::Show(
            $form,
            "Save this selection as a reusable AppX profile?",
            "Save AppX profile",
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )
        if ($saveChoice -eq [System.Windows.Forms.DialogResult]::Yes) {
            $saveDialog = New-Object System.Windows.Forms.SaveFileDialog
            $saveDialog.InitialDirectory = $scriptDirectory
            $saveDialog.Filter = "AppX profiles (*.json)|*.json"
            $saveDialog.Title = "Save AppX keep profile"
            $saveDialog.FileName = "AppX-Custom.json"
            $saveDialog.DefaultExt = "json"
            $saveDialog.AddExtension = $true
            $saveDialog.OverwritePrompt = $true
            try {
                if ($saveDialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                    $savedProfilePath = $saveDialog.FileName
                    $knownIds = @($Items | Where-Object { $_.IsKnown } | ForEach-Object { [string]$_.Id })
                    $keptKnownIds = @($keepIds | Where-Object { $knownIds -contains $_ })
                    $removeAllKnown = ($knownIds.Count -gt 0 -and $keptKnownIds.Count -eq 0)

                    [PSCustomObject]@{
                        SchemaVersion = 1
                        Name = [System.IO.Path]::GetFileNameWithoutExtension($savedProfilePath)
                        Keep = @($keepIds | Sort-Object)
                        Remove = @($removeIds | Sort-Object)
                        RemoveAllKnown = $removeAllKnown
                    } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $savedProfilePath -Encoding UTF8
                }
            }
            finally { $saveDialog.Dispose() }
        }

        return [PSCustomObject]@{
            Keep = @($keepIds)
            Remove = @($removeIds)
            SavedProfilePath = $savedProfilePath
        }
    }
    finally { $form.Dispose() }
}

function Invoke-AppxRemovalWorkflow {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$MountPath)

    try {
        Write-Host ([Environment]::NewLine + "[INFO] Inventorying provisioned AppX applications...") -ForegroundColor Cyan
        Write-Log -msg "Inventorying provisioned AppX applications"

        $inventory = @(Get-WIDProvisionedAppxPackages -MountPath $MountPath)
        Write-Log -msg "Provisioned AppX inventory contains $($inventory.Count) package records."
        if ($inventory.Count -eq 0) {
            Write-Host "  No provisioned AppX applications were found." -ForegroundColor Yellow
            Write-Log -msg "No provisioned AppX packages found; AppX removal skipped."
            return
        }

        $catalogPath = Resolve-AppxDataFile -RelativePath "Data/AppXCatalog.json"
        $catalogDocument = Get-Content -LiteralPath $catalogPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($catalogDocument.SchemaVersion -ne 1 -or $null -eq $catalogDocument.Apps) {
            throw "Unsupported or invalid AppX catalog schema in '$catalogPath'."
        }

        $catalogByDisplayName = @{}
        $catalogById = @{}
        foreach ($catalogItem in @($catalogDocument.Apps)) {
            if ([string]::IsNullOrWhiteSpace([string]$catalogItem.Id) -or
                [string]::IsNullOrWhiteSpace([string]$catalogItem.Name) -or
                $null -eq $catalogItem.DisplayNames -or @($catalogItem.DisplayNames).Count -eq 0) {
                throw "AppX catalog contains an entry without Id, Name, or DisplayNames."
            }

            $id = [string]$catalogItem.Id
            if ($catalogById.ContainsKey($id)) { throw "Duplicate AppX catalog Id '$id'." }
            $catalogById[$id] = $catalogItem

            foreach ($displayName in @($catalogItem.DisplayNames)) {
                $displayName = [string]$displayName
                if ([string]::IsNullOrWhiteSpace($displayName)) { continue }
                if ($catalogByDisplayName.ContainsKey($displayName)) {
                    throw "DisplayName '$displayName' is assigned to more than one AppX catalog entry."
                }
                $catalogByDisplayName[$displayName] = $catalogItem
            }
        }

        $recommendedProfilePath = Resolve-AppxDataFile -RelativePath "Profiles/AppX/Recommended.json"
        $recommendedProfileData = Import-RecommendedKeepProfile -Path $recommendedProfilePath -ProfileType "AppX" -CatalogById $catalogById

        # AI provisioned packages are handled by the dedicated AIRemove option later.
        # Show them in the AppX inventory, but do not offer a conflicting removal choice here.
        $aiManagedPatterns = @(
            "Microsoft.Windows.Copilot*",
            "Microsoft.Copilot*",
            "MicrosoftWindows.Client.AIX*",
            "MicrosoftWindows.Client.CoPilot*",
            "MicrosoftWindows.Client.CoreAI*",
            "Microsoft.Windows.Ai.Copilot.Provider*",
            "Microsoft.Edge.GameAssist*",
            "Microsoft.Office.ActionsServer*",
            "Microsoft.WritingAssistant*"
        )

        $groups = @{}
        $invalidRecords = 0
        foreach ($package in $inventory) {
            $displayName = [string]$package.DisplayName
            $packageName = [string]$package.PackageName
            if ([string]::IsNullOrWhiteSpace($displayName) -or [string]::IsNullOrWhiteSpace($packageName)) {
                $invalidRecords++
                Write-Log -msg "Preserving an AppX inventory record with missing DisplayName or PackageName."
                continue
            }

            $aiManaged = $false
            foreach ($aiPattern in $aiManagedPatterns) {
                if ($packageName -like $aiPattern) {
                    $aiManaged = $true
                    break
                }
            }

            $catalogItem = if ($catalogByDisplayName.ContainsKey($displayName)) { $catalogByDisplayName[$displayName] } else { $null }
            if ($aiManaged) {
                $logicalId = "display:$displayName"
                $friendlyName = $displayName
                $category = "AI (managed by AI option)"
                $isKnown = $false
                $protected = $true
            }
            elseif ($catalogItem) {
                $logicalId = [string]$catalogItem.Id
                $friendlyName = [string]$catalogItem.Name
                $category = [string]$catalogItem.Category
                $isKnown = $true
                $protected = [bool]$catalogItem.Protected
            }
            else {
                $logicalId = "display:$displayName"
                $friendlyName = $displayName
                $category = "Unknown"
                $isKnown = $false
                $protected = $false
            }

            if (-not $groups.ContainsKey($logicalId)) {
                $groups[$logicalId] = [PSCustomObject]@{
                    Id = $logicalId
                    Name = $friendlyName
                    DisplayName = $displayName
                    Category = $category
                    IsKnown = $isKnown
                    Protected = $protected
                    ManagedByAI = $aiManaged
                    PackageNames = @()
                }
            }

            if ($groups[$logicalId].PackageNames -notcontains $packageName) {
                $groups[$logicalId].PackageNames += $packageName
            }
        }

        if ($groups.Count -eq 0) {
            Write-Host "  No AppX records with usable identifiers were found; nothing will be removed." -ForegroundColor Yellow
            Write-Log -msg "No AppX records with usable DisplayName and PackageName; AppX removal skipped."
            return
        }

        $mode = Resolve-AppxMode -RequestedMode $AppxMode -ProfilePath $AppxProfilePath
        $profileName = $mode
        $keepIds = @()
        $removeIds = @()

        if ($mode -eq "Interactive") {
            $selectionItems = @($groups.Values | Sort-Object Category, Name)
            $selection = Show-AppxSelectionDialog -Items $selectionItems -RecommendedKeepLookup $recommendedProfileData.KeepLookup
            if ($null -eq $selection) {
                Write-Host "  AppX selection cancelled; no AppX packages were removed." -ForegroundColor Yellow
                Write-Log -msg "Interactive AppX selection cancelled."
                return
            }
            $keepIds = @($selection.Keep)
            $removeIds = @($selection.Remove)
            if ($selection.SavedProfilePath) {
                Write-Host "  Saved AppX profile: $($selection.SavedProfilePath)" -ForegroundColor Green
                Write-Log -msg "Saved AppX profile: $($selection.SavedProfilePath)"
            }
            $profileName = "Interactive selection"
        }
        else {
            if ($mode -eq "Recommended") {
                $profilePath = $recommendedProfileData.Path
            }
            elseif ($mode -eq "CustomProfile") {
                $profilePath = $AppxProfilePath
                if (-not $profilePath) { $profilePath = Select-AppxProfileFile }
                if (-not $profilePath) {
                    Write-Host "  No AppX profile selected; no AppX packages were removed." -ForegroundColor Yellow
                    Write-Log -msg "Custom AppX profile selection cancelled."
                    return
                }
                if (-not [System.IO.Path]::IsPathRooted($profilePath)) {
                    $profilePath = Join-Path -Path (Get-Location).Path -ChildPath $profilePath
                }
                $profilePath = (Resolve-Path -LiteralPath $profilePath -ErrorAction Stop).Path
            }
            else { throw "Unsupported AppX mode '$mode'." }

            $profile = if ($mode -eq "Recommended") { $recommendedProfileData.Profile } else { Get-Content -LiteralPath $profilePath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop }
            if ($profile.SchemaVersion -ne 1 -or $null -eq $profile.PSObject.Properties["Keep"]) {
                throw "AppX profile '$profilePath' must use SchemaVersion 1 and contain a Keep array."
            }
            $keepIds = @($profile.Keep | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $availableCatalogIds = @($groups.Values | Where-Object { $_.IsKnown } | ForEach-Object { [string]$_.Id } | Sort-Object -Unique)
            $availableCatalogKeepIds = @($keepIds | Where-Object { $availableCatalogIds -contains $_ })
            if ($mode -eq "CustomProfile" -and $availableCatalogIds.Count -gt 0 -and $availableCatalogKeepIds.Count -eq 0 -and -not [bool]$profile.RemoveAllKnown) {
                throw "AppX profile keeps no catalogued application present in this image. Add RemoveAllKnown=true to explicitly allow removing every known optional app."
            }
            if ($null -ne $profile.Remove) {
                $removeIds = @($profile.Remove | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            }
            # Reject misspelled IDs instead of silently turning them into a broader removal plan.
            # Dynamic display:<name> IDs are allowed for unknown apps explicitly selected in the UI.
            foreach ($id in @($keepIds) + @($removeIds)) {
                if (-not $catalogById.ContainsKey([string]$id) -and [string]$id -notmatch '^display:.+') {
                    throw "AppX profile contains unknown catalog ID '$id'. Check the ID against Data/AppXCatalog.json."
                }
            }
            $profileName = if ($profile.Name) { [string]$profile.Name } else { $mode }

            $keepLookupCheck = @{}
            foreach ($id in $keepIds) { $keepLookupCheck[$id] = $true }
            foreach ($id in $removeIds) {
                if ($keepLookupCheck.ContainsKey($id)) { throw "AppX profile lists '$id' in both Keep and Remove." }
            }
        }

        $keepLookup = @{}
        foreach ($id in $keepIds) { $keepLookup[[string]$id] = $true }
        $removeLookup = @{}
        foreach ($id in $removeIds) { $removeLookup[[string]$id] = $true }

        $removalPlan = @()
        $keptCount = 0
        $unknownCount = 0
        foreach ($group in $groups.Values) {
            if (-not $group.IsKnown -and -not $group.ManagedByAI) { $unknownCount++ }

            if ($group.Protected) {
                $shouldRemove = $false
                if ($removeLookup.ContainsKey($group.Id)) {
                    Write-Log -msg "Ignoring removal request for protected AppX '$($group.Name)'."
                }
            }
            elseif ($group.IsKnown) {
                $shouldRemove = -not $keepLookup.ContainsKey($group.Id)
            }
            else {
                $shouldRemove = $removeLookup.ContainsKey($group.Id)
            }

            if ($shouldRemove) { $removalPlan += $group } else { $keptCount++ }
        }

        $packageInstancesToRemove = 0
        foreach ($group in $removalPlan) { $packageInstancesToRemove += $group.PackageNames.Count }

        Write-Host ([Environment]::NewLine + "[INFO] AppX profile: $profileName") -ForegroundColor Cyan
        Write-Host "  Inventory: $($inventory.Count) package records; $($groups.Count) logical applications; $unknownCount unknown; $invalidRecords preserved." -ForegroundColor DarkGray
        Write-Host "  Plan: keep $keptCount applications; remove $($removalPlan.Count) applications ($packageInstancesToRemove package records)." -ForegroundColor DarkGray
        Write-Log -msg "AppX profile '$profileName': $($groups.Count) logical apps; $keptCount kept; $($removalPlan.Count) selected for removal; $unknownCount unknown; $invalidRecords records preserved."

        if ($removalPlan.Count -eq 0) {
            Write-Host "  No AppX applications are selected for removal." -ForegroundColor Green
            Write-Log -msg "AppX removal plan is empty."
            return
        }

        Write-Host ([Environment]::NewLine + "  AppX removal preview:") -ForegroundColor Yellow
        foreach ($group in @($removalPlan | Sort-Object Category, Name)) {
            Write-Host ("    - {0} ({1} package records)" -f $group.Name, $group.PackageNames.Count)
        }

        if (-not $noPrompt) {
            $confirm = Get-Confirmation -Question "Apply this AppX removal plan?" -DefaultValue $true -Description "$($removalPlan.Count) applications will be removed"
            if (-not $confirm) {
                Write-Host "  AppX removal skipped by user." -ForegroundColor Yellow
                Write-Log -msg "AppX removal plan declined by user."
                return
            }
        }

        $removedApps = 0
        $failedApps = 0
        $removedRecords = 0
        $failedRecords = 0
        $orderedPlan = @($removalPlan | Sort-Object Category, Name)
        for ($index = 0; $index -lt $orderedPlan.Count; $index++) {
            $group = $orderedPlan[$index]
            $counter = "[{0}/{1}]" -f ($index + 1), $orderedPlan.Count
            Write-Host ("  {0} {1}" -f $counter, $group.Name) -NoNewline

            $groupFailures = 0
            foreach ($packageName in $group.PackageNames) {
                try {
                    Remove-WIDProvisionedAppxPackage -MountPath $MountPath -PackageName $packageName -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
                    $removedRecords++
                    Write-Log -msg "Removed AppX '$($group.Name)' (internal package identifier '$packageName')."
                }
                catch {
                    $groupFailures++
                    $failedRecords++
                    Write-Log -msg "Failed to remove AppX '$($group.Name)' (internal package identifier '$packageName'): $($_.Exception.Message)"
                }
            }

            if ($groupFailures -eq 0) {
                $removedApps++
                Write-Host " [REMOVED]" -ForegroundColor Green
            }
            elseif ($groupFailures -lt $group.PackageNames.Count) {
                $failedApps++
                Write-Host " [PARTIAL]" -ForegroundColor Yellow
            }
            else {
                $failedApps++
                Write-Host " [FAILED]" -ForegroundColor Red
            }
        }

        Write-Host ([Environment]::NewLine + ("[INFO] AppX result: {0} applications removed/partially removed; {1} failed; {2} package records removed; {3} package records failed." -f $removedApps, $failedApps, $removedRecords, $failedRecords)) -ForegroundColor Cyan
        Write-Log -msg "AppX removal summary: $removedApps app groups fully removed; $failedApps app groups had failures; $removedRecords package records removed; $failedRecords package records failed."
        return
    }
    catch {
        Write-Host "[ERROR] AppX workflow failed; AppX removal was not completed: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -msg "AppX workflow failed: $($_.Exception.Message)"
        return
    }
}


# Resolve capability catalog/profile data. Repository checkouts use local files;
# standalone script launches cache the data for this run from the feature branch.
function Resolve-CapabilityDataFile {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RelativePath)

    $localPath = Join-Path -Path $scriptDirectory -ChildPath $RelativePath
    if (Test-Path -LiteralPath $localPath -PathType Leaf) {
        return (Get-Item -LiteralPath $localPath).FullName
    }

    $cacheRoot = Join-Path -Path (Join-Path -Path $script:WIDRoot -ChildPath "CapabilityData") -ChildPath $runId
    $cachePath = Join-Path -Path $cacheRoot -ChildPath $RelativePath
    $cacheDirectory = Split-Path -Path $cachePath -Parent
    New-Item -ItemType Directory -Path $cacheDirectory -Force -ErrorAction Stop | Out-Null
    $relativeUrlPath = $RelativePath -replace "\\", "/"

    foreach ($ref in @("main", "feature/capability-keep-profile")) {
        $url = "https://raw.githubusercontent.com/YAGOPOP/Windows-ISO-Debloater/$ref/$relativeUrlPath"
        $downloadPath = "$cachePath.download"
        try {
            Invoke-WebRequest -Uri $url -OutFile $downloadPath -UseBasicParsing -ErrorAction Stop
            if (-not (Test-Path -LiteralPath $downloadPath -PathType Leaf)) {
                throw "Download completed without creating the expected file."
            }
            Move-Item -LiteralPath $downloadPath -Destination $cachePath -Force -ErrorAction Stop
            Write-Log -msg "Downloaded capability data file '$RelativePath' from repository ref '$ref'."
            return $cachePath
        }
        catch {
            Remove-Item -LiteralPath $downloadPath -Force -ErrorAction SilentlyContinue
            Write-Log -msg "Unable to download capability data file '$RelativePath' from '$ref': $($_.Exception.Message)"
        }
    }

    throw "Capability data file '$RelativePath' was not found locally and could not be downloaded."
}

function Resolve-CapabilitiesMode {
    [CmdletBinding()]
    param([string]$RequestedMode, [string]$ProfilePath)

    if ($RequestedMode) { return $RequestedMode }
    if ($ProfilePath) { return "CustomProfile" }
    if ($noPrompt) { return "Recommended" }

    Write-Host ([Environment]::NewLine + "Windows capability selection mode:") -ForegroundColor Cyan
    Write-Host "  [1] Recommended profile (remove known optional capabilities; keep unknown capabilities)"
    Write-Host "  [2] Interactive selection (choose what to keep)"
    Write-Host "  [3] Custom profile (load a JSON keep profile)"
    do {
        $choice = Read-Host "Select mode [1]"
        if ([string]::IsNullOrWhiteSpace($choice) -or $choice -eq "1") { return "Recommended" }
        if ($choice -eq "2") { return "Interactive" }
        if ($choice -eq "3") { return "CustomProfile" }
        Write-Warning "Enter 1, 2, or 3."
    } while ($true)
}

function Select-CapabilitiesProfileFile {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.InitialDirectory = $scriptDirectory
    $dialog.Filter = "Capability profiles (*.json)|*.json|All files (*.*)|*.*"
    $dialog.Title = "Select Windows capability keep profile"
    $dialog.CheckFileExists = $true
    try {
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $dialog.FileName }
        return $null
    }
    finally { $dialog.Dispose() }
}

function Show-CapabilitiesSelectionDialog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object[]]$Items,
        [Parameter(Mandatory = $true)][hashtable]$RecommendedKeepLookup
    )

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "Windows ISO Debloater - Capability selection"
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
    $form.Size = New-Object System.Drawing.Size(900, 650)
    $form.MinimumSize = New-Object System.Drawing.Size(760, 500)
    $form.ShowInTaskbar = $true

    $description = New-Object System.Windows.Forms.Label
    $description.Location = New-Object System.Drawing.Point(12, 12)
    $description.Size = New-Object System.Drawing.Size(850, 42)
    $description.Text = "Checked capabilities will be kept. Unchecked catalogued optional capabilities will be removed. Unknown capabilities are kept by default; unchecking one is an explicit removal choice."
    $form.Controls.Add($description)

    $list = New-Object System.Windows.Forms.CheckedListBox
    $list.Location = New-Object System.Drawing.Point(12, 60)
    $list.Size = New-Object System.Drawing.Size(860, 475)
    $list.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $list.CheckOnClick = $true
    $list.IntegralHeight = $false
    $list.Tag = $Items

    for ($i = 0; $i -lt $Items.Count; $i++) {
        $item = $Items[$i]
        $kind = if ($item.Protected) { "PROTECTED" } elseif (-not $item.IsKnown) { "UNKNOWN" } else { $item.Category }
        $displayText = if ($item.Name -eq $item.DisplayName) { "{0}  |  {1}" -f $item.Name, $kind } else { "{0}  |  {1}  |  {2}" -f $item.Name, $kind, $item.DisplayName }
        [void]$list.Items.Add($displayText)
        $defaultChecked = [bool]($item.Protected -or $RecommendedKeepLookup.ContainsKey([string]$item.Id) -or -not $item.IsKnown)
        $list.SetItemChecked($i, $defaultChecked)
    }

    $list.add_ItemCheck({
        param($sender, $eventArgs)
        $entry = $sender.Tag[$eventArgs.Index]
        if ($entry.Protected -and $eventArgs.NewValue -eq [System.Windows.Forms.CheckState]::Unchecked) {
            $eventArgs.NewValue = [System.Windows.Forms.CheckState]::Checked
        }
    })
    $form.Controls.Add($list)

    $keepAll = New-Object System.Windows.Forms.Button
    $keepAll.Text = "Keep all"
    $keepAll.Location = New-Object System.Drawing.Point(12, 545)
    $keepAll.Size = New-Object System.Drawing.Size(100, 30)
    $keepAll.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $keepAll.Tag = $list
    $keepAll.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag
        for ($index = 0; $index -lt $targetList.Items.Count; $index++) { $targetList.SetItemChecked($index, $true) }
    })
    $form.Controls.Add($keepAll)

    $recommended = New-Object System.Windows.Forms.Button
    $recommended.Text = "Recommended"
    $recommended.Location = New-Object System.Drawing.Point(120, 545)
    $recommended.Size = New-Object System.Drawing.Size(115, 30)
    $recommended.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $recommended.Tag = [PSCustomObject]@{ List = $list; KeepLookup = $RecommendedKeepLookup }
    $recommended.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag.List
        $recommendedKeepLookup = $sender.Tag.KeepLookup
        $entries = $targetList.Tag
        for ($index = 0; $index -lt $entries.Count; $index++) {
            $entry = $entries[$index]
            $keep = [bool]($entry.Protected -or $recommendedKeepLookup.ContainsKey([string]$entry.Id) -or -not $entry.IsKnown)
            $targetList.SetItemChecked($index, $keep)
        }
    })
    $form.Controls.Add($recommended)

    $clear = New-Object System.Windows.Forms.Button
    $clear.Text = "Clear optional"
    $clear.Location = New-Object System.Drawing.Point(243, 545)
    $clear.Size = New-Object System.Drawing.Size(110, 30)
    $clear.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $clear.Tag = $list
    $clear.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag
        $entries = $targetList.Tag
        for ($index = 0; $index -lt $entries.Count; $index++) {
            if ($entries[$index].IsKnown -and -not $entries[$index].Protected) {
                $targetList.SetItemChecked($index, $false)
            }
        }
    })
    $form.Controls.Add($clear)

    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = "OK"
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ok.Location = New-Object System.Drawing.Point(690, 545)
    $ok.Size = New-Object System.Drawing.Size(85, 30)
    $ok.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
    $form.Controls.Add($ok)

    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = "Cancel"
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $cancel.Location = New-Object System.Drawing.Point(787, 545)
    $cancel.Size = New-Object System.Drawing.Size(85, 30)
    $cancel.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
    $form.Controls.Add($cancel)
    $form.AcceptButton = $ok
    $form.CancelButton = $cancel

    try {
        if ($form.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return $null }

        $keepIds = @()
        $removeIds = @()
        for ($i = 0; $i -lt $Items.Count; $i++) {
            if ($list.GetItemChecked($i)) { $keepIds += [string]$Items[$i].Id }
            elseif (-not $Items[$i].Protected) { $removeIds += [string]$Items[$i].Id }
        }

        $savedProfilePath = $null
        $saveChoice = [System.Windows.Forms.MessageBox]::Show(
            $form,
            "Save this selection as a reusable Windows capability profile?",
            "Save capability profile",
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )
        if ($saveChoice -eq [System.Windows.Forms.DialogResult]::Yes) {
            $saveDialog = New-Object System.Windows.Forms.SaveFileDialog
            $saveDialog.InitialDirectory = $scriptDirectory
            $saveDialog.Filter = "Capability profiles (*.json)|*.json"
            $saveDialog.Title = "Save capability keep profile"
            $saveDialog.FileName = "Capabilities-Custom.json"
            $saveDialog.DefaultExt = "json"
            $saveDialog.AddExtension = $true
            $saveDialog.OverwritePrompt = $true
            try {
                if ($saveDialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                    $savedProfilePath = $saveDialog.FileName
                    $knownIds = @($Items | Where-Object { $_.IsKnown } | ForEach-Object { [string]$_.Id })
                    $keptKnownIds = @($keepIds | Where-Object { $knownIds -contains $_ })
                    $removeAllKnown = ($knownIds.Count -gt 0 -and $keptKnownIds.Count -eq 0)

                    [PSCustomObject]@{
                        SchemaVersion = 1
                        Name = [System.IO.Path]::GetFileNameWithoutExtension($savedProfilePath)
                        Keep = @($keepIds | Sort-Object)
                        Remove = @($removeIds | Sort-Object)
                        RemoveAllKnown = $removeAllKnown
                    } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $savedProfilePath -Encoding UTF8
                }
            }
            finally { $saveDialog.Dispose() }
        }

        return [PSCustomObject]@{
            Keep = @($keepIds)
            Remove = @($removeIds)
            SavedProfilePath = $savedProfilePath
        }
    }
    finally { $form.Dispose() }
}


# Resolve bundled Windows package data files. Repository checkouts use local files;
# standalone script launches cache the data for this run from the package feature branch.
function Resolve-WindowsPackageDataFile {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RelativePath)

    $localPath = Join-Path -Path $scriptDirectory -ChildPath $RelativePath
    if (Test-Path -LiteralPath $localPath -PathType Leaf) {
        return (Get-Item -LiteralPath $localPath).FullName
    }

    $cacheRoot = Join-Path -Path (Join-Path -Path $script:WIDRoot -ChildPath "WindowsPackageData") -ChildPath $runId
    $cachePath = Join-Path -Path $cacheRoot -ChildPath $RelativePath
    $cacheDirectory = Split-Path -Path $cachePath -Parent
    New-Item -ItemType Directory -Path $cacheDirectory -Force -ErrorAction Stop | Out-Null
    $relativeUrlPath = $RelativePath -replace "\\", "/"

    foreach ($ref in @("feature/windows-package-keep-profile", "main")) {
        $url = "https://raw.githubusercontent.com/YAGOPOP/Windows-ISO-Debloater/$ref/$relativeUrlPath"
        $downloadPath = "$cachePath.download"
        try {
            Invoke-WebRequest -Uri $url -OutFile $downloadPath -UseBasicParsing -ErrorAction Stop
            if (-not (Test-Path -LiteralPath $downloadPath -PathType Leaf)) {
                throw "Download completed without creating the expected file."
            }
            Move-Item -LiteralPath $downloadPath -Destination $cachePath -Force -ErrorAction Stop
            Write-Log -msg "Downloaded Windows package data file '$RelativePath' from repository ref '$ref'."
            return $cachePath
        }
        catch {
            Remove-Item -LiteralPath $downloadPath -Force -ErrorAction SilentlyContinue
            Write-Log -msg "Unable to download Windows package data file '$RelativePath' from '$ref': $($_.Exception.Message)"
        }
    }

    throw "Windows package data file '$RelativePath' was not found locally and could not be downloaded."
}

function Resolve-WindowsPackagesMode {
    [CmdletBinding()]
    param([string]$RequestedMode, [string]$ProfilePath)

    if ($RequestedMode) { return $RequestedMode }
    if ($ProfilePath) { return "CustomProfile" }
    if ($noPrompt) { return "Recommended" }

    Write-Host ([Environment]::NewLine + "Windows package selection mode:") -ForegroundColor Cyan
    Write-Host "  [1] Recommended profile (remove known optional Installed packages; preserve unknown packages)"
    Write-Host "  [2] Interactive selection (choose what to keep)"
    Write-Host "  [3] Custom profile (load a JSON keep profile)"
    do {
        $choice = Read-Host "Select mode [1]"
        if ([string]::IsNullOrWhiteSpace($choice) -or $choice -eq "1") { return "Recommended" }
        if ($choice -eq "2") { return "Interactive" }
        if ($choice -eq "3") { return "CustomProfile" }
        Write-Warning "Enter 1, 2, or 3."
    } while ($true)
}

function Select-WindowsPackageProfileFile {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.InitialDirectory = $scriptDirectory
    $dialog.Filter = "Windows package profiles (*.json)|*.json|All files (*.*)|*.*"
    $dialog.Title = "Select Windows package keep profile"
    $dialog.CheckFileExists = $true
    try {
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $dialog.FileName }
        return $null
    }
    finally { $dialog.Dispose() }
}

function Show-WindowsPackageSelectionDialog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object[]]$Items,
        [Parameter(Mandatory = $true)][hashtable]$RecommendedKeepLookup
    )

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "Windows ISO Debloater - Windows package selection"
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
    $form.Size = New-Object System.Drawing.Size(940, 660)
    $form.MinimumSize = New-Object System.Drawing.Size(780, 520)
    $form.ShowInTaskbar = $true

    $description = New-Object System.Windows.Forms.Label
    $description.Location = New-Object System.Drawing.Point(12, 12)
    $description.Size = New-Object System.Drawing.Size(900, 48)
    $description.Text = "Checked packages will be kept. Only catalogued optional packages with Installed records can be removed. Unknown packages and non-Installed package states are always preserved."
    $form.Controls.Add($description)

    $list = New-Object System.Windows.Forms.CheckedListBox
    $list.Location = New-Object System.Drawing.Point(12, 66)
    $list.Size = New-Object System.Drawing.Size(900, 470)
    $list.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $list.CheckOnClick = $true
    $list.IntegralHeight = $false
    $list.Tag = $Items

    for ($i = 0; $i -lt $Items.Count; $i++) {
        $item = $Items[$i]
        $kind = if ($item.Protected) { "PROTECTED" } else { $item.Category }
        $releaseText = if ($item.ReleaseTypes.Count -gt 0) { $item.ReleaseTypes -join ", " } else { "Release type unavailable" }
        $displayText = "{0}  |  {1}  |  {2} Installed record(s)  |  {3}" -f $item.Name, $kind, $item.PackageNames.Count, $releaseText
        [void]$list.Items.Add($displayText)
        $defaultChecked = [bool]($item.Protected -or $RecommendedKeepLookup.ContainsKey([string]$item.Id))
        $list.SetItemChecked($i, $defaultChecked)
    }

    $list.add_ItemCheck({
        param($sender, $eventArgs)
        $entry = $sender.Tag[$eventArgs.Index]
        if ($entry.Protected -and $eventArgs.NewValue -eq [System.Windows.Forms.CheckState]::Unchecked) {
            $eventArgs.NewValue = [System.Windows.Forms.CheckState]::Checked
        }
    })
    $form.Controls.Add($list)

    $keepAll = New-Object System.Windows.Forms.Button
    $keepAll.Text = "Keep all"
    $keepAll.Location = New-Object System.Drawing.Point(12, 548)
    $keepAll.Size = New-Object System.Drawing.Size(100, 30)
    $keepAll.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $keepAll.Tag = $list
    $keepAll.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag
        for ($index = 0; $index -lt $targetList.Items.Count; $index++) { $targetList.SetItemChecked($index, $true) }
    })
    $form.Controls.Add($keepAll)

    $recommended = New-Object System.Windows.Forms.Button
    $recommended.Text = "Recommended"
    $recommended.Location = New-Object System.Drawing.Point(120, 548)
    $recommended.Size = New-Object System.Drawing.Size(115, 30)
    $recommended.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    $recommended.Tag = [PSCustomObject]@{ List = $list; KeepLookup = $RecommendedKeepLookup }
    $recommended.Add_Click({
        param($sender, $eventArgs)
        $targetList = $sender.Tag.List
        $recommendedKeepLookup = $sender.Tag.KeepLookup
        $entries = $targetList.Tag
        for ($index = 0; $index -lt $entries.Count; $index++) {
            $entry = $entries[$index]
            $keep = [bool]($entry.Protected -or $recommendedKeepLookup.ContainsKey([string]$entry.Id))
            $targetList.SetItemChecked($index, $keep)
        }
    })
    $form.Controls.Add($recommended)

    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = "OK"
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ok.Location = New-Object System.Drawing.Point(728, 548)
    $ok.Size = New-Object System.Drawing.Size(85, 30)
    $ok.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
    $form.Controls.Add($ok)

    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = "Cancel"
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $cancel.Location = New-Object System.Drawing.Point(827, 548)
    $cancel.Size = New-Object System.Drawing.Size(85, 30)
    $cancel.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
    $form.Controls.Add($cancel)
    $form.AcceptButton = $ok
    $form.CancelButton = $cancel

    try {
        if ($form.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return $null }

        $keepIds = @()
        for ($i = 0; $i -lt $Items.Count; $i++) {
            if ($list.GetItemChecked($i)) { $keepIds += [string]$Items[$i].Id }
        }

        $savedProfilePath = $null
        $saveChoice = [System.Windows.Forms.MessageBox]::Show(
            $form,
            "Save this selection as a reusable Windows package profile?",
            "Save Windows package profile",
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )
        if ($saveChoice -eq [System.Windows.Forms.DialogResult]::Yes) {
            $saveDialog = New-Object System.Windows.Forms.SaveFileDialog
            $saveDialog.InitialDirectory = $scriptDirectory
            $saveDialog.Filter = "Windows package profiles (*.json)|*.json"
            $saveDialog.Title = "Save Windows package keep profile"
            $saveDialog.FileName = "WindowsPackages-Custom.json"
            $saveDialog.DefaultExt = "json"
            $saveDialog.AddExtension = $true
            $saveDialog.OverwritePrompt = $true
            try {
                if ($saveDialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                    $savedProfilePath = $saveDialog.FileName
                    $knownIds = @($Items | ForEach-Object { [string]$_.Id })
                    $keptKnownIds = @($keepIds | Where-Object { $knownIds -contains $_ })
                    $removeAllKnown = ($knownIds.Count -gt 0 -and $keptKnownIds.Count -eq 0)

                    [PSCustomObject]@{
                        SchemaVersion = 1
                        Name = [System.IO.Path]::GetFileNameWithoutExtension($savedProfilePath)
                        Keep = @($keepIds | Sort-Object)
                        RemoveAllKnown = $removeAllKnown
                    } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $savedProfilePath -Encoding UTF8
                }
            }
            finally { $saveDialog.Dispose() }
        }

        return [PSCustomObject]@{
            Keep = @($keepIds)
            SavedProfilePath = $savedProfilePath
        }
    }
    finally { $form.Dispose() }
}

function Invoke-WindowsPackageRemovalWorkflow {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$MountPath, [string]$Language)

    try {
        Write-Host ([Environment]::NewLine + "[INFO] Inventorying Windows packages...") -ForegroundColor Cyan
        Write-Log -msg "Inventorying Windows packages"

        $allPackages = @(Get-WIDWindowsPackages -MountPath $MountPath)
        $installedPackages = @($allPackages | Where-Object { ([string]$_.PackageState).Trim() -ieq "Installed" })
        $nonInstalledPackages = @($allPackages | Where-Object { ([string]$_.PackageState).Trim() -ine "Installed" })
        Write-Log -msg "Windows package inventory contains $($allPackages.Count) records; $($installedPackages.Count) Installed; $($nonInstalledPackages.Count) in other states."

        if ($allPackages.Count -eq 0) {
            Write-Host "  No Windows package records were returned by DISM." -ForegroundColor Yellow
            Write-Log -msg "Windows package inventory was empty; package removal skipped."
            return
        }

        $catalogPath = Resolve-WindowsPackageDataFile -RelativePath "Data/WindowsPackageCatalog.json"
        $catalogDocument = Get-Content -LiteralPath $catalogPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($catalogDocument.SchemaVersion -ne 1 -or $null -eq $catalogDocument.PSObject.Properties["Packages"]) {
            throw "Unsupported or invalid Windows package catalog schema in '$catalogPath'."
        }

        $catalogById = @{}
        foreach ($catalogItem in @($catalogDocument.Packages)) {
            if ([string]::IsNullOrWhiteSpace([string]$catalogItem.Id) -or
                [string]::IsNullOrWhiteSpace([string]$catalogItem.Name) -or
                $null -eq $catalogItem.NamePatterns -or @($catalogItem.NamePatterns).Count -eq 0) {
                throw "Windows package catalog contains an entry without Id, Name, or NamePatterns."
            }

            $id = [string]$catalogItem.Id
            if ($catalogById.ContainsKey($id)) { throw "Duplicate Windows package catalog Id '$id'." }
            $catalogById[$id] = $catalogItem
        }

        $recommendedProfilePath = Resolve-WindowsPackageDataFile -RelativePath "Profiles/WindowsPackages/Recommended.json"
        $recommendedProfileData = Import-RecommendedKeepProfile -Path $recommendedProfilePath -ProfileType "Windows package" -CatalogById $catalogById

        $groups = @{}
        $unknownInstalled = 0
        $invalidRecords = 0
        $ambiguousInstalled = 0
        $nonInstalledStates = @{}

        foreach ($package in $allPackages) {
            $packageName = [string]$package.PackageName
            $packageState = ([string]$package.PackageState).Trim()
            if ([string]::IsNullOrWhiteSpace($packageName) -or [string]::IsNullOrWhiteSpace($packageState)) {
                $invalidRecords++
                Write-Log -msg "Preserving a Windows package record with missing PackageName or PackageState."
                continue
            }

            if ($packageState -ine "Installed") {
                if (-not $nonInstalledStates.ContainsKey($packageState)) { $nonInstalledStates[$packageState] = 0 }
                $nonInstalledStates[$packageState]++
            }

            $matchedCatalog = @()
            foreach ($catalogItem in @($catalogDocument.Packages)) {
                $matched = $false
                foreach ($patternTemplate in @($catalogItem.NamePatterns)) {
                    $pattern = ([string]$patternTemplate).Replace("{Language}", [string]$Language)
                    if ($packageName -like $pattern) {
                        $matched = $true
                        break
                    }
                }
                if ($matched) { $matchedCatalog += $catalogItem }
            }

            if ($matchedCatalog.Count -gt 1) {
                if ($packageState -ieq "Installed") { $ambiguousInstalled++ }
                Write-Log -msg "Windows package '$packageName' matched multiple catalog entries; preserving it as ambiguous."
                continue
            }
            if ($matchedCatalog.Count -eq 0) {
                if ($packageState -ieq "Installed") { $unknownInstalled++ }
                continue
            }
            if ($packageState -ine "Installed") {
                Write-Log -msg "Preserving catalogued Windows package '$packageName' because its state is '$packageState', not Installed."
                continue
            }

            $catalogItem = $matchedCatalog[0]
            $logicalId = [string]$catalogItem.Id
            if (-not $groups.ContainsKey($logicalId)) {
                $groups[$logicalId] = [PSCustomObject]@{
                    Id = $logicalId
                    Name = [string]$catalogItem.Name
                    Category = if ([string]::IsNullOrWhiteSpace([string]$catalogItem.Category)) { "Other" } else { [string]$catalogItem.Category }
                    Description = [string]$catalogItem.Description
                    IsKnown = $true
                    Protected = [bool]$catalogItem.Protected
                    PackageNames = @()
                    ReleaseTypes = @()
                }
            }

            if ($groups[$logicalId].PackageNames -notcontains $packageName) {
                $groups[$logicalId].PackageNames += $packageName
            }
            $releaseType = [string]$package.ReleaseType
            if (-not [string]::IsNullOrWhiteSpace($releaseType) -and $groups[$logicalId].ReleaseTypes -notcontains $releaseType) {
                $groups[$logicalId].ReleaseTypes += $releaseType
            }
        }

        $stateSummary = @($nonInstalledStates.Keys | Sort-Object | ForEach-Object { "$_=$($nonInstalledStates[$_])" }) -join ", "
        if (-not $stateSummary) { $stateSummary = "none" }

        Write-Host ([Environment]::NewLine + "[INFO] Windows package inventory") -ForegroundColor Cyan
        Write-Host "  Records: $($allPackages.Count); Installed: $($installedPackages.Count); other states: $($nonInstalledPackages.Count) ($stateSummary)" -ForegroundColor DarkGray
        Write-Host "  Unknown Installed records preserved: $unknownInstalled; ambiguous Installed records preserved: $ambiguousInstalled; invalid records preserved: $invalidRecords." -ForegroundColor DarkGray
        Write-Log -msg "Windows package inventory summary: $($allPackages.Count) total; $($installedPackages.Count) Installed; other states: $stateSummary; $unknownInstalled unknown Installed; $ambiguousInstalled ambiguous Installed; $invalidRecords invalid."

        if ($groups.Count -eq 0) {
            Write-Host "  No catalogued Installed Windows packages are eligible for removal." -ForegroundColor Yellow
            Write-Log -msg "No catalogued Installed Windows package groups found; removal skipped."
            return
        }

        $mode = Resolve-WindowsPackagesMode -RequestedMode $WindowsPackagesMode -ProfilePath $WindowsPackagesProfilePath
        $profileName = $mode
        $keepIds = @()

        if ($mode -eq "Interactive") {
            $selectionItems = @($groups.Values | Sort-Object Category, Name)
            $selection = Show-WindowsPackageSelectionDialog -Items $selectionItems -RecommendedKeepLookup $recommendedProfileData.KeepLookup
            if ($null -eq $selection) {
                Write-Host "  Windows package selection cancelled; no packages were removed." -ForegroundColor Yellow
                Write-Log -msg "Interactive Windows package selection cancelled."
                return
            }
            $keepIds = @($selection.Keep)
            if ($selection.SavedProfilePath) {
                Write-Host "  Saved Windows package profile: $($selection.SavedProfilePath)" -ForegroundColor Green
                Write-Log -msg "Saved Windows package profile: $($selection.SavedProfilePath)"
            }
            $profileName = "Interactive selection"
        }
        else {
            if ($mode -eq "Recommended") {
                $profilePath = $recommendedProfileData.Path
            }
            elseif ($mode -eq "CustomProfile") {
                $profilePath = $WindowsPackagesProfilePath
                if (-not $profilePath) { $profilePath = Select-WindowsPackageProfileFile }
                if (-not $profilePath) {
                    Write-Host "  No Windows package profile selected; no packages were removed." -ForegroundColor Yellow
                    Write-Log -msg "Custom Windows package profile selection cancelled."
                    return
                }
                if (-not [System.IO.Path]::IsPathRooted($profilePath)) {
                    $profilePath = Join-Path -Path (Get-Location).Path -ChildPath $profilePath
                }
                $profilePath = (Resolve-Path -LiteralPath $profilePath -ErrorAction Stop).Path
            }
            else {
                throw "Unsupported Windows package mode '$mode'."
            }

            $profile = if ($mode -eq "Recommended") { $recommendedProfileData.Profile } else { Get-Content -LiteralPath $profilePath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop }
            if ($profile.SchemaVersion -ne 1 -or $null -eq $profile.PSObject.Properties["Keep"]) {
                throw "Windows package profile '$profilePath' must use SchemaVersion 1 and contain a Keep array."
            }

            $keepIds = @($profile.Keep | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $availableCatalogIds = @($groups.Values | ForEach-Object { [string]$_.Id } | Sort-Object -Unique)
            $availableKeepIds = @($keepIds | Where-Object { $availableCatalogIds -contains $_ })
            if ($mode -eq "CustomProfile" -and $availableCatalogIds.Count -gt 0 -and $availableKeepIds.Count -eq 0 -and -not [bool]$profile.RemoveAllKnown) {
                throw "Windows package profile keeps no catalogued package present in this image. Add RemoveAllKnown=true to explicitly allow removing every known optional package."
            }

            foreach ($id in $keepIds) {
                if (-not $catalogById.ContainsKey([string]$id)) {
                    throw "Windows package profile contains unknown catalog ID '$id'. Check the ID against Data/WindowsPackageCatalog.json."
                }
            }
            $profileName = if ($profile.Name) { [string]$profile.Name } else { $mode }
        }

        $keepLookup = @{}
        foreach ($id in $keepIds) { $keepLookup[[string]$id] = $true }

        $removalPlan = @()
        $keptCount = 0
        foreach ($group in $groups.Values) {
            $shouldRemove = (-not $keepLookup.ContainsKey([string]$group.Id)) -and (-not $group.Protected)
            if ($shouldRemove) { $removalPlan += $group } else { $keptCount++ }
        }

        $packageInstancesToRemove = 0
        foreach ($group in $removalPlan) { $packageInstancesToRemove += $group.PackageNames.Count }

        Write-Host ([Environment]::NewLine + "[INFO] Windows package profile: $profileName") -ForegroundColor Cyan
        Write-Host "  Plan: keep $keptCount logical packages; remove $($removalPlan.Count) logical packages ($packageInstancesToRemove Installed package records)." -ForegroundColor DarkGray
        Write-Log -msg "Windows package profile '$profileName': $($groups.Count) catalogued Installed logical packages; $keptCount kept; $($removalPlan.Count) selected for removal; $packageInstancesToRemove Installed records."

        if ($removalPlan.Count -eq 0) {
            Write-Host "  No Windows packages are selected for removal." -ForegroundColor Green
            Write-Log -msg "Windows package removal plan is empty."
            return
        }

        Write-Host ([Environment]::NewLine + "  Windows package removal preview:") -ForegroundColor Yellow
        foreach ($group in @($removalPlan | Sort-Object Category, Name)) {
            $releaseText = if ($group.ReleaseTypes.Count -gt 0) { $group.ReleaseTypes -join ", " } else { "Release type unavailable" }
            Write-Host ("    - {0} ({1} Installed record(s); {2})" -f $group.Name, $group.PackageNames.Count, $releaseText)
        }

        if (-not $noPrompt) {
            $confirm = Get-Confirmation -Question "Apply this Windows package removal plan?" -DefaultValue $true -Description "$($removalPlan.Count) logical packages / $packageInstancesToRemove Installed records will be removed"
            if (-not $confirm) {
                Write-Host "  Windows package removal skipped by user." -ForegroundColor Yellow
                Write-Log -msg "Windows package removal plan declined by user."
                return
            }
        }

        $removedGroups = 0
        $partialGroups = 0
        $failedGroups = 0
        $removedRecords = 0
        $failedRecords = 0
        $orderedPlan = @($removalPlan | Sort-Object Category, Name)

        for ($index = 0; $index -lt $orderedPlan.Count; $index++) {
            $group = $orderedPlan[$index]
            $counter = "[{0}/{1}]" -f ($index + 1), $orderedPlan.Count
            Write-Host ("  {0} {1}" -f $counter, $group.Name) -NoNewline

            $groupFailures = 0
            $lastFailureMessage = $null
            foreach ($packageName in @($group.PackageNames | Sort-Object)) {
                try {
                    Remove-WIDWindowsPackage -MountPath $MountPath -PackageName $packageName -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
                    $removedRecords++
                    Write-Log -msg "Removed Windows package '$($group.Name)' (internal identity '$packageName')."
                }
                catch {
                    $groupFailures++
                    $failedRecords++
                    $lastFailureMessage = $_.Exception.Message
                    Write-Log -msg "Failed to remove Windows package '$($group.Name)' (internal identity '$packageName'): $lastFailureMessage"
                }
            }

            if ($groupFailures -eq 0) {
                $removedGroups++
                Write-Host " [REMOVED]" -ForegroundColor Green
            }
            elseif ($groupFailures -lt $group.PackageNames.Count) {
                $partialGroups++
                $shortFailure = ($lastFailureMessage -replace '\s+', ' ').Trim()
                if ($shortFailure.Length -gt 110) { $shortFailure = $shortFailure.Substring(0, 107) + "..." }
                Write-Host (" [PARTIAL: {0}]" -f $shortFailure) -ForegroundColor Yellow
            }
            else {
                $failedGroups++
                $shortFailure = ($lastFailureMessage -replace '\s+', ' ').Trim()
                if ($shortFailure.Length -gt 110) { $shortFailure = $shortFailure.Substring(0, 107) + "..." }
                Write-Host (" [FAILED: {0}]" -f $shortFailure) -ForegroundColor Red
            }
        }

        Write-Host ([Environment]::NewLine + ("[INFO] Windows package result: {0} groups removed; {1} partial; {2} failed; {3} package records removed; {4} failed." -f $removedGroups, $partialGroups, $failedGroups, $removedRecords, $failedRecords)) -ForegroundColor Cyan
        Write-Log -msg "Windows package removal summary: $removedGroups groups removed; $partialGroups partial; $failedGroups failed; $removedRecords records removed; $failedRecords records failed."
        return
    }
    catch {
        Write-Host "[ERROR] Windows package workflow failed; package removal was not completed: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -msg "Windows package workflow failed: $($_.Exception.Message)"
        return
    }
}


function Invoke-CapabilityRemovalWorkflow {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$MountPath, [string]$Language)

    try {
        Write-Host ([Environment]::NewLine + "[INFO] Inventorying installed Windows capabilities...") -ForegroundColor Cyan
        Write-Log -msg "Inventorying Windows capabilities"

        $allCapabilities = @(Get-WIDWindowsCapabilities -MountPath $MountPath)
        $inventory = @($allCapabilities | Where-Object { [string]$_.State -eq "Installed" })
        $notInstalledCount = $allCapabilities.Count - $inventory.Count
        Write-Log -msg "Windows capability inventory contains $($allCapabilities.Count) records; $($inventory.Count) installed; $notInstalledCount not installed."

        if ($inventory.Count -eq 0) {
            Write-Host "  No installed Windows capabilities were found." -ForegroundColor Yellow
            Write-Log -msg "No installed capabilities found; capability removal skipped."
            return
        }

        $catalogPath = Resolve-CapabilityDataFile -RelativePath "Data/CapabilityCatalog.json"
        $catalogDocument = Get-Content -LiteralPath $catalogPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($catalogDocument.SchemaVersion -ne 1 -or $null -eq $catalogDocument.Capabilities) {
            throw "Unsupported or invalid capability catalog schema in '$catalogPath'."
        }

        $catalogById = @{}
        foreach ($catalogItem in @($catalogDocument.Capabilities)) {
            if ([string]::IsNullOrWhiteSpace([string]$catalogItem.Id) -or
                [string]::IsNullOrWhiteSpace([string]$catalogItem.Name) -or
                $null -eq $catalogItem.NamePatterns -or @($catalogItem.NamePatterns).Count -eq 0) {
                throw "Capability catalog contains an entry without Id, Name, or NamePatterns."
            }

            $id = [string]$catalogItem.Id
            if ($catalogById.ContainsKey($id)) { throw "Duplicate capability catalog Id '$id'." }
            $catalogById[$id] = $catalogItem
        }

        $recommendedProfilePath = Resolve-CapabilityDataFile -RelativePath "Profiles/Capabilities/Recommended.json"
        $recommendedProfileData = Import-RecommendedKeepProfile -Path $recommendedProfilePath -ProfileType "Windows capability" -CatalogById $catalogById

        $groups = @{}
        $invalidRecords = 0
        $ambiguousRecords = 0
        foreach ($capability in $inventory) {
            $capabilityName = [string]$capability.Name
            if ([string]::IsNullOrWhiteSpace($capabilityName)) {
                $invalidRecords++
                Write-Log -msg "Preserving an installed capability record with a missing Name."
                continue
            }

            $matchedCatalog = @()
            foreach ($catalogItem in @($catalogDocument.Capabilities)) {
                $matched = $false
                foreach ($patternTemplate in @($catalogItem.NamePatterns)) {
                    $pattern = ([string]$patternTemplate).Replace("{Language}", [string]$Language)
                    if ($capabilityName -like $pattern) {
                        $matched = $true
                        break
                    }
                }
                if ($matched) { $matchedCatalog += $catalogItem }
            }

            if ($matchedCatalog.Count -gt 1) {
                $ambiguousRecords++
                Write-Log -msg "Capability '$capabilityName' matched multiple catalog entries; preserving it as unknown."
                $catalogItem = $null
            }
            elseif ($matchedCatalog.Count -eq 1) {
                $catalogItem = $matchedCatalog[0]
            }
            else {
                $catalogItem = $null
            }

            if ($catalogItem) {
                $logicalId = [string]$catalogItem.Id
                $friendlyName = [string]$catalogItem.Name
                $category = [string]$catalogItem.Category
                $isKnown = $true
                $protected = [bool]$catalogItem.Protected
            }
            else {
                $logicalId = "capability:$capabilityName"
                $actualDisplayName = [string]$capability.DisplayName
                if ([string]::IsNullOrWhiteSpace($actualDisplayName)) { $actualDisplayName = $capabilityName }
                $friendlyName = $actualDisplayName
                $category = "Unknown"
                $isKnown = $false
                $protected = $false
            }

            if (-not $groups.ContainsKey($logicalId)) {
                $resolvedCategory = if ([string]::IsNullOrWhiteSpace($category)) { "Other" } else { $category }
                $groups[$logicalId] = [PSCustomObject]@{
                    Id = $logicalId
                    Name = $friendlyName
                    DisplayName = $capabilityName
                    Category = $resolvedCategory
                    IsKnown = $isKnown
                    Protected = $protected
                    CapabilityNames = @()
                }
            }

            if ($groups[$logicalId].CapabilityNames -notcontains $capabilityName) {
                $groups[$logicalId].CapabilityNames += $capabilityName
            }
        }

        if ($groups.Count -eq 0) {
            Write-Host "  No installed capability records with usable identifiers were found; nothing will be removed." -ForegroundColor Yellow
            Write-Log -msg "No installed capabilities with usable Name values; capability removal skipped."
            return
        }

        $mode = Resolve-CapabilitiesMode -RequestedMode $CapabilitiesMode -ProfilePath $CapabilitiesProfilePath
        $profileName = $mode
        $keepIds = @()
        $removeIds = @()

        if ($mode -eq "Interactive") {
            $selectionItems = @($groups.Values | Sort-Object Category, Name)
            $selection = Show-CapabilitiesSelectionDialog -Items $selectionItems -RecommendedKeepLookup $recommendedProfileData.KeepLookup
            if ($null -eq $selection) {
                Write-Host "  Capability selection cancelled; no capabilities were removed." -ForegroundColor Yellow
                Write-Log -msg "Interactive capability selection cancelled."
                return
            }
            $keepIds = @($selection.Keep)
            $removeIds = @($selection.Remove)
            if ($selection.SavedProfilePath) {
                Write-Host "  Saved capability profile: $($selection.SavedProfilePath)" -ForegroundColor Green
                Write-Log -msg "Saved capability profile: $($selection.SavedProfilePath)"
            }
            $profileName = "Interactive selection"
        }
        else {
            if ($mode -eq "Recommended") {
                $profilePath = $recommendedProfileData.Path
            }
            elseif ($mode -eq "CustomProfile") {
                $profilePath = $CapabilitiesProfilePath
                if (-not $profilePath) { $profilePath = Select-CapabilitiesProfileFile }
                if (-not $profilePath) {
                    Write-Host "  No capability profile selected; no capabilities were removed." -ForegroundColor Yellow
                    Write-Log -msg "Custom capability profile selection cancelled."
                    return
                }
                if (-not [System.IO.Path]::IsPathRooted($profilePath)) {
                    $profilePath = Join-Path -Path (Get-Location).Path -ChildPath $profilePath
                }
                $profilePath = (Resolve-Path -LiteralPath $profilePath -ErrorAction Stop).Path
            }
            else { throw "Unsupported capabilities mode '$mode'." }

            $profile = if ($mode -eq "Recommended") { $recommendedProfileData.Profile } else { Get-Content -LiteralPath $profilePath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop }
            if ($profile.SchemaVersion -ne 1 -or $null -eq $profile.PSObject.Properties["Keep"]) {
                throw "Capability profile '$profilePath' must use SchemaVersion 1 and contain a Keep array."
            }

            $keepIds = @($profile.Keep | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $availableCatalogIds = @($groups.Values | Where-Object { $_.IsKnown } | ForEach-Object { [string]$_.Id } | Sort-Object -Unique)
            $availableCatalogKeepIds = @($keepIds | Where-Object { $availableCatalogIds -contains $_ })
            if ($mode -eq "CustomProfile" -and $availableCatalogIds.Count -gt 0 -and $availableCatalogKeepIds.Count -eq 0 -and -not [bool]$profile.RemoveAllKnown) {
                throw "Capability profile keeps no catalogued capability present in this image. Add RemoveAllKnown=true to explicitly allow removing every known optional capability."
            }

            if ($null -ne $profile.Remove) {
                $removeIds = @($profile.Remove | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            }

            foreach ($id in @($keepIds) + @($removeIds)) {
                if (-not $catalogById.ContainsKey([string]$id) -and [string]$id -notmatch '^capability:.+') {
                    throw "Capability profile contains unknown catalog ID '$id'. Check the ID against Data/CapabilityCatalog.json."
                }
            }

            $profileName = if ($profile.Name) { [string]$profile.Name } else { $mode }
            $keepLookupCheck = @{}
            foreach ($id in $keepIds) { $keepLookupCheck[[string]$id] = $true }
            foreach ($id in $removeIds) {
                if ($keepLookupCheck.ContainsKey([string]$id)) {
                    throw "Capability profile lists '$id' in both Keep and Remove."
                }
            }
        }

        $keepLookup = @{}
        foreach ($id in $keepIds) { $keepLookup[[string]$id] = $true }
        $removeLookup = @{}
        foreach ($id in $removeIds) { $removeLookup[[string]$id] = $true }

        $removalPlan = @()
        $keptCount = 0
        $unknownCount = 0
        foreach ($group in $groups.Values) {
            if (-not $group.IsKnown) { $unknownCount++ }

            if ($group.Protected) {
                $shouldRemove = $false
                if ($removeLookup.ContainsKey([string]$group.Id)) {
                    Write-Log -msg "Ignoring removal request for protected capability '$($group.Name)'."
                }
            }
            elseif ($group.IsKnown) {
                $shouldRemove = -not $keepLookup.ContainsKey([string]$group.Id)
            }
            else {
                $shouldRemove = $removeLookup.ContainsKey([string]$group.Id)
            }

            if ($shouldRemove) { $removalPlan += $group } else { $keptCount++ }
        }

        $capabilityInstancesToRemove = 0
        foreach ($group in $removalPlan) { $capabilityInstancesToRemove += $group.CapabilityNames.Count }

        Write-Host ([Environment]::NewLine + "[INFO] Windows capability profile: $profileName") -ForegroundColor Cyan
        Write-Host "  Inventory: $($allCapabilities.Count) capability records; $($inventory.Count) installed; $($groups.Count) logical capabilities; $unknownCount unknown; $invalidRecords invalid; $ambiguousRecords ambiguous (preserved)." -ForegroundColor DarkGray
        Write-Host "  Plan: keep $keptCount capabilities; remove $($removalPlan.Count) capabilities ($capabilityInstancesToRemove installed records)." -ForegroundColor DarkGray
        Write-Log -msg "Capability profile '$profileName': $($groups.Count) logical capabilities; $keptCount kept; $($removalPlan.Count) selected for removal; $unknownCount unknown; $invalidRecords invalid; $ambiguousRecords ambiguous."

        if ($removalPlan.Count -eq 0) {
            Write-Host "  No Windows capabilities are selected for removal." -ForegroundColor Green
            Write-Log -msg "Capability removal plan is empty."
            return
        }

        Write-Host ([Environment]::NewLine + "  Capability removal preview:") -ForegroundColor Yellow
        foreach ($group in @($removalPlan | Sort-Object Category, Name)) {
            Write-Host ("    - {0} ({1} installed capability records)" -f $group.Name, $group.CapabilityNames.Count)
        }

        if (-not $noPrompt) {
            $confirm = Get-Confirmation -Question "Apply this Windows capability removal plan?" -DefaultValue $true -Description "$($removalPlan.Count) capabilities will be removed"
            if (-not $confirm) {
                Write-Host "  Capability removal skipped by user." -ForegroundColor Yellow
                Write-Log -msg "Capability removal plan declined by user."
                return
            }
        }

        $removedCapabilities = 0
        $failedCapabilities = 0
        $removedRecords = 0
        $failedRecords = 0
        $orderedPlan = @($removalPlan | Sort-Object Category, Name)
        for ($index = 0; $index -lt $orderedPlan.Count; $index++) {
            $group = $orderedPlan[$index]
            $counter = "[{0}/{1}]" -f ($index + 1), $orderedPlan.Count
            Write-Host ("  {0} {1}" -f $counter, $group.Name) -NoNewline

            $groupFailures = 0
            foreach ($capabilityName in $group.CapabilityNames) {
                try {
                    Remove-WIDWindowsCapability -MountPath $MountPath -CapabilityName $capabilityName -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
                    $removedRecords++
                    Write-Log -msg "Removed capability '$($group.Name)' (internal capability identifier '$capabilityName')."
                }
                catch {
                    $groupFailures++
                    $failedRecords++
                    Write-Log -msg "Failed to remove capability '$($group.Name)' (internal capability identifier '$capabilityName'): $($_.Exception.Message)"
                }
            }

            if ($groupFailures -eq 0) {
                $removedCapabilities++
                Write-Host " [REMOVED]" -ForegroundColor Green
            }
            elseif ($groupFailures -lt $group.CapabilityNames.Count) {
                $failedCapabilities++
                Write-Host " [PARTIAL]" -ForegroundColor Yellow
            }
            else {
                $failedCapabilities++
                Write-Host " [FAILED]" -ForegroundColor Red
            }
        }

        Write-Host ([Environment]::NewLine + ("[INFO] Capability result: {0} capabilities removed/partially removed; {1} failed; {2} records removed; {3} records failed." -f $removedCapabilities, $failedCapabilities, $removedRecords, $failedRecords)) -ForegroundColor Cyan
        Write-Log -msg "Capability removal summary: $removedCapabilities groups fully removed; $failedCapabilities groups had failures; $removedRecords records removed; $failedRecords records failed."
        return
    }
    catch {
        Write-Host "[ERROR] Capability workflow failed; capability removal was not completed: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -msg "Capability workflow failed: $($_.Exception.Message)"
        return
    }
}


# Remove AppX applications using an inventory-driven keep profile.
if ($DoAppxRemove) {
    Invoke-AppxRemovalWorkflow -MountPath $installMountDir 
} else {
    Write-Log -msg "Skipped AppX removal"
}

# Remove Windows capabilities using their independent inventory/catalog/profile workflow.
if ($DoCapabilitiesRemove) {
    Invoke-CapabilityRemovalWorkflow -MountPath $installMountDir -Language $langCode 
} else {
    Write-Log -msg "Skipped Windows capability removal"
}

# Windows Packages use their own inventory/catalog/keep-profile workflow.
if ($DoWindowsPackagesRemove) {
    Invoke-WindowsPackageRemovalWorkflow -MountPath $installMountDir -Language $langCode 
} else {
    Write-Log -msg "Skipped Windows package removal"
}


# Remove AI components
if ($buildNumber -ge 22000) {
    if ($DoAIRemove) {
        Write-Host ("`n[INFO] Removing AI components...") -ForegroundColor Cyan
        Write-Log -msg "Removing AI components"

        # Remove AI Packages
        # AI-related provisioned packages (case-insensitive alphabetical order).
        $AIpatterns = @(
            "Microsoft.Copilot*",
            "Microsoft.Edge.GameAssist*",
            "Microsoft.Office.ActionsServer*",
            "Microsoft.Windows.Ai.Copilot.Provider*",
            "Microsoft.Windows.Copilot*",
            "Microsoft.WritingAssistant*",
            "MicrosoftWindows.Client.AIX*",
            "MicrosoftWindows.Client.CoPilot*",
            "MicrosoftWindows.Client.CoreAI*"
        )
        Write-Host "  - Removing Provisioned AI packages..." -ForegroundColor DarkGray
        Write-Log -msg "Removing Provisioned AI packages"

        # Enumerate provisioned AppX packages once, then match every AI pattern
        # against the same object inventory.
        $aiInventoryAvailable = $true
        try {
            $aiInventory = @(Get-WIDProvisionedAppxPackages -MountPath $installMountDir)
            Write-Log -msg "Enumerated $($aiInventory.Count) provisioned AppX objects for AI component matching."
        }
        catch {
            $aiInventoryAvailable = $false
            Write-Log -msg "Failed to enumerate provisioned AppX packages for AI removal: $($_.Exception.Message)"
            Write-Host "  [ERROR] Unable to enumerate provisioned AI packages; package removal skipped." -ForegroundColor Red
        }

        if ($aiInventoryAvailable) {
            $aiPatternResults = @()
            $aiCandidates = @{}

            for ($i = 0; $i -lt $AIpatterns.Count; $i++) {
                $pattern = $AIpatterns[$i]
                $matchedPackages = @(
                    $aiInventory | Where-Object {
                        $null -ne $_.PackageName -and $_.PackageName -like $pattern
                    }
                )

                $aiPatternResults += [PSCustomObject]@{
                    Pattern = $pattern
                    Matches = $matchedPackages.Count
                    Removed = 0
                    Failed = 0
                }

                foreach ($package in $matchedPackages) {
                    $packageName = [string]$package.PackageName
                    if ([string]::IsNullOrWhiteSpace($packageName)) {
                        continue
                    }

                    if (-not $aiCandidates.ContainsKey($packageName)) {
                        $aiCandidates[$packageName] = [PSCustomObject]@{
                            Package = $package
                            Name = $packageName
                            PatternIndexes = @()
                        }
                    }

                    $candidate = $aiCandidates[$packageName]
                    if ($candidate.PatternIndexes -notcontains $i) {
                        $candidate.PatternIndexes += $i
                    }
                }
            }

            $aiRemoved = 0
            $aiFailed = 0

            foreach ($candidate in $aiCandidates.Values) {
                try {
                    Remove-WIDProvisionedAppxPackage -MountPath $installMountDir -PackageName $candidate.Name -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM

                    $aiRemoved++
                    foreach ($patternIndex in $candidate.PatternIndexes) {
                        $aiPatternResults[$patternIndex].Removed++
                    }
                }
                catch {
                    $aiFailed++
                    Write-Log -msg "Removing provisioned AI package '$($candidate.Name)' failed: $($_.Exception.Message)"
                    foreach ($patternIndex in $candidate.PatternIndexes) {
                        $aiPatternResults[$patternIndex].Failed++
                    }
                }
            }

            for ($i = 0; $i -lt $aiPatternResults.Count; $i++) {
                $result = $aiPatternResults[$i]
                if ($result.Matches -eq 0) {
                    Write-Log -msg "AI package pattern not found: $($result.Pattern)"
                }
                elseif ($result.Failed -gt 0) {
                    Write-Log -msg "AI package pattern '$($result.Pattern)': $($result.Removed) removed, $($result.Failed) failed."
                }
                else {
                    Write-Log -msg "AI package pattern '$($result.Pattern)': $($result.Removed) removed."
                }
            }

            $aiAbsentPatterns = @($aiPatternResults | Where-Object { $_.Matches -eq 0 }).Count
            Write-Log -msg "AI AppX summary: $($aiInventory.Count) objects enumerated; $($aiCandidates.Count) unique matches; $aiRemoved removed; $aiFailed failed; $aiAbsentPatterns patterns not found."
        }
        # Modifying reg keys
        Write-Host "  - Tweaking registry..." -ForegroundColor DarkGray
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
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint" /v "DisableImageCreator" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint" /v "DisableGenerativeFill" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint" /v "DisableGenerativeErase" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint" /v "DisableRemoveBackground" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Disable AI in other apps
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\AppPrivacy" /v "LetAppsAccessSystemAIModels" /t REG_DWORD /d "2" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\AppPrivacy" /v "LetAppsAccessGenerativeAI" /t REG_DWORD /d "2" /f 2>&1 | Write-Log
            # Disable AI access
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\generativeAI" /v "Value" /t REG_SZ /d "Deny" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\systemAIModels" /v "Value" /t REG_SZ /d "Deny" /f 2>&1 | Write-Log
            # Disable AI in Edge
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "HubsSidebarEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "CopilotPageContext" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "CopilotCDPPageContext" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "EdgeHistoryAISearchEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "BuiltInAIAPIsEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "AIGenThemesEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Edge" /v "ShareBrowsingHistoryWithCopilotSearchAllowed" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            # Disable AI in Search
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "DisableClickToDo" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Disable WSAIFabricSvc directly in the offline SYSTEM hive using reg.exe only.
            # Check every stored control set, including LastKnownGood.
            $controlSetQuery = & reg.exe query "HKLM\zSYSTEM" 2>&1
            $controlSetQueryExitCode = $LASTEXITCODE
            $controlSetQuery | Write-Log

            if ($controlSetQueryExitCode -ne 0) {
                throw "Failed to enumerate control sets in the offline SYSTEM hive (reg.exe exit code $controlSetQueryExitCode)."
            }

            $offlineControlSetNames = @(
                foreach ($line in $controlSetQuery) {
                    if ([string]$line -match '^HKEY_LOCAL_MACHINE\\zSYSTEM\\(ControlSet[0-9]{3})$') {
                        $Matches[1]
                    }
                }
            )

            if ($offlineControlSetNames.Count -eq 0) {
                throw "No ControlSet### keys were found in the offline SYSTEM hive."
            }

            $wsaifabricControlSets = @(
                foreach ($controlSetName in $offlineControlSetNames) {
                    $servicesKey = "HKLM\zSYSTEM\$controlSetName\Services"
                    $servicesQuery = & reg.exe query $servicesKey /s /f "WSAIFabricSvc" /k /e 2>&1
                    $servicesQueryExitCode = $LASTEXITCODE
                    $servicesQuery | Write-Log

                    if ($servicesQueryExitCode -eq 0) {
                        foreach ($line in $servicesQuery) {
                            if ([string]$line -match '^HKEY_LOCAL_MACHINE\\zSYSTEM\\ControlSet[0-9]{3}\\Services\\WSAIFabricSvc$') {
                                $controlSetName
                                break
                            }
                        }
                    }
                    elseif ($servicesQueryExitCode -ne 1) {
                        throw "Failed to search services in $controlSetName (reg.exe exit code $servicesQueryExitCode)."
                    }
                }
            )

            if ($wsaifabricControlSets.Count -eq 0) {
                Write-Log -msg "WSAIFabricSvc was not present in the offline SYSTEM hive; no service change was needed."
            }
            else {
                foreach ($controlSetName in $wsaifabricControlSets) {
                    $serviceKey = "HKLM\zSYSTEM\$controlSetName\Services\WSAIFabricSvc"
                    $regOutput = & reg.exe add $serviceKey /v Start /t REG_DWORD /d 4 /f 2>&1
                    $regExitCode = $LASTEXITCODE
                    $regOutput | Write-Log

                    if ($regExitCode -ne 0) {
                        throw "Failed to disable WSAIFabricSvc in $controlSetName (reg.exe exit code $regExitCode)."
                    }

                    Write-Log -msg "Disabled WSAIFabricSvc in offline SYSTEM hive: $controlSetName"
                }
            }
            # Hide AI components from Settings
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v "SettingsPageVisibility" /t REG_SZ /d "hide:aicomponents" /f 2>&1 | Write-Log
            # Disable AI from Explorer
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\WindowsCopilot" /v "AllowCopilotRuntime" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "ShowCopilotButton" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband\AuxilliaryPins" /v "CopilotPWAPin" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband\AuxilliaryPins" /v "RecallPin" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            # Prevent Copilot PWA from auto-reinstalling
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Explorer\AutoInstalledPWAs" /v "CopilotPWAPreinstallCompleted" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Block Copilot background access
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications\Microsoft.Copilot_8wekyb3d8bbwe" /v "Disabled" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications\Microsoft.Copilot_8wekyb3d8bbwe" /v "DisabledByUser" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Remove Ask Copilot from right-click context menu
            reg add "HKLM\zNTUSER\SOFTWARE\Microsoft\Windows\CurrentVersion\Shell Extensions\Blocked" /v "{CB3B0003-8088-4EDE-8769-8B354AB2FF8C}" /t REG_SZ /d "Ask Copilot" /f 2>&1 | Write-Log
            # Prevent Copilot from auto-opening on large screens
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Notifications\Settings" /v "AutoOpenCopilotLargeScreens" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            # Prevent Copilot Appx from reinstalling via store policy
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Appx\RemoveDefaultMicrosoftStorePackages" /v "Enabled" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Appx\RemoveDefaultMicrosoftStorePackages\Microsoft.Copilot_8wekyb3d8bbwe" /v "RemovePackage" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            # Disable Copilot in Microsoft Office apps
            reg add "HKLM\zNTUSER\Software\Microsoft\Office\16.0\Word\Options" /v "EnableCopilot" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Office\16.0\Excel\Options" /v "EnableCopilot" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Office\16.0\OneNote\Options\Copilot" /v "CopilotEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\office\16.0\common\privacy" /v "controllerconnectedservicesenabled" /t REG_DWORD /d "2" /f 2>&1 | Write-Log
            # Disable Copilot and Recall system-wide
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsCopilot" /v "TurnOffWindowsCopilot" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "DisableAIDataAnalysis" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "AllowRecallEnablement" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "TurnOffSavingSnapshots" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsAI" /v "DisableSettingsAgent" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\Shell\Copilot" /v "IsCopilotAvailable" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\Shell\Copilot" /v "CopilotDisabledReason" /t REG_SZ /d "FeatureIsDisabled" /f 2>&1 | Write-Log
            # Disable Copilot and Recall for New Users
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsCopilot" /v "TurnOffWindowsCopilot" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "DisableAIDataAnalysis" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "AllowRecallEnablement" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "TurnOffSavingSnapshots" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "DisableSettingsAgent" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Policies\Microsoft\Windows\WindowsAI" /v "DisableClickToDo" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\Shell\Copilot" /v "IsCopilotAvailable" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
            reg add "HKLM\zNTUSER\Software\Microsoft\Windows\Shell\Copilot" /v "CopilotDisabledReason" /t REG_SZ /d "FeatureIsDisabled" /f 2>&1 | Write-Log
            # Disable Recall on first logon
            reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce" /v "DisableRecall" /t REG_SZ /d "dism.exe /online /disable-feature /FeatureName:recall" /f 2>&1 | Write-Log
        }
        catch {
            Write-Log -msg "Error modifying registry: $_"
        }
        finally {
            # Always unload registry hives regardless of errors
            reg unload HKLM\zSOFTWARE 2>&1 | Write-Log
            reg unload HKLM\zSYSTEM 2>&1 | Write-Log
            reg unload HKLM\zNTUSER 2>&1 | Write-Log
        }
        Write-Host ("[OK] AI Components removed") -ForegroundColor Green
        Write-Log -msg "AI Components removal completed"
    } else {
        Write-Log -msg "AI Components removal skipped"
    }
}

# Registry Tweaks
Write-Host ("`n[INFO] Loading Registry...") -ForegroundColor Cyan
Write-Log -msg "Loading registry"
reg load HKLM\zCOMPONENTS "$installMountDir\Windows\System32\config\COMPONENTS" 2>&1 | Write-Log
reg load HKLM\zDEFAULT "$installMountDir\Windows\System32\config\default" 2>&1 | Write-Log
reg load HKLM\zNTUSER "$installMountDir\Users\Default\ntuser.dat" 2>&1 | Write-Log
reg load HKLM\zSOFTWARE "$installMountDir\Windows\System32\config\SOFTWARE" 2>&1 | Write-Log
reg load HKLM\zSYSTEM "$installMountDir\Windows\System32\config\SYSTEM" 2>&1 | Write-Log

Write-Host ("[OK] Registry loaded") -ForegroundColor Green

# Modify registry settings
# Keep status alignment independent from package inventory and profiles.
$statusColumn = 88
Write-Host ("`n[INFO] Performing Registry Tweaks...") -ForegroundColor Cyan
Write-Log -msg "Performing Registry Tweaks"

# Disable Sponsored Apps
Write-Host -NoNewline ("  Disabling Sponsored Apps".PadRight($statusColumn))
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
reg delete "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\Subscriptions" /f 2>&1 | Write-Log
reg delete "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SuggestedApps" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Disable Telemetry
Write-Host -NoNewline ("  Disabling Telemetry".PadRight($statusColumn))
Write-Log -msg "Disabling Telemetry"
# Diagnostic data off (0) is supported on Enterprise, Education, and Server editions only.
# Read EditionID from the offline SOFTWARE hive of the image currently being modified.
$telemetryLevel = 1
try {
    $editionId = (Get-ItemProperty -LiteralPath 'Registry::HKEY_LOCAL_MACHINE\zSOFTWARE\Microsoft\Windows NT\CurrentVersion' -Name 'EditionID' -ErrorAction Stop).EditionID
    if ([string]::IsNullOrWhiteSpace([string]$editionId)) {
        throw "EditionID is empty in the mounted Windows image."
    }

    if ([string]$editionId -match '^(Enterprise|Education|Server)') {
        $telemetryLevel = 0
    }

    Write-Log -msg "Mounted image EditionID: $editionId; AllowTelemetry: $telemetryLevel"
}
catch {
    # Use Required diagnostic data if the edition cannot be identified safely.
    $telemetryLevel = 1
    Write-Log -msg "Could not read mounted image EditionID; defaulting AllowTelemetry to 1. Error: $($_.Exception.Message)"
}
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\DataCollection" /v "AllowTelemetry" /t REG_DWORD /d "$telemetryLevel" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Personalization\Settings" /v "AcceptedPrivacyPolicy" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Privacy" /v "TailoredExperiencesWithDiagnosticDataEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy" /v "HasAccepted" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\InputPersonalization" /v "RestrictImplicitInkCollection" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\InputPersonalization" /v "RestrictImplicitTextCollection" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\InputPersonalization\TrainedDataStore" /v "HarvestContacts" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" /v "Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zSYSTEM\ControlSet001\Services\dmwappushservice" /v "Start" /t REG_DWORD /d "4" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\DataCollection" /v "DisableTelemetryOptInSettingsUx" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Disable Mouse Acceleration
Write-Host -NoNewline ("  Disabling Mouse Acceleration".PadRight($statusColumn))
Write-Log -msg "Disabling Mouse Acceleration"
reg add "HKLM\zNTUSER\Control Panel\Mouse" /v "MouseSpeed" /t REG_SZ /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Control Panel\Mouse" /v "MouseThreshold1" /t REG_SZ /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\Control Panel\Mouse" /v "MouseThreshold2" /t REG_SZ /d "0" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Disable Meet Now icon
Write-Host -NoNewline ("  Disabling Meet".PadRight($statusColumn))
Write-Log -msg "Disabling Meet"
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v "HideSCAMeetNow" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v "AllowOnlineTips" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Limit advertising personalization and consumer suggestions
Write-Host -NoNewline ("  Disabling Ads and Stuffs".PadRight($statusColumn))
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
# Prevent the legacy Windows Mail app from running.
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Windows Mail" /v "PreventRun" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Disable automatic Windows Update when selected.
if ($DoDisableAutoUpdate) {
    Write-Host -NoNewline ("  Disabling automatic Windows Updates".PadRight($statusColumn))
    Write-Log -msg "Disabling automatic Windows Updates"
    reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" /v "NoAutoUpdate" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
    Write-Host "[DONE]" -ForegroundColor Green
}
else {
    Write-Log -msg "Automatic Windows Update policy was not modified"
}

# Prevent automatic Device Encryption when explicitly selected in the main menu.
if ($DoDisableDeviceEncryption) {
    Write-Host -NoNewline ("  Preventing automatic Device Encryption".PadRight($statusColumn))
    Write-Log -msg "Preventing automatic Device Encryption"
    reg add "HKLM\zSYSTEM\ControlSet001\Control\BitLocker" /v "PreventDeviceEncryption" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
    Write-Host "[DONE]" -ForegroundColor Green
}
else {
    Write-Log -msg "Automatic Device Encryption policy was not modified"
}

# Apply OneDrive sync restrictions; OneDrive itself is not uninstalled.
Write-Host -NoNewline ("  Restricting OneDrive sync and folder backup".PadRight($statusColumn))
Write-Log -msg "Applying OneDrive sync restrictions"
reg delete "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\Run" /v "OneDriveSetup" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\OneDrive" /v "DisableLibrariesDefaultSaveToOneDrive" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\OneDrive" /v "DisableFileSyncNGSC" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\OneDrive" /v "KFMBlockOptIn" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Disable GameDVR capture and related recording services
Write-Host -NoNewline ("  Disabling GameDVR and Components".PadRight($statusColumn))
Write-Log -msg "Disabling GameDVR and Components"
reg add "HKLM\zNTUSER\Software\Microsoft\Windows\CurrentVersion\GameDVR" /v "AppCaptureEnabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zNTUSER\System\GameConfigStore" /v "GameDVR_Enabled" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\GameDVR" /v "AllowGameDVR" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
reg add "HKLM\zSYSTEM\ControlSet001\Services\BcastDVRUserService" /v "Start" /t REG_DWORD /d 4 /f 2>&1 | Write-Log
reg add "HKLM\zSYSTEM\ControlSet001\Services\GameBarPresenceWriter" /v "Start" /t REG_DWORD /d 4 /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Set the default user's automatic Game Mode preference
Write-Host -NoNewline ("  Setting Game Mode preference".PadRight($statusColumn))
Write-Log -msg "Setting default Game Mode preference"
reg add "HKLM\zNTUSER\Software\Microsoft\GameBar" /v "AutoGameModeEnabled" /t REG_DWORD /d 0 /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Configure OOBE account and network setup behavior
Write-Host -NoNewline ("  Tweaking OOBE Settings".PadRight($statusColumn))
Write-Log -msg "Tweaking OOBE Settings"
# Prevent the privacy settings experience from launching for new users on first sign-in.
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\OOBE" /v "DisablePrivacyExperience" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\OOBE" /v "BypassNRO" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
reg add "HKLM\zSOFTWARE\Microsoft\Windows\CurrentVersion\OOBE" /v "BypassNROGatherOptions" /t REG_DWORD /d "1" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Disable the Microsoft Store source in WinGet without disabling WinGet itself.
Write-Host -NoNewline ("  Disabling WinGet Microsoft Store source".PadRight($statusColumn))
Write-Log -msg "Disabling WinGet Microsoft Store source"
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\AppInstaller" /v "EnableMicrosoftStoreSource" /t REG_DWORD /d "0" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Autounattend.xml is only included in a full ISO build.
if ($BuildMode -eq "ISO") {
    if (Test-Path -LiteralPath $autounattendXmlPath -PathType Leaf) {
        Write-Host -NoNewline ("  Copying Autounattend.xml".PadRight($statusColumn))
        Write-Log -msg "Copying Autounattend.xml"
        Copy-Item -LiteralPath $autounattendXmlPath -Destination $destinationPath -Force -ErrorAction Stop
        Write-Host "[DONE]" -ForegroundColor Green
    }
    else {
        Write-Host -NoNewline ("  Autounattend.xml not found".PadRight($statusColumn))
        Write-Log -msg "Autounattend.xml not found at $autounattendXmlPath"
        Write-Host "[SKIPPED]" -ForegroundColor Yellow
    }
}
else {
    Write-Log -msg "Autounattend.xml copy skipped in WIM-only mode"
}

# Optionally set the default country/region on the Windows OOBE region-selection page.
# Oobe.xml expects a decimal GeoID; the Netherlands is GeoID 176 (0xB0).
if ($DoNetherlandsRegion) {
    Write-Host -NoNewline ("  Setting Netherlands as the default OOBE region".PadRight($statusColumn))
    Write-Log -msg "Setting Netherlands as the default OOBE region (GeoID 176)"

    $oobeInfoDirectory = Join-Path $installMountDir "Windows\System32\Oobe\Info"
    $oobeXmlPath = Join-Path $oobeInfoDirectory "Oobe.xml"
    try {
        New-Item -ItemType Directory -Path $oobeInfoDirectory -Force -ErrorAction Stop | Out-Null
        $oobeXml = @'
<?xml version="1.0" encoding="utf-8"?>
<FirstExperience>
    <oobe>
        <defaults>
            <location>176</location>
        </defaults>
    </oobe>
</FirstExperience>
'@
        Set-Content -LiteralPath $oobeXmlPath -Value $oobeXml -Encoding UTF8 -ErrorAction Stop
        Write-Log -msg "Created Oobe.xml with Netherlands default location at '$oobeXmlPath'."
        Write-Host "[DONE]" -ForegroundColor Green
    }
    catch {
        Write-Log -msg "Failed to create Netherlands Oobe.xml: $($_.Exception.Message)"
        throw
    }
}
else {
    Write-Log -msg "Default OOBE region was not changed"
}

# Hide the Windows Chat taskbar icon
Write-Host -NoNewline ("  Hiding the Windows Chat taskbar icon".PadRight($statusColumn))
Write-Log -msg "Hiding the Windows Chat taskbar icon"
reg add "HKLM\zSOFTWARE\Policies\Microsoft\Windows\Windows Chat" /v "ChatIcon" /t REG_DWORD /d "3" /f 2>&1 | Write-Log
Write-Host "[DONE]" -ForegroundColor Green

# Scheduled tasks are left intact; do not edit the internal TaskCache database.

# boot.wim servicing is intentionally deferred until install.wim is fully committed and exported.
if (-not $DoTPMBypass) {
    Write-Log -msg "Windows Setup hardware-check bypass skipped"
}

# Bring back user folders
if ($buildNumber -ge 22000) {
    if ($DoUserFoldersEnable) {
        Write-Host ("`n[INFO] Restoring User Folders...") -ForegroundColor Cyan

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

        Write-Host ("[OK] User Folders Restored") -ForegroundColor Green
        Write-Log -msg "User folders restored successfully"
    } else {
        Write-Log -msg "User folders restoration cancelled"
    }
}

Write-Host ("`n[INFO] Unloading Registry...") -ForegroundColor Cyan
Write-Log -msg "Unloading registry"
reg unload HKLM\zCOMPONENTS 2>&1 | Write-Log
reg unload HKLM\zDEFAULT 2>&1 | Write-Log
reg unload HKLM\zNTUSER 2>&1 | Write-Log
reg unload HKLM\zSOFTWARE 2>&1 | Write-Log
reg unload HKLM\zSYSTEM 2>&1 | Write-Log
Write-Host ("[OK] Success") -ForegroundColor Green

# Integrate Intel RST/VMD Drivers into install.wim first.
# The same extracted source is retained for the later, separate boot.wim mount.
$driverTempPath = $null
$driverSourcePath = $null

if ($DoDriverIntegrate) {
    Write-Host "Preparing Intel RST/VMD Drivers..." -ForegroundColor Cyan
    if ($BuildMode -eq "ISO") {
        Write-Host "Drivers will be added to install.wim now and boot.wim after install.wim is released." -ForegroundColor DarkGray
        Write-Log -msg "Starting sequential Intel RST/VMD driver integration"
    }
    else {
        Write-Host "Drivers will be added to install.wim only." -ForegroundColor DarkGray
        Write-Log -msg "Starting Intel RST/VMD driver integration for WIM-only output"
    }

    $driverTempPath = Join-Path -Path $script:WorkRoot -ChildPath 'drivers'
    $driverZipPath = Join-Path -Path $driverTempPath -ChildPath 'drivers.zip'
    $driverExtractPath = Join-Path -Path $driverTempPath -ChildPath 'extracted'
    $DriverURL = "https://github.com/itsNileshHere/Windows-ISO-Debloater/archive/refs/heads/main.zip"

    try {
        Test-InternetConnection | Out-Null

        New-Item -ItemType Directory -Path $driverTempPath -Force -ErrorAction Stop | Out-Null
        New-Item -ItemType Directory -Path $driverExtractPath -Force -ErrorAction Stop | Out-Null

        Write-Host "Downloading drivers..." -ForegroundColor DarkGray
        $previousProgressPreference = $ProgressPreference
        try {
            $ProgressPreference = 'SilentlyContinue'
            Invoke-WebRequest -Uri $DriverURL -OutFile $driverZipPath -UseBasicParsing -ErrorAction Stop
        }
        finally {
            $ProgressPreference = $previousProgressPreference
        }

        if (-not (Test-Path -LiteralPath $driverZipPath -PathType Leaf)) {
            throw "Driver archive was not downloaded to '$driverZipPath'."
        }
        Write-Log -msg "Drivers downloaded to $driverZipPath"

        Write-Host "Extracting drivers..." -ForegroundColor DarkGray
        Expand-Archive -LiteralPath $driverZipPath -DestinationPath $driverExtractPath -Force -ErrorAction Stop
        Write-Log -msg "Drivers extracted to $driverExtractPath"

        $driverSourcePath = Join-Path $driverExtractPath "Windows-ISO-Debloater-main\Drivers"
        if (-not (Test-Path -LiteralPath $driverSourcePath -PathType Container)) {
            throw "Driver folder was not found at '$driverSourcePath'."
        }
        Write-Log -msg "Driver source path verified: $driverSourcePath"

        Write-Host "Adding drivers to install.wim..." -ForegroundColor DarkGray
        Add-WIDWindowsDriver -MountPath $installMountDir -DriverPath $driverSourcePath -DismPath $script:NativeDismPath -Recurse -ForceUnsigned -UseNativeDism:$DoUseDISM
        Write-Log -msg "Drivers added to install.wim"
    }
    catch {
        Write-Host "Driver preparation or install.wim integration failed: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -msg "Driver preparation or install.wim integration failed: $($_.Exception.Message)"

        try {
            Dismount-WIDImage -MountPath $installMountDir -Mode Discard -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
            Write-Log -msg "Discarded install.wim after driver integration failure"
        }
        catch {
            Write-Log -msg "Failed to discard install.wim after driver integration failure: $_"
        }

        try {
            Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null
        }
        catch {
            Write-Log -msg "Failed to dismount the source ISO after driver integration failure: $_"
        }

        try {
            Remove-TempFiles
        }
        catch {
            Write-Log -msg "Temporary files or mount directory were preserved after driver integration failure: $_"
        }

        Pause
        Exit 1
    }
}
else {
    Write-Log -msg "Driver integration skipped"
}

# Unmounting and cleaning up the image
Write-Host ("`n[INFO] Cleaning up image...") -ForegroundColor Cyan
Write-Log -msg "Cleaning up image"
Invoke-WIDComponentCleanup -MountPath $installMountDir -DismPath $script:NativeDismPath -StartComponentCleanup -ResetBase -UseNativeDism:$DoUseDISM

Write-Host ("`n[INFO] Unmounting and Exporting image...") -ForegroundColor Cyan
Write-Log -msg "Unmounting image"
try {
    Dismount-WIDImage -MountPath $installMountDir -Mode Save -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
    Write-Log -msg "Image unmounted successfully"
}
catch {
    Write-Host "`n`nFailed to Unmount the Image. Check Logs for more info." -ForegroundColor Red
    Write-Host "Close any File Explorer windows or processes accessing C:\WIDmnt before manual recovery."
    Write-Host "Run the following code in Powershell(as admin) to unmount the broken image: "
    Write-Host "Dismount-WindowsImage -Path $installMountDir -Discard" -ForegroundColor Yellow
    Write-Log -msg "Failed to unmount image: $_"
    try {
        Remove-TempFiles
    }
    catch {
        Write-Log -msg "Temporary workspace or mount directory was preserved after install.wim unmount failure: $_"
    }
    Pause
    Exit 1
}

Write-Log -msg "Exporting image"
$tempWimPath = "$destinationPath\sources\install_temp.wim"
$exportSuccess = $false

if ($DoESDConvert) {
    Write-Host ("`n[INFO] Compressing image to esd...") -ForegroundColor Cyan
    Write-Log -msg "Compressing image to esd"
    try {
        Export-WIDImage -SourceImagePath "$destinationPath\sources\install.wim" -SourceIndex $sourceIndex -DestinationImagePath $tempWimPath -CompressionType Recovery -DismPath $script:NativeDismPath -CheckIntegrity -UseNativeDism
        $exportSuccess = $true
        Write-Host ("[OK] Compression completed") -ForegroundColor Green
        Write-Log -msg "Compression completed"
    } catch {
        Write-Host "Compression failed with error: $_" -ForegroundColor Red
        Write-Log -msg "Compression failed with error: $_"
    }
}
else {
    Write-Host ("`n[INFO] Exporting image to wim...") -ForegroundColor Cyan
    Write-Log -msg "Exporting image to wim"
    try {
        Export-WIDImage -SourceImagePath "$destinationPath\sources\install.wim" -SourceIndex $sourceIndex -DestinationImagePath $tempWimPath -CompressionType Maximum -DismPath $script:NativeDismPath -CheckIntegrity -UseNativeDism:$DoUseDISM
        if (Test-Path $tempWimPath) {
            $exportSuccess = $true
            Write-Host ("[OK] Export completed successfully") -ForegroundColor Green
            Write-Log -msg "Export completed successfully"
        } else {
            Write-Host "Export failed - temp WIM not found" -ForegroundColor Red
            Write-Log -msg "Export failed - temp WIM not found"
        }
    } catch {
        Write-Host "Export failed with error: $_" -ForegroundColor Red
        Write-Log -msg "Export failed with error: $_"
    }
}

if ($exportSuccess) {
    Remove-Item -Path "$destinationPath\sources\install.wim" -Force
    Move-Item -Path $tempWimPath -Destination "$destinationPath\sources\install.wim" -Force

    if (-not (Test-Path "$destinationPath\sources\install.wim")) {
        Write-Host "Error: Unable to create the WIM file. Check logs for details." -ForegroundColor Red
        Write-Log -msg "Final install.wim missing"
        Remove-TempFiles
        Pause
        Exit
    } else {
        Write-Log -msg "WIM file successfully replaced"
    }
} else {
    Write-Host "Error: Unable to export modified WIM file. Check logs for details." -ForegroundColor Red
    Write-Log -msg "WIM export failed, original WIM file preserved"
    Remove-TempFiles
    Pause
    Exit
}

# Validate the exported install.wim before allowing any later servicing or ISO creation.
try {
    $wimPath = @(Test-WIDImage -ImagePath (Join-Path $destinationPath 'sources\install.wim'))
    Write-Host ("[OK] WIM file validation successful: $($wimPath.Count) images found") -ForegroundColor Green
    Write-Log -msg "WIM validation passed: $($wimPath.Count) image(s) found"

    # Preserve the existing post-export filesystem sync and settling delay.
    [System.IO.File]::OpenWrite((Join-Path $destinationPath 'sources\install.wim')).Close()
    Start-Sleep -Seconds 3
}
catch {
    Write-Host "Error: WIM file validation failed - $($_.Exception.Message)" -ForegroundColor Red
    Write-Log -msg "WIM validation failed; aborting before boot.wim servicing and ISO creation: $($_.Exception.Message)"

    try {
        Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null
    }
    catch {
        Write-Log -msg "Failed to dismount the source ISO after WIM validation failure: $_"
    }

    try {
        Remove-TempFiles
    }
    catch {
        Write-Log -msg "Temporary workspace or mount directory was preserved after WIM validation failure: $_"
    }

    Pause
    Exit 1
}

if ($BuildMode -eq "WIMOnly") {
    $workspaceWimPath = Join-Path -Path $destinationPath -ChildPath 'sources\install.wim'
    $finalWimPath = $workspaceWimPath
    $script:PreserveWimPath = $workspaceWimPath
    $wimMoveFailed = $false

    if (-not [string]::IsNullOrWhiteSpace($WimOutputPath)) {
        try {
            # An explicit output path is an instruction to move without further prompts.
            # Replace an existing destination atomically only after the copied WIM validates.
            $resolvedWimOutputPath = Resolve-OutputWIMPath -Path $WimOutputPath
            $finalWimPath = Move-WIMOutputFile -SourcePath $workspaceWimPath -DestinationPath $resolvedWimOutputPath -AllowOverwrite

            if ($finalWimPath -ine [System.IO.Path]::GetFullPath($workspaceWimPath)) {
                $script:PreserveWimPath = $null
            }
            Write-Host "Validated install.wim moved to: $finalWimPath" -ForegroundColor Green
        }
        catch {
            $wimMoveFailed = $true
            Write-Host "Failed to move install.wim: $($_.Exception.Message)" -ForegroundColor Red
            Write-Log -msg "WIM output move failed; original WIM retained at '$workspaceWimPath': $($_.Exception.Message)"
        }
    }
    elseif (-not $noPrompt) {
        Write-Host ([Environment]::NewLine + "install.wim has been successfully created. What would you like to do?") -ForegroundColor Cyan
        Write-Host "  1. Keep the file in its current location."
        Write-Host "  2. Move the file to another location."

        $moveWim = $false
        while ($true) {
            $wimAction = (Read-Host "Choose 1 or 2 (default: 1)").Trim()
            if ([string]::IsNullOrWhiteSpace($wimAction) -or $wimAction -eq "1") {
                break
            }
            if ($wimAction -eq "2") {
                $moveWim = $true
                break
            }
            Write-Warning "Invalid input. Enter 1 to keep the file or 2 to move it."
        }

        if ($moveWim) {
            $selectedWimOutputPath = Select-OutputWIMFile -CurrentWimPath $workspaceWimPath
            if (-not [string]::IsNullOrWhiteSpace($selectedWimOutputPath)) {
                try {
                    $resolvedWimOutputPath = Resolve-OutputWIMPath -Path $selectedWimOutputPath
                    $finalWimPath = Move-WIMOutputFile -SourcePath $workspaceWimPath -DestinationPath $resolvedWimOutputPath -AllowOverwrite
                    if ($finalWimPath -ine [System.IO.Path]::GetFullPath($workspaceWimPath)) {
                        $script:PreserveWimPath = $null
                    }
                    Write-Host "Validated install.wim moved to: $finalWimPath" -ForegroundColor Green
                }
                catch {
                    $wimMoveFailed = $true
                    Write-Host "Failed to move install.wim: $($_.Exception.Message)" -ForegroundColor Red
                    Write-Log -msg "WIM output move failed; original WIM retained at '$workspaceWimPath': $($_.Exception.Message)"
                }
            }
            else {
                Write-Host "Move cancelled. The WIM will remain in its current location." -ForegroundColor Yellow
                Write-Log -msg "WIM output dialog was cancelled; retaining '$workspaceWimPath'"
            }
        }
        else {
            Write-Log -msg "User chose to keep install.wim at '$workspaceWimPath'"
        }
    }
    else {
        Write-Log -msg "NoPrompt is active and WimOutputPath was not supplied; retaining '$workspaceWimPath'"
    }

    if ($script:PreserveWimPath) {
        Write-Log -msg "Retaining WIM as the only persistent item in the temporary workspace: $script:PreserveWimPath"
    }

    Write-Log -msg "Cleaning up WIM-only build resources"
    try {
        Remove-TempFiles
    }
    catch {
        Write-Log -msg "WIM-only cleanup failed: $($_.Exception.Message)"
    }

    if ($wimMoveFailed) {
        Write-Host "WIM-only build finished with an output move error. The original install.wim remains available at: $workspaceWimPath" -ForegroundColor Yellow
        Pause
        Exit 1
    }

    Write-Host ([Environment]::NewLine + "WIM-only build completed successfully.") -ForegroundColor Green
    Write-Host "install.wim: $finalWimPath" -ForegroundColor Cyan
    Write-Log -msg "WIM-only build completed successfully: $finalWimPath"
    Write-Host
    Pause
    Exit 0
}

# Service boot.wim only after install.wim has been fully committed,
# exported, and validated. TPM bypass and driver injection share one mount.
$bootServicingRequested = ($BuildMode -eq "ISO" -and ($DoTPMBypass -or $DoDriverIntegrate))

if ($bootServicingRequested) {
    Write-Host "Servicing boot.wim..." -ForegroundColor Cyan
    Write-Log -msg "Starting boot.wim servicing after install.wim was released"

    $bootWimPath = Join-Path $destinationPath "sources\boot.wim"
    $bootMountDir = $script:ImageMountRoot
    $bootImageMounted = $false
    $systemHiveLoaded = $false
    $bootServiceFailure = $null
    $bootUnmountFailure = $null

    $labConfigValues = @(
        "BypassTPMCheck",
        "BypassSecureBootCheck",
        "BypassStorageCheck",
        "BypassCPUCheck",
        "BypassRAMCheck"
    )

    try {
        if (-not (Test-Path -LiteralPath $bootMountDir -PathType Container)) {
            throw "The dedicated boot.wim mount directory is missing: '$bootMountDir'."
        }

        Mount-WIDImage -ImagePath $bootWimPath -Index 2 -MountPath $bootMountDir -DismPath $script:NativeDismPath -Optimize $DoOptimizeMount -UseNativeDism:$DoUseDISM
        $bootImageMounted = $true

        if ($DoTPMBypass) {
            Write-Host "Applying Windows Setup hardware-check bypass..." -ForegroundColor DarkGray
            $regOutput = & reg.exe load HKLM\xSYSTEM "$bootMountDir\Windows\System32\config\SYSTEM" 2>&1
            $regExitCode = $LASTEXITCODE
            $regOutput | Write-Log
            if ($regExitCode -ne 0) {
                throw "Failed to load the boot.wim SYSTEM registry hive (exit code $regExitCode)."
            }
            $systemHiveLoaded = $true

            foreach ($valueName in $labConfigValues) {
                $regOutput = & reg.exe add "HKLM\xSYSTEM\Setup\LabConfig" /v $valueName /t REG_DWORD /d 1 /f 2>&1
                $regExitCode = $LASTEXITCODE
                $regOutput | Write-Log
                if ($regExitCode -ne 0) {
                    throw "Failed to set LabConfig value '$valueName' (exit code $regExitCode)."
                }
            }

            Write-Log -msg "Windows Setup hardware-check bypass values applied to boot.wim"
        }

        if ($DoDriverIntegrate) {
            if ([string]::IsNullOrWhiteSpace($driverSourcePath) -or -not (Test-Path -LiteralPath $driverSourcePath -PathType Container)) {
                throw "The extracted driver source is unavailable: '$driverSourcePath'."
            }

            Write-Host "Adding drivers to boot.wim..." -ForegroundColor DarkGray
            Add-WIDWindowsDriver -MountPath $bootMountDir -DriverPath $driverSourcePath -DismPath $script:NativeDismPath -Recurse -ForceUnsigned -UseNativeDism:$DoUseDISM
            Write-Log -msg "Drivers added to boot.wim"
        }
    }
    catch {
        $bootServiceFailure = $_
        Write-Log -msg "boot.wim servicing failed: $($_.Exception.Message)"
    }
    finally {
        if ($systemHiveLoaded) {
            $regOutput = & reg.exe unload HKLM\xSYSTEM 2>&1
            $regExitCode = $LASTEXITCODE
            $regOutput | Write-Log

            if ($regExitCode -ne 0) {
                $hiveFailure = "Failed to unload boot.wim SYSTEM registry hive (exit code $regExitCode)."
                Write-Log -msg $hiveFailure
                if (-not $bootServiceFailure) {
                    $bootServiceFailure = $hiveFailure
                }
            }
            else {
                $systemHiveLoaded = $false
            }
        }

        if ($bootImageMounted) {
            try {
                if ($bootServiceFailure) {
                    Dismount-WIDImage -MountPath $bootMountDir -Mode Discard -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
                    Write-Log -msg "Discarded boot.wim after servicing failure"
                }
                else {
                    Dismount-WIDImage -MountPath $bootMountDir -Mode Save -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
                    Write-Log -msg "boot.wim changes committed successfully"
                }

                $bootImageMounted = $false
            }
            catch {
                $unmountFailure = $_
                if (-not $bootServiceFailure) {
                    $bootServiceFailure = $unmountFailure
                }
                Write-Log -msg "Failed to release boot.wim mount: $($_.Exception.Message)"

                try {
                    Dismount-WIDImage -MountPath $bootMountDir -Mode Discard -DismPath $script:NativeDismPath -UseNativeDism:$DoUseDISM
                    $bootImageMounted = $false
                    Write-Log -msg "Discard fallback released boot.wim mount"
                }
                catch {
                    $bootUnmountFailure = $_
                    Write-Log -msg "Discard fallback failed; boot.wim mount remains registered: $($_.Exception.Message)"
                }
            }
        }
    }

    if ($driverTempPath -and (Test-Path -LiteralPath $driverTempPath)) {
        Remove-Item -LiteralPath $driverTempPath -Recurse -Force -ErrorAction SilentlyContinue 2>&1 | Write-Log
    }

    if ($bootServiceFailure -or $bootImageMounted) {
        Write-Host "boot.wim servicing failed. ISO creation has been aborted." -ForegroundColor Red
        Write-Log -msg "Aborting ISO creation after boot.wim servicing failure. Mount still registered: $bootImageMounted"

        try {
            Dismount-DiskImage -ImagePath $isoFilePath -ErrorAction Stop | Out-Null
        }
        catch {
            Write-Log -msg "Failed to dismount the source ISO after boot.wim servicing failure: $_"
        }

        if ($bootImageMounted) {
            Write-Log -msg "Preserving '$bootMountDir' because DISM may still have a boot.wim mount registered. Manual recovery is required."
        }
        else {
            try {
                Remove-TempFiles
            }
            catch {
                Write-Log -msg "Temporary files or mount directory were preserved after boot.wim servicing failure: $_"
            }
        }

        Pause
        Exit 1
    }

    Write-Host "boot.wim servicing completed" -ForegroundColor Green
    Write-Log -msg "boot.wim servicing completed successfully"
}
else {
    Write-Log -msg "boot.wim servicing skipped"
}

Write-Log -msg "Checking required files"
if ($outputISO) {
    $requestedISOPath = $outputISO
} else {
    $requestedISOPath = Select-OutputISOFile
    if ([string]::IsNullOrWhiteSpace($requestedISOPath)) {
        Write-Host ([Environment]::NewLine + "No output location selected. Exiting...") -ForegroundColor Yellow
        Write-Log -msg "Output ISO selection cancelled"
        Remove-TempFiles
        Pause
        Exit 1
    }
}

try {
    $ISOFile = Resolve-OutputISOPath -Path $requestedISOPath
} catch {
    Write-Host ([Environment]::NewLine + "Invalid output ISO path: $($_.Exception.Message)") -ForegroundColor Red
    Write-Log -msg "Invalid output ISO path: $($_.Exception.Message)"
    Remove-TempFiles
    Pause
    Exit 1
}

$selectedEditionName = ""
if ($selectedImage) {
    $selectedEditionName = [string]$selectedImage.ImageName
}

if ([string]::IsNullOrWhiteSpace($selectedEditionName)) {
    Write-Host "`nError: Unable to determine the selected Windows edition for the ISO volume label." -ForegroundColor Red
    Write-Log -msg "ISO creation aborted: selected Windows edition name is unavailable"
    Remove-TempFiles
    Pause
    Exit 1
}

# Use the selected Windows edition as the ISO volume label, normalized for OSCDIMG.
$isoVolumeLabel = [regex]::Replace($selectedEditionName.Trim(), '[^\p{L}\p{N} _-]+', '-')
$isoVolumeLabel = [regex]::Replace($isoVolumeLabel, '\s+', ' ')
$trimVolumeLabelCharacters = [char[]]@(' ', '-')
$isoVolumeLabel = $isoVolumeLabel.Trim($trimVolumeLabelCharacters)

if ($isoVolumeLabel.Length -gt 32) {
    $isoVolumeLabel = $isoVolumeLabel.Substring(0, 32).TrimEnd($trimVolumeLabelCharacters)
}

if ([string]::IsNullOrWhiteSpace($isoVolumeLabel)) {
    Write-Host "`nError: The selected Windows edition cannot be used as an ISO volume label." -ForegroundColor Red
    Write-Log -msg "ISO creation aborted: normalized ISO volume label is empty"
    Remove-TempFiles
    Pause
    Exit 1
}

Write-Log -msg "Selected Windows edition for ISO volume label: $selectedEditionName"
Write-Log -msg "ISO volume label (maximum 32 characters): $isoVolumeLabel"
Write-Log -msg "ISO output path set to: $ISOFile"

if ($DoUseOscdimg) {
    if (-not (Test-Path -Path $Oscdimg)) {
        $missingOscdimgPath = $Oscdimg
        $Oscdimg = $OscdimgDownloadPath
        $OscdimgPath = Split-Path -Path $OscdimgDownloadPath -Parent

        Write-Log -msg "Oscdimg.exe not found at '$missingOscdimgPath'; workspace download fallback will be used."
        Write-Host "`nOscdimg.exe not found at '$missingOscdimgPath'." -ForegroundColor Red
        Write-Host "`nTrying to Download oscdimg.exe..." -ForegroundColor Cyan

        Test-InternetConnection | Out-Null

        # Downloading Oscdimg.exe
        # Courtesy: https://github.com/p0w3rsh3ll/ADK
        $ADKfolder = Join-Path -Path $script:WorkRoot -ChildPath 'ADKDownload'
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
                Write-Host "Oscdimg.exe downloaded successfully" -ForegroundColor Green
                Write-Log -msg "Oscdimg.exe successfully placed in: $OscdimgPath"
            }
            else {
                Write-Log -msg "Error: Extracted file not found!"
            }
        }
        else {
            Write-Host "Error: Failed to download Oscdimg.exe" -ForegroundColor Red
            Write-Log -msg "Failed to resolve ADK download link. HTTP Status: $($RedirectResponse.StatusCode)"
            Remove-TempFiles
            Pause
            Exit
        }
    }

    # Generate ISO
    Write-Host ("`n[INFO] Generating ISO...") -ForegroundColor Cyan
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
            "`"-l$isoVolumeLabel`"",   # Set volume label from the selected Windows edition
            "`"$destinationPath`"",
            "`"$ISOFile`""
        )

        Write-Log -msg "OSCDIMG command: $Oscdimg $($oscdimgArgs -join ' ')"
        $oscdimgProcess = Start-Process -FilePath "$Oscdimg" -ArgumentList $oscdimgArgs -PassThru -Wait -NoNewWindow

        if ($oscdimgProcess.ExitCode -eq 0) {
            Write-Host ("[OK] ISO creation successful") -ForegroundColor Green
            Write-Log -msg "ISO successfully created with exit code 0"
        } else {
            Write-Warning "ISO creation finished with errors"
            Write-Log -msg "OSCDIMG exited with code: $($oscdimgProcess.ExitCode)"
        }
    }
    catch {
        Write-Log -msg "Failed to generate ISO with exit code: $_"
    }
}
else {
    Write-Host "`n[INFO] Preparing ISO creation..." -ForegroundColor Cyan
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

    $comObjects = @()
    $isoCreationSucceeded = $false

    try {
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
            VolumeName = $isoVolumeLabel
        }
        $comObjects += $FSImage

        Write-Log -msg "Creating ISO structure"
        $FSImage.Root.AddTree($destinationPath, $false)
        $FSImage.BootImageOptions = $bootOptions

        Write-Host "[INFO] Generating ISO..." -ForegroundColor Cyan
        Write-Log -msg "Generating ISO using ISOWriter"
        $resultImage = $FSImage.CreateResultImage()
        $comObjects += $resultImage

        $writerSucceeded = [ISOWriter]::Create($ISOFile, [ref]$resultImage.ImageStream, $resultImage.BlockSize, $resultImage.TotalBlocks)
        if (-not $writerSucceeded) {
            throw "The ISO writer did not report success."
        }

        if (-not (Test-Path -LiteralPath $ISOFile -PathType Leaf)) {
            throw "The ISO writer did not create the expected output file: $ISOFile"
        }

        $expectedLength = [long]$resultImage.BlockSize * [long]$resultImage.TotalBlocks
        $actualLength = (Get-Item -LiteralPath $ISOFile -ErrorAction Stop).Length
        if ($actualLength -ne $expectedLength) {
            throw "The created ISO has an unexpected size. Expected $expectedLength bytes; found $actualLength bytes."
        }

        $isoCreationSucceeded = $true
        Write-Log -msg "ISO successfully created at: $ISOFile ($actualLength bytes)"
    }
    catch {
        Write-Host "ISO creation failed: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -msg "ISO creation failed: $($_.Exception.Message)"
    }
    finally {
        foreach ($obj in $comObjects) {
            if ($obj) {
                while ([Runtime.InteropServices.Marshal]::ReleaseComObject($obj) -gt 0) { }
            }
        }
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()

        if ($isoCreationSucceeded) {
            Write-Host "[OK] ISO creation successful" -ForegroundColor Green
        }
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
            Write-Host "`nError: Created ISO is missing critical files" -ForegroundColor Red
            Write-Log -msg "ISO verification failed - missing files: $($missingFiles -join ', ')"
        }
        else {
            Write-Host "`nScript Completed. Can find the ISO at `"$ISOFile`"" -ForegroundColor Green
            Write-Log -msg "ISO verification successful"
        }
    }
    catch {
        Write-Warning "`nUnable to verify ISO integrity"
        Write-Log -msg "Failed to verify ISO: $_"
    }
} else {
    Write-Host "`nError: ISO file wasn't created" -ForegroundColor Red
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
