# ImageServicing.psm1
# Unified DISM image servicing, safe operation fallback, mount lifecycle, and WIM validation.

Set-StrictMode -Version 2.0

function ConvertTo-WIDNormalizedPath {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw "A mount path cannot be empty."
    }

    $fullPath = [System.IO.Path]::GetFullPath($Path)
    $pathRoot = [System.IO.Path]::GetPathRoot($fullPath)
    if ($fullPath.Length -gt $pathRoot.Length) {
        $fullPath = $fullPath.TrimEnd([char[]]@('\', '/'))
    }

    return $fullPath
}

function Get-WIDRegisteredMounts {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$DismPath
    )

    if (-not (Test-Path -LiteralPath $DismPath -PathType Leaf)) {
        throw "The selected DISM executable is unavailable: '$DismPath'."
    }

    $dismOutput = @(& $DismPath /Get-MountedImageInfo /English 2>&1)
    $dismExitCode = $LASTEXITCODE
    $dismText = $dismOutput | Out-String

    if ($dismExitCode -ne 0) {
        throw "Unable to query DISM mount state. Exit code: $dismExitCode. Manual inspection is required."
    }

    $mountMatches = [regex]::Matches(
        $dismText,
        '(?ms)^\s*Mount Dir\s*:\s*(?<MountDir>[^\r\n]+)(?<Details>.*?)(?=^\s*Mount Dir\s*:|\z)'
    )
    $mountRecords = New-Object System.Collections.Generic.List[object]

    foreach ($match in $mountMatches) {
        $rawMountPath = $match.Groups['MountDir'].Value.Trim()
        if ([string]::IsNullOrWhiteSpace($rawMountPath)) {
            throw "DISM returned an empty mount directory. Manual inspection is required."
        }

        $details = $match.Groups['Details'].Value
        $statusMatch = [regex]::Match($details, '(?im)^\s*Status\s*:\s*(?<Status>[^\r\n]+)')
        $imageMatch = [regex]::Match($details, '(?im)^\s*Image File\s*:\s*(?<ImageFile>[^\r\n]+)')
        $indexMatch = [regex]::Match($details, '(?im)^\s*Image Index\s*:\s*(?<ImageIndex>[^\r\n]+)')

        if (-not $statusMatch.Success) {
            throw "Unable to determine DISM mount status for '$rawMountPath'. Manual inspection is required."
        }

        try {
            $normalizedMountPath = ConvertTo-WIDNormalizedPath -Path $rawMountPath
        }
        catch {
            throw "Unable to normalize DISM mount path '$rawMountPath'. Manual inspection is required."
        }

        $mountRecords.Add([PSCustomObject]@{
            MountPath  = $normalizedMountPath
            RawPath    = $rawMountPath
            ImagePath  = if ($imageMatch.Success) { $imageMatch.Groups['ImageFile'].Value.Trim() } else { "Unknown" }
            ImageIndex = if ($indexMatch.Success) { $indexMatch.Groups['ImageIndex'].Value.Trim() } else { "Unknown" }
            Status     = $statusMatch.Groups['Status'].Value.Trim()
        })
    }

    if ($mountRecords.Count -eq 0 -and $dismText -notmatch '(?i)No mounted images') {
        throw "Unable to interpret DISM mounted image information. Manual inspection is required."
    }

    return $mountRecords.ToArray()
}

function Assert-WIDMountState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$DismPath,
        [string]$MountPath,
        [switch]$NoRegisteredMounts,
        [switch]$MustBeMounted,
        [switch]$MustBeUnmounted
    )

    if ($MustBeMounted -and $MustBeUnmounted) {
        throw "MustBeMounted and MustBeUnmounted cannot be used together."
    }

    $mounts = @(Get-WIDRegisteredMounts -DismPath $DismPath)

    if ($NoRegisteredMounts) {
        if ($mounts.Count -gt 0) {
            $details = ($mounts | ForEach-Object {
                "'$($_.MountPath)' (image '$($_.ImagePath)', index $($_.ImageIndex), status '$($_.Status)')"
            }) -join "; "
            throw "DISM already has registered image mount(s): $details. Resolve them manually before continuing."
        }
        return @()
    }

    if ($MustBeMounted -or $MustBeUnmounted) {
        if ([string]::IsNullOrWhiteSpace($MountPath)) {
            throw "MountPath is required when checking a specific mount state."
        }

        $normalizedPath = ConvertTo-WIDNormalizedPath -Path $MountPath
        $matchingMounts = @($mounts | Where-Object {
            $registeredPath = ConvertTo-WIDNormalizedPath -Path $_.MountPath
            $isExactMatch = $registeredPath.Equals($normalizedPath, [System.StringComparison]::OrdinalIgnoreCase)
            $isDescendant = $MustBeUnmounted -and $registeredPath.StartsWith("$normalizedPath\", [System.StringComparison]::OrdinalIgnoreCase)
            $isExactMatch -or $isDescendant
        })

        if ($MustBeMounted -and ($matchingMounts.Count -ne 1 -or $mounts.Count -ne 1 -or $matchingMounts[0].Status -notmatch '^(?i:Ok)$')) {
            throw "DISM does not report exactly one healthy mount at '$normalizedPath'. The mount directory must be preserved for manual inspection."
        }

        if ($MustBeUnmounted -and $matchingMounts.Count -gt 0) {
            throw "DISM still has an image mounted at '$normalizedPath'. The mount directory must be preserved."
        }

        return $matchingMounts
    }

    return $mounts
}

