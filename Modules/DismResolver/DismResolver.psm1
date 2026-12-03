# DismResolver.psm1
# Discovers the newest locally installed DISM executable from Windows ADK
# and falls back to the operating system's inbox DISM when no newer ADK copy
# is available.

Set-StrictMode -Version 2.0

function ConvertTo-DismVersion {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    try {
        $fileVersion = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($Path).FileVersion
        $match = [regex]::Match($fileVersion, '\d+(?:\.\d+){1,3}')
        if ($match.Success) {
            return [version]$match.Value
        }
    }
    catch {
        # An unreadable version makes this candidate ineligible.
    }

    return $null
}

function Get-WindowsKitsRoots {
    [CmdletBinding()]
    param()

    $registryPaths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows Kits\Installed Roots'
    )

    $roots = foreach ($registryPath in $registryPaths) {
        try {
            $value = (Get-ItemProperty -LiteralPath $registryPath -Name KitsRoot10 -ErrorAction Stop).KitsRoot10
            if (-not [string]::IsNullOrWhiteSpace($value)) {
                [System.IO.Path]::GetFullPath($value)
            }
        }
        catch {
            # ADK is optional; missing registry keys are expected.
        }
    }

    @($roots | Select-Object -Unique)
}

function Resolve-PreferredDismPath {
    <#
    .SYNOPSIS
        Selects a newer Windows ADK DISM when available; otherwise uses inbox DISM.

    .DESCRIPTION
        This is a host-version heuristic, not a guarantee that every DISM feature
        is compatible with every target image. The selected DISM should be at
        least as new as the target Windows image being serviced.
    #>
    [CmdletBinding()]
    param()

    $systemDismDirectory = if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) { 'Sysnative' } else { 'System32' }
    $systemDism = Join-Path -Path $env:windir -ChildPath (Join-Path -Path $systemDismDirectory -ChildPath 'dism.exe')
    if (-not (Test-Path -LiteralPath $systemDism -PathType Leaf)) {
        throw "The inbox DISM executable was not found at '$systemDism'."
    }

    $systemVersion = ConvertTo-DismVersion -Path $systemDism
    if (-not $systemVersion) {
        throw "Unable to determine the inbox DISM file version: '$systemDism'."
    }

    $architecture = $env:PROCESSOR_ARCHITECTURE
    if ([Environment]::Is64BitOperatingSystem -and $env:PROCESSOR_ARCHITEW6432) {
        $architecture = $env:PROCESSOR_ARCHITEW6432
    }

    if ($architecture -match '^(?i:ARM64)$') {
        $adkArchitectures = @('arm64')
    }
    elseif ($architecture -match '^(?i:AMD64|x64)$') {
        $adkArchitectures = @('amd64')
    }
    else {
        $adkArchitectures = @('x86')
    }

    $candidatePaths = New-Object System.Collections.Generic.List[string]
    foreach ($kitsRoot in (Get-WindowsKitsRoots)) {
        $deploymentTools = Join-Path -Path $kitsRoot -ChildPath 'Assessment and Deployment Kit\Deployment Tools'

        foreach ($adkArchitecture in $adkArchitectures) {
            # Current ADK layout.
            $candidatePaths.Add((Join-Path $deploymentTools "$adkArchitecture\DISM\dism.exe"))
        }
    }

    $adkCandidates = foreach ($candidatePath in ($candidatePaths | Select-Object -Unique)) {
        if (Test-Path -LiteralPath $candidatePath -PathType Leaf) {
            $candidateVersion = ConvertTo-DismVersion -Path $candidatePath
            if ($candidateVersion) {
                [PSCustomObject]@{
                    Path = $candidatePath
                    Version = $candidateVersion
                    Source = 'Windows ADK'
                }
            }
        }
    }

    $newestAdk = $adkCandidates |
        Sort-Object -Property Version -Descending |
        Select-Object -First 1

    if ($newestAdk -and $newestAdk.Version -gt $systemVersion) {
        return [PSCustomObject]@{
            Path = $newestAdk.Path
            Version = $newestAdk.Version
            Source = $newestAdk.Source
            SystemPath = $systemDism
            SystemVersion = $systemVersion
            AdkCandidates = @($adkCandidates)
        }
    }

    return [PSCustomObject]@{
        Path = $systemDism
        Version = $systemVersion
        Source = 'Windows inbox'
        SystemPath = $systemDism
        SystemVersion = $systemVersion
        AdkCandidates = @($adkCandidates)
    }
}

Export-ModuleMember -Function Resolve-PreferredDismPath
 { $adkArchitectures = @('arm64'); break }
        '^(AMD64|x64)$' { $adkArchitectures = @('amd64'); break }
        default { $adkArchitectures = @('x86') }
    }

    $candidatePaths = New-Object System.Collections.Generic.List[string]
    foreach ($kitsRoot in (Get-WindowsKitsRoots)) {
        $deploymentTools = Join-Path -Path $kitsRoot -ChildPath 'Assessment and Deployment Kit\Deployment Tools'

        foreach ($adkArchitecture in $adkArchitectures) {
            # Current ADK layout.
            $candidatePaths.Add((Join-Path $deploymentTools "$adkArchitecture\DISM\dism.exe"))
            # Retain support for the versioned layout used by some ADK packages.
            $candidatePaths.Add((Join-Path $deploymentTools "10\DISM\dism.exe"))
        }
    }

    $adkCandidates = foreach ($candidatePath in ($candidatePaths | Select-Object -Unique)) {
        if (Test-Path -LiteralPath $candidatePath -PathType Leaf) {
            $candidateVersion = ConvertTo-DismVersion -Path $candidatePath
            if ($candidateVersion) {
                [PSCustomObject]@{
                    Path = $candidatePath
                    Version = $candidateVersion
                    Source = 'Windows ADK'
                }
            }
        }
    }

    $newestAdk = $adkCandidates |
        Sort-Object -Property Version -Descending |
        Select-Object -First 1

    if ($newestAdk -and $newestAdk.Version -gt $systemVersion) {
        return [PSCustomObject]@{
            Path = $newestAdk.Path
            Version = $newestAdk.Version
            Source = $newestAdk.Source
            SystemPath = $systemDism
            SystemVersion = $systemVersion
            AdkCandidates = @($adkCandidates)
        }
    }

    return [PSCustomObject]@{
        Path = $systemDism
        Version = $systemVersion
        Source = 'Windows inbox'
        SystemPath = $systemDism
        SystemVersion = $systemVersion
        AdkCandidates = @($adkCandidates)
    }
}

Export-ModuleMember -Function Resolve-PreferredDismPath