function Invoke-WIDServicingOperation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][scriptblock]$PowerShellCommand,
        [Parameter(Mandatory = $true)][string]$DismPath,
        [Parameter(Mandatory = $true)][string[]]$DismArguments,
        [scriptblock]$VerifyCompletion,
        [scriptblock]$VerifySafeToRetry,
        [string]$PowerShellCommandName,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$Operation,
        [switch]$UseNativeDism,
        [switch]$AcceptCompletedPowerShellFailure,
        [switch]$ShowNativeOutput
    )

    if (-not (Test-Path -LiteralPath $DismPath -PathType Leaf)) {
        throw "The selected DISM executable is unavailable: '$DismPath'."
    }

    # Resolve the cmdlet before running it. A missing cmdlet means no operation
    # was attempted, so switching to native DISM is safe even for non-idempotent work.
    if (-not $UseNativeDism -and
        -not [string]::IsNullOrWhiteSpace($PowerShellCommandName) -and
        $null -eq (Get-Command -Name $PowerShellCommandName -ErrorAction SilentlyContinue)) {
        Write-Verbose "PowerShell cmdlet '$PowerShellCommandName' is unavailable; using native DISM."
        $UseNativeDism = $true
    }

    $powerShellFailure = $null
    if (-not $UseNativeDism) {
        $previousErrorActionPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Stop'
            # Capture cmdlet output/errors, but do not capture the progress stream.
            $null = @(& $PowerShellCommand 2>&1)
        }
        catch {
            $powerShellFailure = $_
        }
        finally {
            $ErrorActionPreference = $previousErrorActionPreference
        }

        if ($null -eq $powerShellFailure) {
            if ($null -ne $VerifyCompletion) {
                try {
                    $powerShellOperationCompleted = [bool](& $VerifyCompletion)
                }
                catch {
                    throw "Unable to verify the result of PowerShell ${Operation}: $($_.Exception.Message)"
                }

                if (-not $powerShellOperationCompleted) {
                    throw "PowerShell $Operation returned without establishing its expected postcondition. Native fallback was refused."
                }
            }

            return
        }

        if ($null -ne $VerifyCompletion) {
            try {
                $powerShellOperationCompleted = [bool](& $VerifyCompletion)
            }
            catch {
                throw "Unable to verify state after the PowerShell $Operation attempt. Native fallback was refused: $($_.Exception.Message)"
            }

            if ($powerShellOperationCompleted) {
                if ($AcceptCompletedPowerShellFailure) {
                    return
                }

                throw "PowerShell $Operation reported an error, but its desired postcondition is already present. The operation result cannot be attributed safely; the script will not continue. Original error: $($powerShellFailure.Exception.Message)"
            }
        }

        if ($null -eq $VerifySafeToRetry) {
            throw "PowerShell $Operation failed and no operation-specific check can prove that a native retry is safe. Native fallback was refused. Original error: $($powerShellFailure.Exception.Message)"
        }

        try {
            $safeToRetry = [bool](& $VerifySafeToRetry)
        }
        catch {
            throw "Unable to prove that retrying $Operation is safe. Native fallback was refused: $($_.Exception.Message)"
        }

        if (-not $safeToRetry) {
            throw "PowerShell $Operation failed, and the current state does not prove that retrying is safe. No native retry was attempted. Original error: $($powerShellFailure.Exception.Message)"
        }
    }

    # Only long-running lifecycle, export, and cleanup operations are allowed to write native
    # DISM output to the console. Keep all other operation output silent.
    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        if ($ShowNativeOutput) {
            & $DismPath @DismArguments
        }
        else {
            & $DismPath @DismArguments *> $null
        }
        $nativeExitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }

    if ($nativeExitCode -notin @(0, 3010)) {
        throw "Native DISM $Operation failed with exit code $nativeExitCode."
    }

    if ($null -ne $VerifyCompletion) {
        try {
            $operationCompleted = [bool](& $VerifyCompletion)
        }
        catch {
            throw "Native DISM $Operation returned exit code $nativeExitCode, but its final state cannot be verified. Manual inspection is required: $($_.Exception.Message)"
        }

        if (-not $operationCompleted) {
            throw "Native DISM $Operation returned exit code $nativeExitCode but its expected postcondition was not established."
        }
    }

    return
}


function Mount-WIDImage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ImagePath,
        [Parameter(Mandatory = $true)][ValidateRange(1, 2147483647)][int]$Index,
        [Parameter(Mandatory = $true)][string]$MountPath,
        [Parameter(Mandatory = $true)][string]$DismPath,
        [bool]$Optimize = $true,
        [switch]$UseNativeDism
    )

    if (-not (Test-Path -LiteralPath $ImagePath -PathType Leaf)) {
        throw "The image file does not exist: '$ImagePath'."
    }

    $imageFile = Get-Item -LiteralPath $ImagePath -ErrorAction Stop
    if ($imageFile.Length -le 0) {
        throw "The image file is empty: '$ImagePath'."
    }

    if (-not (Test-Path -LiteralPath $MountPath -PathType Container)) {
        throw "The dedicated image mount directory does not exist: '$MountPath'."
    }

    $mountDirectory = Get-Item -LiteralPath $MountPath -Force -ErrorAction Stop
    if ($mountDirectory.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        throw "'$MountPath' is a reparse point. Refusing to mount an image there."
    }

    if (@(Get-ChildItem -LiteralPath $MountPath -Force -ErrorAction Stop).Count -gt 0) {
        throw "'$MountPath' is not empty. Refusing to reuse a possibly stale mount directory."
    }

    Assert-WIDMountState -DismPath $DismPath -NoRegisteredMounts | Out-Null
    $normalizedMountPath = ConvertTo-WIDNormalizedPath -Path $MountPath
    $normalizedImagePath = ConvertTo-WIDNormalizedPath -Path $ImagePath

    $dismArguments = @('/Mount-Image', "/ImageFile:$ImagePath", "/Index:$Index", "/MountDir:$MountPath")
    if ($Optimize) { $dismArguments += '/Optimize' }

    $powerShellCommand = {
        if ($Optimize) {
            Mount-WindowsImage -ImagePath $ImagePath -Index $Index -Path $MountPath -Optimize -ErrorAction Stop | Out-Null
        }
        else {
            Mount-WindowsImage -ImagePath $ImagePath -Index $Index -Path $MountPath -ErrorAction Stop | Out-Null
        }
    }

    $verifyCompletion = {
        $currentMounts = @(Get-WIDRegisteredMounts -DismPath $DismPath)
        if ($currentMounts.Count -ne 1) { return $false }
        $currentPath = ConvertTo-WIDNormalizedPath -Path $currentMounts[0].MountPath
        $currentImagePath = $null
        try {
            $currentImagePath = ConvertTo-WIDNormalizedPath -Path $currentMounts[0].ImagePath
        }
        catch {
            return $false
        }

        $reportedIndex = 0
        $hasValidIndex = [int]::TryParse([string]$currentMounts[0].ImageIndex, [ref]$reportedIndex)
        return (
            $currentPath.Equals($normalizedMountPath, [System.StringComparison]::OrdinalIgnoreCase) -and
            $currentImagePath.Equals($normalizedImagePath, [System.StringComparison]::OrdinalIgnoreCase) -and
            $hasValidIndex -and
            $reportedIndex -eq $Index -and
            [string]::Equals([string]$currentMounts[0].Status, 'Ok', [System.StringComparison]::OrdinalIgnoreCase)
        )
    }

    $verifySafeToRetry = {
        $currentMounts = @(Get-WIDRegisteredMounts -DismPath $DismPath)
        if ($currentMounts.Count -ne 0) { return $false }
        if (-not (Test-Path -LiteralPath $MountPath -PathType Container)) { return $false }
        $currentDirectory = Get-Item -LiteralPath $MountPath -Force -ErrorAction Stop
        if ($currentDirectory.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { return $false }
        return (@(Get-ChildItem -LiteralPath $MountPath -Force -ErrorAction Stop).Count -eq 0)
    }

    Invoke-WIDServicingOperation -PowerShellCommand $powerShellCommand -DismPath $DismPath -DismArguments $dismArguments -VerifyCompletion $verifyCompletion -VerifySafeToRetry $verifySafeToRetry -PowerShellCommandName 'Mount-WindowsImage' -Operation "mount of '$ImagePath' (index $Index)" -UseNativeDism:$UseNativeDism -AcceptCompletedPowerShellFailure -ShowNativeOutput
}

function Dismount-WIDImage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$MountPath,
        [Parameter(Mandatory = $true)][string]$DismPath,
        [Parameter(Mandatory = $true)][ValidateSet('Save', 'Discard')][string]$Mode,
        [switch]$UseNativeDism
    )

    $normalizedMountPath = ConvertTo-WIDNormalizedPath -Path $MountPath
    $initialMounts = @(Get-WIDRegisteredMounts -DismPath $DismPath)
    $matchingMounts = @($initialMounts | Where-Object {
        $_.MountPath.Equals($normalizedMountPath, [System.StringComparison]::OrdinalIgnoreCase)
    })

    if ($initialMounts.Count -eq 0) {
        if ($Mode -eq 'Discard') {
            # No registered mount is already the requested discard postcondition.
            return
        }

        throw "Cannot commit '$normalizedMountPath': DISM does not report the image as mounted. The script cannot confirm that changes were saved."
    }

    if ($initialMounts.Count -ne 1 -or $matchingMounts.Count -ne 1) {
        throw "Refusing to dismount '$normalizedMountPath': DISM reports an unexpected set of registered mounts."
    }

    if (-not [string]::Equals([string]$matchingMounts[0].Status, 'Ok', [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to commit '$normalizedMountPath' because DISM reports mount status '$($matchingMounts[0].Status)'. Manual inspection is required."
    }

    $powerShellCommand = {
        if ($Mode -eq 'Save') {
            Dismount-WindowsImage -Path $MountPath -Save -ErrorAction Stop | Out-Null
        }
        else {
            Dismount-WindowsImage -Path $MountPath -Discard -ErrorAction Stop | Out-Null
        }
    }

    $dismAction = if ($Mode -eq 'Save') { '/commit' } else { '/discard' }
    $dismArguments = @('/unmount-image', "/mountdir:$MountPath", $dismAction)

    $verifyCompletion = {
        $currentMounts = @(Get-WIDRegisteredMounts -DismPath $DismPath)
        return ($currentMounts.Count -eq 0)
    }

    $verifySafeToRetry = {
        $currentMounts = @(Get-WIDRegisteredMounts -DismPath $DismPath)
        if ($currentMounts.Count -ne 1) { return $false }
        $currentPath = ConvertTo-WIDNormalizedPath -Path $currentMounts[0].MountPath
        return (
            $currentPath.Equals($normalizedMountPath, [System.StringComparison]::OrdinalIgnoreCase) -and
            [string]::Equals([string]$currentMounts[0].Status, 'Ok', [System.StringComparison]::OrdinalIgnoreCase)
        )
    }

    $acceptCompletedPowerShellFailure = ($Mode -eq 'Discard')
    Invoke-WIDServicingOperation -PowerShellCommand $powerShellCommand -DismPath $DismPath -DismArguments $dismArguments -VerifyCompletion $verifyCompletion -VerifySafeToRetry $verifySafeToRetry -PowerShellCommandName 'Dismount-WindowsImage' -Operation "$Mode dismount of '$normalizedMountPath'" -UseNativeDism:$UseNativeDism -AcceptCompletedPowerShellFailure:$acceptCompletedPowerShellFailure -ShowNativeOutput
}


function Get-WIDImageInfo {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ImagePath,

        [Parameter()]
        [ValidateRange(1, 2147483647)]
        [int]$Index
    )

    try {
        if ($PSBoundParameters.ContainsKey('Index')) {
            # DISM returns detailed metadata, including EditionId, when a specific index is requested.
            $images = @(Get-WindowsImage -ImagePath $ImagePath -Index ([uint32]$Index) -ErrorAction Stop)
        }
        else {
            # Without -Index, DISM returns the basic inventory for all images in the file.
            $images = @(Get-WindowsImage -ImagePath $ImagePath -ErrorAction Stop)
        }
    }
    catch {
        $indexDescription = if ($PSBoundParameters.ContainsKey('Index')) { " at index $Index" } else { "" }
        throw "Unable to query image information$indexDescription for '$ImagePath': $($_.Exception.Message)"
    }

    if ($images.Count -eq 0) {
        $indexDescription = if ($PSBoundParameters.ContainsKey('Index')) { " at index $Index" } else { "" }
        throw "No images were returned$indexDescription for '$ImagePath'."
    }

    return $images
}

function Get-WIDProvisionedAppxPackages {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$MountPath,
        [string]$DismPath,
        [switch]$UseNativeDism
    )

    if ($UseNativeDism) {
        if ([string]::IsNullOrWhiteSpace($DismPath) -or -not (Test-Path -LiteralPath $DismPath -PathType Leaf)) {
            throw 'A valid DismPath is required for native provisioned AppX inventory.'
        }
        $output = @(& $DismPath "/Image:$MountPath" /Get-ProvisionedAppxPackages /English 2>&1)
        $exitCode = $LASTEXITCODE
        $text = $output | Out-String
        if ($exitCode -ne 0) { throw "Native DISM AppX inventory failed with exit code $exitCode." }

        $records = New-Object System.Collections.Generic.List[object]
        # DISM reports DisplayName, Version, Architecture, ResourceID and PackageName
        # as one record. Begin at DisplayName to keep fields from adjacent records separate.
        $blocks = [regex]::Matches(
            $text,
            '(?ims)^[ \t]*Display\s*Name\s*:\s*(?<DisplayName>[^\r\n]+)(?<Details>.*?)(?=^[ \t]*Display\s*Name\s*:|\z)'
        )
        foreach ($block in $blocks) {
            $details = $block.Groups['Details'].Value
            $version = [regex]::Match($details, '(?im)^[ \t]*Version\s*:\s*(?<Value>[^\r\n]+)')
            $architecture = [regex]::Match($details, '(?im)^[ \t]*Architecture\s*:\s*(?<Value>[^\r\n]+)')
            $resourceId = [regex]::Match($details, '(?im)^[ \t]*Resource\s*ID\s*:\s*(?<Value>[^\r\n]*)')
            $packageName = [regex]::Match($details, '(?im)^[ \t]*Package\s*Name\s*:\s*(?<Value>[^\r\n]+)')

            if (-not $packageName.Success) {
                throw "Unable to parse native DISM AppX record for '$MountPath': PackageName is missing."
            }

            $records.Add([PSCustomObject]@{
                DisplayName = $block.Groups['DisplayName'].Value.Trim()
                Version = if ($version.Success) { $version.Groups['Value'].Value.Trim() } else { $null }
                Architecture = if ($architecture.Success) { $architecture.Groups['Value'].Value.Trim() } else { $null }
                ResourceId = if ($resourceId.Success) { $resourceId.Groups['Value'].Value.Trim() } else { $null }
                PackageName = $packageName.Groups['Value'].Value.Trim()
            })
        }
        if ($records.Count -eq 0 -and $text -notmatch '(?i)No provisioned app packages|No packages were found') {
            throw "Unable to parse native DISM provisioned AppX inventory for '$MountPath'."
        }
        return $records.ToArray()
    }

    try { return @(Get-AppxProvisionedPackage -Path $MountPath -ErrorAction Stop) }
    catch { throw "Unable to inventory provisioned AppX packages in '$MountPath': $($_.Exception.Message)" }
}

function Get-WIDWindowsPackages {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$MountPath)

    try {
        return @(Get-WindowsPackage -Path $MountPath -ErrorAction Stop)
    }
    catch {
        throw "Unable to inventory Windows packages in '$MountPath': $($_.Exception.Message)"
    }
}

function Get-WIDWindowsCapabilities {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$MountPath)

    try {
        return @(Get-WindowsCapability -Path $MountPath -ErrorAction Stop)
    }
    catch {
        throw "Unable to inventory Windows capabilities in '$MountPath': $($_.Exception.Message)"
    }
}

function Get-WIDImageDetails {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$MountPath,
        [Parameter(Mandatory = $true)][string]$DismPath
    )

    if (-not (Test-Path -LiteralPath $DismPath -PathType Leaf)) {
        throw "The selected DISM executable is unavailable: '$DismPath'."
    }

    $output = @(& $DismPath "/Image:$MountPath" /Get-Intl /English 2>&1)
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
        throw "DISM /Get-Intl failed for '$MountPath' with exit code $exitCode."
    }

    $text = $output | Out-String
    $buildMatch = [regex]::Match($text, "Image Version: \d+\.\d+\.(\d+)\.\d+")
    $languageMatch = [regex]::Match($text, "(?i)Default\s+system\s+UI\s+language\s*:\s*([a-z]{2}-[A-Z]{2})")

    return [PSCustomObject]@{
        BuildNumber = if ($buildMatch.Success) { $buildMatch.Groups[1].Value } else { $null }
        Language = if ($languageMatch.Success) { $languageMatch.Groups[1].Value } else { $null }
    }
}

function Export-WIDImage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SourceImagePath,
        [Parameter(Mandatory = $true)][ValidateRange(1, 2147483647)][int]$SourceIndex,
        [Parameter(Mandatory = $true)][string]$DestinationImagePath,
        [ValidateSet('Fast', 'Maximum', 'None', 'Recovery')][string]$CompressionType = 'Maximum',
        [Parameter(Mandatory = $true)][string]$DismPath,
        [switch]$CheckIntegrity,
        [switch]$UseNativeDism
    )

    if (-not (Test-Path -LiteralPath $SourceImagePath -PathType Leaf)) {
        throw "Source image does not exist: '$SourceImagePath'."
    }

    $compressionArgument = switch ($CompressionType) {
        'Fast' { 'fast' }
        'Maximum' { 'max' }
        'None' { 'none' }
        'Recovery' { 'recovery' }
    }

    $dismArguments = @(
        '/Export-Image',
        "/SourceImageFile:$SourceImagePath",
        "/SourceIndex:$SourceIndex",
        "/DestinationImageFile:$DestinationImagePath",
        "/Compress:$compressionArgument"
    )
    if ($CheckIntegrity) { $dismArguments += '/CheckIntegrity' }

    $powerShellCommand = {
        if ($CompressionType -eq 'Recovery') {
            throw "Recovery compression is only supported through native DISM."
        }

        $parameters = @{
            SourceImagePath = $SourceImagePath
            SourceIndex = $SourceIndex
            DestinationImagePath = $DestinationImagePath
            CompressionType = $CompressionType
            ErrorAction = 'Stop'
        }
        if ($CheckIntegrity) { $parameters.CheckIntegrity = $true }
        Export-WindowsImage @parameters | Out-Null
    }

    $verifyCompletion = {
        if (-not (Test-Path -LiteralPath $DestinationImagePath -PathType Leaf)) { return $false }
        $destination = Get-Item -LiteralPath $DestinationImagePath -ErrorAction Stop
        if ($destination.Length -le 0) { return $false }

        try {
            $images = @(Get-WIDImageInfo -ImagePath $DestinationImagePath)
            return ($images.Count -gt 0)
        }
        catch {
            return $false
        }
    }

    $verifySafeToRetry = {
        return (-not (Test-Path -LiteralPath $DestinationImagePath -PathType Leaf))
    }

    $nativeOnly = ($UseNativeDism -or $CompressionType -eq 'Recovery')
    Invoke-WIDServicingOperation -PowerShellCommand $powerShellCommand -DismPath $DismPath -DismArguments $dismArguments -VerifyCompletion $verifyCompletion -VerifySafeToRetry $verifySafeToRetry -PowerShellCommandName 'Export-WindowsImage' -Operation "export of '$SourceImagePath' index $SourceIndex to '$DestinationImagePath'" -UseNativeDism:$nativeOnly -AcceptCompletedPowerShellFailure -ShowNativeOutput
}

function Remove-WIDProvisionedAppxPackage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$MountPath,
        [Parameter(Mandatory = $true)][string]$PackageName,
        [Parameter(Mandatory = $true)][string]$DismPath,
        [switch]$UseNativeDism
    )

    $powerShellCommand = {
        Remove-AppxProvisionedPackage -Path $MountPath -PackageName $PackageName -ErrorAction Stop | Out-Null
    }
    $dismArguments = @("/Image:$MountPath", '/Remove-ProvisionedAppxPackage', "/PackageName:$PackageName")

    $verifyCompletion = {
        $matches = @(Get-WIDProvisionedAppxPackages -MountPath $MountPath -DismPath $DismPath -UseNativeDism:$UseNativeDism | Where-Object {
            [string]::Equals([string]$_.PackageName, $PackageName, [System.StringComparison]::OrdinalIgnoreCase)
        })
        return ($matches.Count -eq 0)
    }
    $verifySafeToRetry = {
        $matches = @(Get-WIDProvisionedAppxPackages -MountPath $MountPath -DismPath $DismPath -UseNativeDism:$UseNativeDism | Where-Object {
            [string]::Equals([string]$_.PackageName, $PackageName, [System.StringComparison]::OrdinalIgnoreCase)
        })
        return ($matches.Count -eq 1)
    }

    Invoke-WIDServicingOperation -PowerShellCommand $powerShellCommand -DismPath $DismPath -DismArguments $dismArguments -VerifyCompletion $verifyCompletion -VerifySafeToRetry $verifySafeToRetry -PowerShellCommandName 'Remove-AppxProvisionedPackage' -Operation "removal of provisioned AppX '$PackageName' from '$MountPath'" -UseNativeDism:$UseNativeDism -AcceptCompletedPowerShellFailure
}


function Add-WIDProvisionedAppxPackage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$MountPath,
        [Parameter(Mandatory = $true)][string]$PackagePath,
        [Parameter(Mandatory = $true)][string]$LicensePath,
        [string[]]$DependencyPackagePath = @(),
        [Parameter(Mandatory = $true)][string]$DismPath,
        [Parameter(Mandatory = $true)][string]$ExpectedIdentityName,
        [Parameter(Mandatory = $true)][string]$ExpectedVersion,
        [ValidateSet('x86','x64','arm64')][string]$ExpectedArchitecture,
        [switch]$UseNativeDism
    )

    if (-not (Test-Path -LiteralPath $MountPath -PathType Container)) {
        throw "Mounted image does not exist: '$MountPath'."
    }
    foreach ($filePath in (@($PackagePath, $LicensePath) + @($DependencyPackagePath))) {
        if ([string]::IsNullOrWhiteSpace($filePath) -or -not (Test-Path -LiteralPath $filePath -PathType Leaf)) {
            throw "Required AppX provisioning file is missing: '$filePath'."
        }
    }

    $identityPrefix = '{0}_' -f $ExpectedIdentityName
    # AppX full name is Name_Version_Architecture_ResourceId_PublisherId.
    # ResourceId is an empty segment for the base package (double underscore).
    $packageNamePattern = '^' + [regex]::Escape($ExpectedIdentityName) + '_(?<Version>\d+\.\d+\.\d+\.\d+)_(?<Architecture>[^_]+)_(?<ResourceId>[^_]*)_(?<PublisherId>[^_]+)$'
    $getIdentityRecords = {
        $inventory = @(Get-WIDProvisionedAppxPackages -MountPath $MountPath -DismPath $DismPath -UseNativeDism:$UseNativeDism)
        return @($inventory | Where-Object {
            ([string]$_.PackageName).StartsWith($identityPrefix, [System.StringComparison]::OrdinalIgnoreCase)
        })
    }
    $getExpectedBaseRecords = {
        $identityRecords = @(& $getIdentityRecords)
        $baseRecords = New-Object System.Collections.Generic.List[object]
        foreach ($record in $identityRecords) {
            $packageName = [string]$record.PackageName
            $packageMatch = [regex]::Match($packageName, $packageNamePattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
            if (-not $packageMatch.Success) {
                throw "Unable to parse provisioned AppX package identity '$packageName'."
            }

            $packageVersion = $packageMatch.Groups['Version'].Value
            $packageArchitecture = $packageMatch.Groups['Architecture'].Value
            $resourceId = $packageMatch.Groups['ResourceId'].Value
            if ($packageVersion -ne $ExpectedVersion) { continue }
            if (-not [string]::IsNullOrWhiteSpace($resourceId) -and $resourceId -ne '~') { continue }
            if ($ExpectedArchitecture -and
                $packageArchitecture -ine $ExpectedArchitecture -and
                $packageArchitecture -ine 'neutral') { continue }

            $baseRecords.Add([PSCustomObject]@{
                PackageName = $packageName
                Version = $packageVersion
                Architecture = $packageArchitecture
            })
        }

        $specificRecords = @($baseRecords | Where-Object { [string]$_.Architecture -ieq $ExpectedArchitecture })
        if ($ExpectedArchitecture -and $specificRecords.Count -gt 0) { return $specificRecords }
        if ($ExpectedArchitecture) {
            return @($baseRecords | Where-Object { [string]$_.Architecture -ieq 'neutral' })
        }
        return $baseRecords.ToArray()
    }
    $verifyCompletion = {
        $matches = @(& $getExpectedBaseRecords)
        return ($matches.Count -eq 1)
    }
    $verifySafeToRetry = {
        $records = @(& $getIdentityRecords)
        return ($records.Count -eq 0)
    }

    $dependencies = @($DependencyPackagePath | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $dismArguments = @("/Image:$MountPath", '/Add-ProvisionedAppxPackage', "/PackagePath:$PackagePath", "/LicensePath:$LicensePath", '/Region:all')
    foreach ($dependency in $dependencies) { $dismArguments += "/DependencyPackagePath:$dependency" }

    $powerShellCommand = {
        $parameters = @{
            Path = $MountPath
            PackagePath = $PackagePath
            LicensePath = $LicensePath
            Regions = 'all'
            ErrorAction = 'Stop'
        }
        if ($dependencies.Count -gt 0) { $parameters.DependencyPackagePath = $dependencies }
        Add-AppxProvisionedPackage @parameters | Out-Null
    }

    Invoke-WIDServicingOperation -PowerShellCommand $powerShellCommand -DismPath $DismPath -DismArguments $dismArguments -VerifyCompletion $verifyCompletion -VerifySafeToRetry $verifySafeToRetry -PowerShellCommandName 'Add-AppxProvisionedPackage' -Operation "provisioning of '$ExpectedIdentityName' version $ExpectedVersion into '$MountPath'" -UseNativeDism:$UseNativeDism -AcceptCompletedPowerShellFailure
}

function Remove-WIDWindowsPackage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$MountPath,
        [Parameter(Mandatory = $true)][string]$PackageName,
        [Parameter(Mandatory = $true)][string]$DismPath,
        [switch]$UseNativeDism
    )

    $powerShellCommand = {
        Remove-WindowsPackage -Path $MountPath -PackageName $PackageName -ErrorAction Stop | Out-Null
    }
    $dismArguments = @("/Image:$MountPath", '/Remove-Package', "/PackageName:$PackageName")

    $verifyCompletion = {
        $matches = @(Get-WindowsPackage -Path $MountPath -ErrorAction Stop | Where-Object {
            [string]::Equals([string]$_.PackageName, $PackageName, [System.StringComparison]::OrdinalIgnoreCase
            )
        })
        if ($matches.Count -eq 0) { return $true }
        if ($matches.Count -ne 1) { return $false }
        $packageState = ([string]$matches[0].PackageState).Trim()
        return ($packageState -iin @('NotPresent', 'Not Present', 'Removed'))
    }
    $verifySafeToRetry = {
        $matches = @(Get-WindowsPackage -Path $MountPath -ErrorAction Stop | Where-Object {
            [string]::Equals([string]$_.PackageName, $PackageName, [System.StringComparison]::OrdinalIgnoreCase)
        })
        return ($matches.Count -eq 1 -and ([string]$matches[0].PackageState).Trim() -ieq 'Installed')
    }

    Invoke-WIDServicingOperation -PowerShellCommand $powerShellCommand -DismPath $DismPath -DismArguments $dismArguments -VerifyCompletion $verifyCompletion -VerifySafeToRetry $verifySafeToRetry -PowerShellCommandName 'Remove-WindowsPackage' -Operation "removal of Windows package '$PackageName' from '$MountPath'" -UseNativeDism:$UseNativeDism -AcceptCompletedPowerShellFailure
}

function Remove-WIDWindowsCapability {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$MountPath,
        [Parameter(Mandatory = $true)][string]$CapabilityName,
        [Parameter(Mandatory = $true)][string]$DismPath,
        [switch]$UseNativeDism
    )

    $powerShellCommand = {
        Remove-WindowsCapability -Path $MountPath -Name $CapabilityName -ErrorAction Stop | Out-Null
    }
    $dismArguments = @("/Image:$MountPath", '/Remove-Capability', "/CapabilityName:$CapabilityName")

    $verifyCompletion = {
        $matches = @(Get-WindowsCapability -Path $MountPath -ErrorAction Stop | Where-Object {
            [string]::Equals([string]$_.Name, $CapabilityName, [System.StringComparison]::OrdinalIgnoreCase)
        })
        if ($matches.Count -eq 0) { return $true }
        if ($matches.Count -ne 1) { return $false }
        $capabilityState = ([string]$matches[0].State).Trim()
        return ($capabilityState -iin @('NotPresent', 'Not Present'))
    }
    $verifySafeToRetry = {
        $matches = @(Get-WindowsCapability -Path $MountPath -ErrorAction Stop | Where-Object {
            [string]::Equals([string]$_.Name, $CapabilityName, [System.StringComparison]::OrdinalIgnoreCase)
        })
        return ($matches.Count -eq 1 -and ([string]$matches[0].State).Trim() -ieq 'Installed')
    }

    Invoke-WIDServicingOperation -PowerShellCommand $powerShellCommand -DismPath $DismPath -DismArguments $dismArguments -VerifyCompletion $verifyCompletion -VerifySafeToRetry $verifySafeToRetry -PowerShellCommandName 'Remove-WindowsCapability' -Operation "removal of Windows capability '$CapabilityName' from '$MountPath'" -UseNativeDism:$UseNativeDism -AcceptCompletedPowerShellFailure
}

function Add-WIDWindowsDriver {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$MountPath,
        [Parameter(Mandatory = $true)][string]$DriverPath,
        [Parameter(Mandatory = $true)][string]$DismPath,
        [switch]$Recurse,
        [switch]$ForceUnsigned,
        [switch]$UseNativeDism
    )

    $powerShellCommand = {
        $parameters = @{
            Path = $MountPath
            Driver = $DriverPath
            ErrorAction = 'Stop'
        }
        if ($Recurse) { $parameters.Recurse = $true }
        if ($ForceUnsigned) { $parameters.ForceUnsigned = $true }
        Add-WindowsDriver @parameters | Out-Null
    }

    $dismArguments = @("/Image:$MountPath", '/Add-Driver', "/Driver:$DriverPath")
    if ($Recurse) { $dismArguments += '/Recurse' }
    if ($ForceUnsigned) { $dismArguments += '/ForceUnsigned' }

    # A failed driver integration can have partially updated the driver store.
    # Without a reliable per-INF postcondition, do not automatically retry it.
    Invoke-WIDServicingOperation -PowerShellCommand $powerShellCommand -DismPath $DismPath -DismArguments $dismArguments -PowerShellCommandName 'Add-WindowsDriver' -Operation "driver integration from '$DriverPath' into '$MountPath'" -UseNativeDism:$UseNativeDism
}

function Invoke-WIDComponentCleanup {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$MountPath,
        [Parameter(Mandatory = $true)][string]$DismPath,
        [switch]$StartComponentCleanup,
        [switch]$ResetBase,
        [switch]$UseNativeDism
    )

    if ($ResetBase -and -not $StartComponentCleanup) {
        throw "ResetBase requires StartComponentCleanup."
    }

    $powerShellCommand = {
        $parameters = @{
            Path = $MountPath
            ErrorAction = 'Stop'
        }
        if ($StartComponentCleanup) { $parameters.StartComponentCleanup = $true }
        if ($ResetBase) { $parameters.ResetBase = $true }
        Repair-WindowsImage @parameters | Out-Null
    }

    $dismArguments = @("/Image:$MountPath", '/Cleanup-Image')
    if ($StartComponentCleanup) { $dismArguments += '/StartComponentCleanup' }
    if ($ResetBase) { $dismArguments += '/ResetBase' }

    # Cleanup may partially change the component store before a cmdlet error.
    # Do not replay an operation whose intermediate state cannot be queried reliably.
    Invoke-WIDServicingOperation -PowerShellCommand $powerShellCommand -DismPath $DismPath -DismArguments $dismArguments -PowerShellCommandName 'Repair-WindowsImage' -Operation "component cleanup of '$MountPath'" -UseNativeDism:$UseNativeDism -ShowNativeOutput
}


function Test-WIDImage {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$ImagePath)

    if (-not (Test-Path -LiteralPath $ImagePath -PathType Leaf)) {
        throw "WIM validation failed: image file not found at '$ImagePath'."
    }

    $imageFile = Get-Item -LiteralPath $ImagePath -ErrorAction Stop
    if ($imageFile.Length -le 0) {
        throw "WIM validation failed: image file is empty: '$ImagePath'."
    }

    try {
        $imageInfo = @(Get-WIDImageInfo -ImagePath $ImagePath)
    }
    catch {
        throw "WIM validation failed for '$ImagePath': $($_.Exception.Message)"
    }

    if ($imageInfo.Count -eq 0) {
        throw "WIM validation failed: Get-WindowsImage returned no images for '$ImagePath'."
    }

    $validatedImages = New-Object System.Collections.Generic.List[object]
    $seenIndexes = @{}
    foreach ($image in $imageInfo) {
        $indexProperty = $image.PSObject.Properties['ImageIndex']
        $nameProperty = $image.PSObject.Properties['ImageName']
        $parsedIndex = 0

        if ($null -eq $indexProperty -or
            -not [int]::TryParse([string]$indexProperty.Value, [ref]$parsedIndex) -or
            $parsedIndex -lt 1) {
            throw "WIM validation failed: invalid image index metadata in '$ImagePath'."
        }

        if ($null -eq $nameProperty -or [string]::IsNullOrWhiteSpace([string]$nameProperty.Value)) {
            throw "WIM validation failed: image $parsedIndex has no image name in '$ImagePath'."
        }

        if ($seenIndexes.ContainsKey([string]$parsedIndex)) {
            throw "WIM validation failed: duplicate image index $parsedIndex in '$ImagePath'."
        }

        $seenIndexes[[string]$parsedIndex] = $true
        $validatedImages.Add([PSCustomObject]@{
            Index = $parsedIndex
            ImageName = [string]$nameProperty.Value
        })
    }

    return $validatedImages.ToArray()
}

function Remove-WIDMountDirectory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$MountPath,
        [Parameter(Mandatory = $true)][string]$DismPath
    )

    if (-not (Test-Path -LiteralPath $MountPath)) { return }

    $mountDirectory = Get-Item -LiteralPath $MountPath -Force -ErrorAction Stop
    if ($mountDirectory.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        throw "'$MountPath' became a reparse point. The directory was preserved for manual inspection."
    }

    $normalizedMountPath = ConvertTo-WIDNormalizedPath -Path $MountPath
    $registeredMounts = @(Get-WIDRegisteredMounts -DismPath $DismPath)

    foreach ($mount in $registeredMounts) {
        $registeredPath = ConvertTo-WIDNormalizedPath -Path $mount.MountPath
        $isUnderMountRoot = (
            $registeredPath.Equals($normalizedMountPath, [System.StringComparison]::OrdinalIgnoreCase) -or
            $registeredPath.StartsWith("$normalizedMountPath\", [System.StringComparison]::OrdinalIgnoreCase)
        )
        if ($isUnderMountRoot) {
            throw "A DISM image is still registered under '$normalizedMountPath' at '$registeredPath'. The directory was preserved for manual recovery."
        }
    }

    $remainingItems = @(Get-ChildItem -LiteralPath $MountPath -Force -ErrorAction Stop)
    if ($remainingItems.Count -gt 0) {
        throw "'$MountPath' is not empty after servicing. Its contents were preserved for manual inspection."
    }

    Remove-Item -LiteralPath $MountPath -Force -ErrorAction Stop
}

Export-ModuleMember -Function Get-WIDRegisteredMounts, Assert-WIDMountState, Invoke-WIDServicingOperation, Mount-WIDImage, Dismount-WIDImage, Get-WIDImageInfo, Get-WIDProvisionedAppxPackages, Get-WIDWindowsPackages, Get-WIDWindowsCapabilities, Get-WIDImageDetails, Export-WIDImage, Remove-WIDProvisionedAppxPackage, Add-WIDProvisionedAppxPackage, Remove-WIDWindowsPackage, Remove-WIDWindowsCapability, Add-WIDWindowsDriver, Invoke-WIDComponentCleanup, Test-WIDImage, Remove-WIDMountDirectory
