# WindowsTerminal.psm1
# Offline provisioning of the latest stable Microsoft Windows Terminal release.

Set-StrictMode -Version 2.0

function Write-WIDTerminalLog {
    param(
        [string]$LogPath,
        [ValidateSet('INFO','OK','WARN','ERROR')][string]$Level,
        [string]$Message
    )
    $line = '{0} - [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    if ($LogPath) { Add-Content -LiteralPath $LogPath -Value $line -ErrorAction Stop }
    switch ($Level) {
        'ERROR' { Write-Host $line -ForegroundColor Red }
        'WARN'  { Write-Host $line -ForegroundColor Yellow }
        'OK'    { Write-Host $line -ForegroundColor Green }
        default { Write-Host $line -ForegroundColor Cyan }
    }
}

function ConvertTo-WIDTerminalArchitecture {
    param([Parameter(Mandatory = $true)][object]$Architecture)
    $value = ([string]$Architecture).Trim().ToLowerInvariant()
    switch -Regex ($value) {
        '^(0|x86|i386|win32)$' { return 'x86' }
        '^(9|x64|amd64|x86_64)$' { return 'x64' }
        '^(12|arm64|aarch64)$' { return 'arm64' }
        '^neutral$' { return 'neutral' }
        default { throw "Unsupported or unknown target/package architecture '$Architecture'." }
    }
}

function ConvertFrom-WIDTerminalXmlStream {
    param([Parameter(Mandatory = $true)][System.IO.Stream]$Stream)
    $settings = New-Object System.Xml.XmlReaderSettings
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $reader = $null
    try {
        $reader = [System.Xml.XmlReader]::Create($Stream, $settings)
        $document = New-Object System.Xml.XmlDocument
        $document.XmlResolver = $null
        $document.Load($reader)
        return $document
    }
    finally {
        if ($reader) { $reader.Dispose() }
    }
}

function Get-WIDTerminalZipXml {
    param([Parameter(Mandatory = $true)][System.IO.Compression.ZipArchiveEntry]$Entry)
    $stream = $Entry.Open()
    try { return ConvertFrom-WIDTerminalXmlStream -Stream $stream }
    finally { $stream.Dispose() }
}

function ConvertFrom-WIDTerminalManifest {
    param(
        [Parameter(Mandatory = $true)][System.Xml.XmlDocument]$Document,
        [switch]$IsBundle
    )
    $identityNode = $Document.SelectSingleNode("//*[local-name()='Identity']")
    if ($null -eq $identityNode) { throw 'Package manifest has no Identity element.' }

    $identityName = [string]$identityNode.GetAttribute('Name')
    $publisher = [string]$identityNode.GetAttribute('Publisher')
    $version = [string]$identityNode.GetAttribute('Version')
    $architecture = [string]$identityNode.GetAttribute('ProcessorArchitecture')
    if (-not $architecture) { $architecture = [string]$identityNode.GetAttribute('Architecture') }
    if (-not $identityName -or -not $publisher -or -not $version) {
        throw 'Package manifest contains incomplete identity metadata.'
    }

    $bundlePackages = @()
    if ($IsBundle) {
        foreach ($node in @($Document.SelectNodes("//*[local-name()='Packages']/*[local-name()='Package']"))) {
            $bundlePackages += [PSCustomObject]@{
                Type = [string]$node.GetAttribute('Type')
                Architecture = [string]$node.GetAttribute('Architecture')
                Version = [string]$node.GetAttribute('Version')
                FileName = [string]$node.GetAttribute('FileName')
            }
        }
    }

    $dependencies = @()
    foreach ($node in @($Document.SelectNodes("//*[local-name()='PackageDependency']"))) {
        $name = [string]$node.GetAttribute('Name')
        if ($name) {
            $dependencies += [PSCustomObject]@{
                Name = $name
                Publisher = [string]$node.GetAttribute('Publisher')
                MinVersion = [string]$node.GetAttribute('MinVersion')
            }
        }
    }

    $families = @()
    foreach ($node in @($Document.SelectNodes("//*[local-name()='TargetDeviceFamily']"))) {
        $familyName = [string]$node.GetAttribute('Name')
        $minVersion = [string]$node.GetAttribute('MinVersion')
        if ($familyName -and $minVersion) {
            $families += [PSCustomObject]@{ Name = $familyName; MinVersion = $minVersion }
        }
    }

    return [PSCustomObject]@{
        IdentityName = $identityName
        Publisher = $publisher
        Version = $version
        Architecture = $architecture
        IsBundle = [bool]$IsBundle
        BundlePackages = @($bundlePackages)
        Dependencies = @($dependencies)
        TargetDeviceFamilies = @($families)
    }
}

function Get-WIDTerminalPackageInfo {
    param([Parameter(Mandatory = $true)][string]$PackagePath)
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [System.IO.Compression.ZipFile]::OpenRead($PackagePath)
    try {
        $bundleEntry = $archive.Entries | Where-Object {
            $_.FullName -match '(^|/)AppxMetadata/AppxBundleManifest\.xml$' -or
            $_.FullName -match '(^|/)AppxBundleManifest\.xml$'
        } | Select-Object -First 1
        if ($bundleEntry) {
            $document = Get-WIDTerminalZipXml -Entry $bundleEntry
            return ConvertFrom-WIDTerminalManifest -Document $document -IsBundle
        }

        $manifestEntry = $archive.Entries | Where-Object { $_.FullName -match '(^|/)AppxManifest\.xml$' } | Select-Object -First 1
        if (-not $manifestEntry) { throw "No AppxManifest.xml was found in '$PackagePath'." }
        $document = Get-WIDTerminalZipXml -Entry $manifestEntry
        return ConvertFrom-WIDTerminalManifest -Document $document
    }
    finally { $archive.Dispose() }
}

function Get-WIDTerminalInnerPackageInfo {
    param(
        [Parameter(Mandatory = $true)][string]$BundlePath,
        [Parameter(Mandatory = $true)][string]$EntryName
    )
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $outer = [System.IO.Compression.ZipFile]::OpenRead($BundlePath)
    $memory = $null
    $inner = $null
    try {
        $entry = $outer.GetEntry($EntryName)
        if ($null -eq $entry) { throw "Bundle manifest references missing entry '$EntryName'." }
        $inputStream = $entry.Open()
        try {
            $memory = New-Object System.IO.MemoryStream
            $inputStream.CopyTo($memory)
            $memory.Position = 0
        }
        finally { $inputStream.Dispose() }

        $inner = [System.IO.Compression.ZipArchive]::new($memory, [System.IO.Compression.ZipArchiveMode]::Read, $false)
        $manifestEntry = $inner.Entries | Where-Object { $_.FullName -match '(^|/)AppxManifest\.xml$' } | Select-Object -First 1
        if (-not $manifestEntry) { throw "Inner package '$EntryName' has no AppxManifest.xml." }
        $document = Get-WIDTerminalZipXml -Entry $manifestEntry
        return ConvertFrom-WIDTerminalManifest -Document $document
    }
    finally {
        if ($inner) { $inner.Dispose() }
        if ($memory) { $memory.Dispose() }
        $outer.Dispose()
    }
}

function Test-WIDTerminalPublisher {
    param([Parameter(Mandatory = $true)][string]$Publisher)
    # Anchor the subject CN so a similarly named third-party publisher cannot pass.
    return ($Publisher -match '(?i)^CN=Microsoft Corporation(?:,|$)')
}

function Test-WIDTerminalSignature {
    param([Parameter(Mandatory = $true)][string]$Path)
    if ($null -eq (Get-Command -Name Get-AuthenticodeSignature -ErrorAction SilentlyContinue)) {
        throw 'Get-AuthenticodeSignature is unavailable; package signature verification cannot continue.'
    }
    $signature = Get-AuthenticodeSignature -FilePath $Path -ErrorAction Stop
    if ($signature.Status -ne 'Valid' -or $null -eq $signature.SignerCertificate) {
        throw "Package signature is invalid for '$Path' (status: $($signature.Status))."
    }
    if ($signature.SignerCertificate.Subject -notmatch '(?i)^CN=Microsoft Corporation(?:,|$)') {
        throw "Package '$Path' is not signed by the expected Microsoft Corporation subject."
    }
}

function Test-WIDTerminalZipIntegrity {
    param([Parameter(Mandatory = $true)][string]$ArchivePath)
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [System.IO.Compression.ZipFile]::OpenRead($ArchivePath)
    try {
        foreach ($entry in $archive.Entries) {
            if ($entry.Length -eq 0 -or $entry.FullName.EndsWith('/')) { continue }
            $stream = $entry.Open()
            try {
                $buffer = New-Object byte[] 81920
                while ($stream.Read($buffer, 0, $buffer.Length) -gt 0) { }
            }
            finally { $stream.Dispose() }
        }
    }
    finally { $archive.Dispose() }
}

function Expand-WIDTerminalZipSafely {
    param(
        [Parameter(Mandatory = $true)][string]$ArchivePath,
        [Parameter(Mandatory = $true)][string]$DestinationPath
    )
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    New-Item -ItemType Directory -Path $DestinationPath -Force -ErrorAction Stop | Out-Null
    $root = [System.IO.Path]::GetFullPath($DestinationPath).TrimEnd('\') + '\'
    $archive = [System.IO.Compression.ZipFile]::OpenRead($ArchivePath)
    try {
        foreach ($entry in $archive.Entries) {
            $name = [string]$entry.FullName
            if (-not $name) { continue }
            if ([System.IO.Path]::IsPathRooted($name) -or $name -match '^[A-Za-z]:' -or
                @($name -split '[\\/]' | Where-Object { $_ -eq '..' }).Count -gt 0) {
                throw "Unsafe archive path '$name'."
            }
            if ((($entry.ExternalAttributes -shr 16) -band 0xF000) -eq 0xA000) {
                throw "Archive contains a symbolic link: '$name'."
            }
            $relative = $name.Replace('/', [System.IO.Path]::DirectorySeparatorChar)
            $target = [System.IO.Path]::GetFullPath((Join-Path -Path $DestinationPath -ChildPath $relative))
            if (-not $target.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase)) {
                throw "Archive entry escapes the extraction directory: '$name'."
            }
            if ($name.EndsWith('/') -or $name.EndsWith('\')) {
                New-Item -ItemType Directory -Path $target -Force -ErrorAction Stop | Out-Null
                continue
            }
            $parent = Split-Path -Path $target -Parent
            if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
                New-Item -ItemType Directory -Path $parent -Force -ErrorAction Stop | Out-Null
            }
            if (Test-Path -LiteralPath $target) { throw "Duplicate archive path '$name'." }
            $inputStream = $entry.Open()
            $outputStream = [System.IO.FileStream]::new($target, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
            try { $inputStream.CopyTo($outputStream) }
            finally {
                $outputStream.Dispose()
                $inputStream.Dispose()
            }
        }
    }
    finally { $archive.Dispose() }
}

function Get-WIDTerminalLicensePath {
    param(
        [Parameter(Mandatory = $true)][string]$ExtractedPath,
        [Parameter(Mandatory = $true)][string]$IdentityName,
        [Parameter(Mandatory = $true)][string]$Publisher
    )
    $candidates = @()
    foreach ($file in @(Get-ChildItem -LiteralPath $ExtractedPath -Recurse -File -Filter '*.xml' -ErrorAction Stop)) {
        try {
            $raw = Get-Content -LiteralPath $file.FullName -Raw -ErrorAction Stop
            if ($raw -notmatch '(?i)<[^>]*License') { continue }
            $score = 0
            if ($raw -match [regex]::Escape($IdentityName)) { $score += 4 }
            if ($raw -match [regex]::Escape($Publisher)) { $score += 2 }
            if ($raw -match '(?i)PackageFamilyName') { $score += 1 }
            $candidates += [PSCustomObject]@{ Path = $file.FullName; Score = $score }
        }
        catch { continue }
    }
    if ($candidates.Count -eq 0) { throw 'No XML license was found in the Windows Terminal Preinstallation Kit.' }
    $matched = @($candidates | Where-Object { $_.Score -gt 0 } | Sort-Object Score -Descending)
    if ($matched.Count -gt 0) {
        $bestScore = [int]$matched[0].Score
        $best = @($matched | Where-Object { $_.Score -eq $bestScore })
        if ($best.Count -eq 1) { return [string]$best[0].Path }
        throw 'More than one license matches the Terminal metadata; refusing to guess.'
    }
    if ($candidates.Count -eq 1) { return [string]$candidates[0].Path }
    throw 'Multiple licenses were found and none can be matched to the Terminal identity.'
}

function Resolve-WIDTerminalDependencies {
    param(
        [object[]]$Declarations,
        [object[]]$PackageCandidates,
        [string]$TargetArchitecture,
        [string[]]$BundledIdentityNames = @()
    )
    $resolved = New-Object System.Collections.Generic.List[string]
    $seen = @{}
    foreach ($declaration in $Declarations) {
        $name = [string]$declaration.Name
        if (-not $name -or $BundledIdentityNames -contains $name) { continue }

        $minimum = [version]'0.0.0.0'
        if ($declaration.MinVersion -and -not [version]::TryParse([string]$declaration.MinVersion, [ref]$minimum)) {
            throw "Dependency '$name' has invalid MinVersion '$($declaration.MinVersion)'."
        }
        $matches = @($PackageCandidates | Where-Object {
            $_.IdentityName -ieq $name -and
            $_.VersionObject -ge $minimum -and
            (-not $declaration.Publisher -or $_.Publisher -ieq [string]$declaration.Publisher)
        })
        if ($matches.Count -eq 0) { throw "Required dependency '$name' (minimum $minimum) is missing from the kit." }

        $specific = @($matches | Where-Object { $_.Architecture -eq $TargetArchitecture })
        $neutral = @($matches | Where-Object { $_.Architecture -eq 'neutral' -or -not $_.Architecture })
        if ($specific.Count -gt 0) {
            $eligible = @($specific)
        }
        else {
            $eligible = @($neutral)
        }
        if ($eligible.Count -eq 0) {
            $found = (@($matches | ForEach-Object { $_.Architecture } | Sort-Object -Unique) -join ', ')
            throw "Dependency '$name' has no package compatible with '$TargetArchitecture' (found: $found)."
        }
        $ordered = @($eligible | Sort-Object VersionObject -Descending)
        $highest = $ordered[0].VersionObject
        $best = @($ordered | Where-Object { $_.VersionObject -eq $highest })
        if ($best.Count -ne 1) { throw "Dependency '$name' has multiple equally suitable packages." }
        if (-not $seen.ContainsKey($best[0].Path)) {
            $seen[$best[0].Path] = $true
            $resolved.Add([string]$best[0].Path)
        }
    }
    return $resolved.ToArray()
}

function Get-WIDTerminalBasePackageRecords {
    param(
        [object[]]$Inventory,
        [Parameter(Mandatory = $true)][string]$IdentityName,
        [Parameter(Mandatory = $true)][ValidateSet('x86','x64','arm64')][string]$Architecture,
        [string]$Version
    )

    $identityPrefix = '{0}_' -f $IdentityName
    # AppX full name is Name_Version_Architecture_ResourceId_PublisherId.
    # An empty ResourceId is represented by the double underscore before PublisherId.
    $packagePattern = '^' + [regex]::Escape($IdentityName) + '_(?<Version>\d+\.\d+\.\d+\.\d+)_(?<Architecture>[^_]+)_(?<ResourceId>[^_]*)_(?<PublisherId>[^_]+)$'
    $baseRecords = New-Object System.Collections.Generic.List[object]

    foreach ($record in $Inventory) {
        $packageName = [string]$record.PackageName
        if (-not $packageName.StartsWith($identityPrefix, [System.StringComparison]::OrdinalIgnoreCase)) { continue }

        $packageMatch = [regex]::Match($packageName, $packagePattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
        if (-not $packageMatch.Success) {
            throw "Unable to parse provisioned Terminal package identity '$packageName'."
        }

        $packageVersion = $packageMatch.Groups['Version'].Value
        $packageArchitecture = $packageMatch.Groups['Architecture'].Value
        $resourceId = $packageMatch.Groups['ResourceId'].Value

        if ($Version -and $packageVersion -ne $Version) { continue }
        if (-not [string]::IsNullOrWhiteSpace($resourceId) -and $resourceId -ne '~') { continue }
        if ($packageArchitecture -ine $Architecture -and $packageArchitecture -ine 'neutral') { continue }

        $baseRecords.Add([PSCustomObject]@{
            PackageName = $packageName
            Version = $packageVersion
            Architecture = $packageArchitecture
        })
    }

    $specificRecords = @($baseRecords | Where-Object { [string]$_.Architecture -ieq $Architecture })
    if ($specificRecords.Count -gt 0) { return $specificRecords }
    return @($baseRecords | Where-Object { [string]$_.Architecture -ieq 'neutral' })
}

function Invoke-WIDWindowsTerminalProvisioning {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$MountPath,
        [Parameter(Mandatory = $true)][ValidateRange(1, 2147483647)][int]$BuildNumber,
        [Parameter(Mandatory = $true)][string]$Architecture,
        [Parameter(Mandatory = $true)][string]$DismPath,
        [Parameter(Mandatory = $true)][string]$WorkRoot,
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_-]+$')][string]$RunId,
        [Parameter(Mandatory = $true)][string]$LogPath,
        [switch]$UseNativeDism
    )

    $targetArchitecture = ConvertTo-WIDTerminalArchitecture -Architecture $Architecture
    if ($targetArchitecture -notin @('x86','x64','arm64')) {
        throw "Target image architecture '$Architecture' is not supported."
    }
    if (-not (Test-Path -LiteralPath $MountPath -PathType Container)) { throw "Mounted image not found: '$MountPath'." }

    $terminalRoot = Join-Path -Path $WorkRoot -ChildPath 'WindowsTerminal'
    $runRoot = Join-Path -Path $terminalRoot -ChildPath $RunId
    $runRootFull = [System.IO.Path]::GetFullPath($runRoot)
    $rootPrefix = [System.IO.Path]::GetFullPath($terminalRoot).TrimEnd('\') + '\'
    if (-not $runRootFull.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw 'Windows Terminal work directory escaped the configured work root.'
    }

    $createdRunRoot = $false
    try {
        if (Test-Path -LiteralPath $runRoot) { throw "Run directory already exists: '$runRoot'." }
        New-Item -ItemType Directory -Path $runRoot -Force -ErrorAction Stop | Out-Null
        $createdRunRoot = $true
        $archivePath = Join-Path -Path $runRoot -ChildPath 'PreinstallationKit.zip'
        $extractedPath = Join-Path -Path $runRoot -ChildPath 'Extracted'

        Write-WIDTerminalLog -LogPath $LogPath -Level INFO -Message "Windows 10 image detected: build $BuildNumber, architecture $targetArchitecture"
        Write-WIDTerminalLog -LogPath $LogPath -Level INFO -Message 'Checking latest stable Windows Terminal release.'

        $apiUri = 'https://api.github.com/repos/microsoft/terminal/releases/latest'
        $headers = @{ 'User-Agent' = 'Windows-ISO-Debloater-WindowsTerminal-Provisioning'; 'Accept' = 'application/vnd.github+json' }
        $release = $null
        $requestError = $null
        for ($attempt = 1; $attempt -le 3; $attempt++) {
            try {
                $release = Invoke-RestMethod -Uri $apiUri -Headers $headers -Method Get -ErrorAction Stop
                break
            }
            catch {
                $requestError = $_
                if ($attempt -lt 3) { Start-Sleep -Seconds (2 * $attempt) }
            }
        }
        if ($null -eq $release) { throw "GitHub Releases API failed after three attempts: $($requestError.Exception.Message)" }
        if ($release.draft -or $release.prerelease -or -not $release.tag_name) {
            throw 'The latest release response is not a published stable release.'
        }
        Write-WIDTerminalLog -LogPath $LogPath -Level INFO -Message "Latest stable release: $($release.tag_name)"

        $assetPattern = '^Microsoft\.WindowsTerminal_.+_8wekyb3d8bbwe\.msixbundle_Windows10_PreinstallKit\.zip$'
        $assets = @($release.assets | Where-Object { [string]$_.name -match $assetPattern })
        if ($assets.Count -ne 1) { throw "Expected one Windows 10 Preinstallation Kit asset; found $($assets.Count)." }
        $asset = $assets[0]
        $downloadUri = [uri][string]$asset.browser_download_url
        if ($downloadUri.Scheme -ne 'https' -or $downloadUri.Host -ine 'github.com' -or
            $downloadUri.AbsolutePath -notmatch '^/microsoft/terminal/releases/download/') {
            throw "Asset URL is outside the official Microsoft Terminal release path: '$downloadUri'."
        }
        $digestMatch = [regex]::Match([string]$asset.digest, '^sha256:([a-fA-F0-9]{64})$')
        if (-not $digestMatch.Success) { throw 'Release asset has no valid SHA-256 digest.' }
        $expectedHash = $digestMatch.Groups[1].Value.ToLowerInvariant()
        $expectedSize = 0L
        if (-not [long]::TryParse([string]$asset.size, [ref]$expectedSize) -or $expectedSize -le 0) {
            throw 'Release asset has no valid positive size.'
        }

        Write-WIDTerminalLog -LogPath $LogPath -Level INFO -Message "Preinstallation Kit asset: $($asset.name)"
        Write-WIDTerminalLog -LogPath $LogPath -Level INFO -Message "Asset URL: $downloadUri"
        Write-WIDTerminalLog -LogPath $LogPath -Level INFO -Message 'Downloading Windows Terminal Preinstallation Kit.'
        $downloaded = $false
        $downloadError = $null
        $previousProgressPreference = $ProgressPreference
        try {
            # Avoid the progress UI overhead in Windows PowerShell, especially on older hosts.
            $ProgressPreference = 'SilentlyContinue'
            for ($attempt = 1; $attempt -le 3; $attempt++) {
                try {
                    Invoke-WebRequest -Uri $downloadUri.AbsoluteUri -Headers @{ 'User-Agent' = $headers['User-Agent'] } -OutFile $archivePath -UseBasicParsing -ErrorAction Stop
                    if (-not (Test-Path -LiteralPath $archivePath -PathType Leaf)) { throw 'Download did not create the archive.' }
                    if ((Get-Item -LiteralPath $archivePath -ErrorAction Stop).Length -le 0) { throw 'Download created an empty archive.' }

                    $downloaded = $true
                    break
                }
                catch {
                    $downloadError = $_
                    Remove-Item -LiteralPath $archivePath -Force -ErrorAction SilentlyContinue
                    if ($attempt -lt 3) { Start-Sleep -Seconds (2 * $attempt) }
                }
            }
        }
        finally {
            $ProgressPreference = $previousProgressPreference
        }
        if (-not $downloaded) { throw "Preinstallation Kit download failed: $($downloadError.Exception.Message)" }

        $actualSize = (Get-Item -LiteralPath $archivePath -ErrorAction Stop).Length
        if ($actualSize -ne $expectedSize) { throw "Asset size mismatch: expected $expectedSize bytes, received $actualSize." }
        $actualHash = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()
        Write-WIDTerminalLog -LogPath $LogPath -Level INFO -Message "Asset size=$actualSize; SHA-256 expected=$expectedHash actual=$actualHash"
        if ($actualHash -ne $expectedHash) { throw 'Preinstallation Kit SHA-256 verification failed.' }

        Write-WIDTerminalLog -LogPath $LogPath -Level INFO -Message 'Checking ZIP integrity and extracting the Preinstallation Kit.'
        Test-WIDTerminalZipIntegrity -ArchivePath $archivePath
        Expand-WIDTerminalZipSafely -ArchivePath $archivePath -DestinationPath $extractedPath

        $extensions = @('.appx','.msix','.appxbundle','.msixbundle')
        $files = @(Get-ChildItem -LiteralPath $extractedPath -Recurse -File -ErrorAction Stop | Where-Object { $extensions -contains $_.Extension.ToLowerInvariant() })
        if ($files.Count -eq 0) { throw 'The Preinstallation Kit contains no MSIX/AppX package files.' }

        Write-WIDTerminalLog -LogPath $LogPath -Level INFO -Message 'Resolving bundle identity, license and dependencies from package manifests.'
        $packageCandidates = @()
        foreach ($file in $files) {
            try {
                $metadata = Get-WIDTerminalPackageInfo -PackagePath $file.FullName
                $versionObject = [version]$metadata.Version
                $packageArchitecture = if ($metadata.Architecture) { ConvertTo-WIDTerminalArchitecture -Architecture $metadata.Architecture } else { 'neutral' }
                $packageCandidates += [PSCustomObject]@{
                    Path = $file.FullName
                    IdentityName = $metadata.IdentityName
                    Publisher = $metadata.Publisher
                    Version = $metadata.Version
                    VersionObject = $versionObject
                    Architecture = $packageArchitecture
                    Metadata = $metadata
                }
            }
            catch {
                Write-WIDTerminalLog -LogPath $LogPath -Level INFO -Message "Ignoring package without usable identity metadata '$($file.Name)': $($_.Exception.Message)"
            }
        }

        $main = @($packageCandidates | Where-Object { $_.IdentityName -ieq 'Microsoft.WindowsTerminal' -and $_.Metadata.IsBundle })
        if ($main.Count -ne 1) { throw "Expected one Windows Terminal bundle by Identity Name; found $($main.Count)." }
        $bundle = $main[0]
        if (-not (Test-WIDTerminalPublisher -Publisher $bundle.Publisher)) {
            throw "Unexpected Windows Terminal publisher '$($bundle.Publisher)'."
        }
        $terminalVersion = [version]$bundle.Version
        Test-WIDTerminalSignature -Path $bundle.Path

        $appEntries = @($bundle.Metadata.BundlePackages | Where-Object { $_.Type -ieq 'application' -and $_.FileName })
        $compatibleEntries = @($appEntries | Where-Object {
            $entryArch = if ($_.Architecture) { ConvertTo-WIDTerminalArchitecture -Architecture $_.Architecture } else { 'neutral' }
            $entryArch -eq $targetArchitecture -or $entryArch -eq 'neutral'
        })
        if ($compatibleEntries.Count -eq 0) { throw "Terminal bundle has no application payload for '$targetArchitecture'." }

        $innerManifests = @()
        foreach ($entry in $compatibleEntries) {
            $inner = Get-WIDTerminalInnerPackageInfo -BundlePath $bundle.Path -EntryName $entry.FileName
            if ($inner.IdentityName -ine 'Microsoft.WindowsTerminal' -or -not (Test-WIDTerminalPublisher -Publisher $inner.Publisher)) {
                throw "Unexpected identity or publisher in bundle application entry '$($entry.FileName)'."
            }
            $innerManifests += $inner
        }

        $desktopMinimums = @()
        foreach ($inner in $innerManifests) {
            foreach ($family in @($inner.TargetDeviceFamilies | Where-Object { $_.Name -ieq 'Windows.Desktop' })) {
                $desktopMinimums += [version]$family.MinVersion
            }
        }
        if ($desktopMinimums.Count -eq 0) { throw 'Terminal manifest has no Windows.Desktop TargetDeviceFamily MinVersion.' }
        $minimumSupported = @($desktopMinimums | Sort-Object -Descending)[0]
        $targetVersion = [version]('10.0.{0}.0' -f $BuildNumber)
        if ($targetVersion -lt $minimumSupported) {
            throw "Windows Terminal $terminalVersion requires Windows.Desktop $minimumSupported or later; target image is $targetVersion."
        }

        $declarations = @()
        foreach ($inner in $innerManifests) { $declarations += @($inner.Dependencies) }
        $bundledNames = @($innerManifests | ForEach-Object { $_.IdentityName } | Sort-Object -Unique)
        $dependencyCandidates = @($packageCandidates | Where-Object { $_.Path -ne $bundle.Path })
        $dependencies = @(Resolve-WIDTerminalDependencies -Declarations $declarations -PackageCandidates $dependencyCandidates -TargetArchitecture $targetArchitecture -BundledIdentityNames $bundledNames)
        $licensePath = Get-WIDTerminalLicensePath -ExtractedPath $extractedPath -IdentityName $bundle.IdentityName -Publisher $bundle.Publisher

        foreach ($dependencyPath in $dependencies) {
            $candidate = $dependencyCandidates | Where-Object { $_.Path -eq $dependencyPath } | Select-Object -First 1
            if (-not $candidate -or -not (Test-WIDTerminalPublisher -Publisher $candidate.Publisher)) {
                throw "Dependency '$dependencyPath' has an untrusted or missing publisher."
            }
            Test-WIDTerminalSignature -Path $dependencyPath
        }

        Write-WIDTerminalLog -LogPath $LogPath -Level INFO -Message "Bundle identity=$($bundle.IdentityName); version=$terminalVersion; target architecture=$targetArchitecture"
        Write-WIDTerminalLog -LogPath $LogPath -Level INFO -Message "TargetDeviceFamily minimum=$minimumSupported; image version=$targetVersion"
        Write-WIDTerminalLog -LogPath $LogPath -Level INFO -Message "License=$licensePath"
        Write-WIDTerminalLog -LogPath $LogPath -Level INFO -Message "Dependencies=$(if ($dependencies.Count) { $dependencies -join '; ' } else { 'none declared' })"
        Write-WIDTerminalLog -LogPath $LogPath -Level INFO -Message "DISM backend=$(if ($UseNativeDism) { 'Native DISM' } else { 'PowerShell DISM with native fallback' })"

        $inventory = @(Get-WIDProvisionedAppxPackages -MountPath $MountPath -DismPath $DismPath -UseNativeDism:$UseNativeDism)
        $existing = @(Get-WIDTerminalBasePackageRecords -Inventory $inventory -IdentityName $bundle.IdentityName -Architecture $targetArchitecture)
        if ($existing.Count -gt 1) {
            throw ('Multiple base Terminal packages are present for architecture ' + $targetArchitecture + ': ' + (($existing | ForEach-Object { $_.PackageName }) -join '; '))
        }
        if ($existing.Count -eq 1) {
            $existingVersionText = [string]$existing[0].Version
            $existingVersion = [version]'0.0.0.0'
            if (-not [version]::TryParse($existingVersionText, [ref]$existingVersion)) {
                throw "Unable to determine existing Terminal version from '$($existing[0].PackageName)'."
            }
            if ($existingVersion -eq $terminalVersion) {
                Write-WIDTerminalLog -LogPath $LogPath -Level OK -Message "Windows Terminal already up to date: $existingVersion"
                return [PSCustomObject]@{ Status = 'AlreadyUpToDate'; Version = [string]$existingVersion; Architecture = $targetArchitecture }
            }
            if ($existingVersion -gt $terminalVersion) {
                Write-WIDTerminalLog -LogPath $LogPath -Level WARN -Message "Newer Terminal version $existingVersion is already provisioned; refusing downgrade."
                return [PSCustomObject]@{ Status = 'NewerVersionPreserved'; Version = [string]$existingVersion; Architecture = $targetArchitecture }
            }
            Write-WIDTerminalLog -LogPath $LogPath -Level INFO -Message "Removing exact older package '$($existing[0].PackageName)' version $existingVersion."
            Remove-WIDProvisionedAppxPackage -MountPath $MountPath -PackageName ([string]$existing[0].PackageName) -DismPath $DismPath -UseNativeDism:$UseNativeDism
        }

        Write-WIDTerminalLog -LogPath $LogPath -Level INFO -Message 'Provisioning Windows Terminal into offline image.'
        Add-WIDProvisionedAppxPackage -MountPath $MountPath -PackagePath $bundle.Path -LicensePath $licensePath -DependencyPackagePath $dependencies -DismPath $DismPath -UseNativeDism:$UseNativeDism -ExpectedIdentityName $bundle.IdentityName -ExpectedVersion ([string]$terminalVersion) -ExpectedArchitecture $targetArchitecture

        $finalInventory = @(Get-WIDProvisionedAppxPackages -MountPath $MountPath -DismPath $DismPath -UseNativeDism:$UseNativeDism)
        $final = @(Get-WIDTerminalBasePackageRecords -Inventory $finalInventory -IdentityName $bundle.IdentityName -Architecture $targetArchitecture -Version ([string]$terminalVersion))
        if ($final.Count -ne 1) {
            $found = @($finalInventory | Where-Object {
                ([string]$_.PackageName).StartsWith(('{0}_' -f $bundle.IdentityName), [System.StringComparison]::OrdinalIgnoreCase)
            } | ForEach-Object { $_.PackageName }) -join '; '
            throw "Provisioning finished but the expected base Terminal package was not uniquely verified. Expected version=$terminalVersion, architecture=$targetArchitecture; package records: $found"
        }

        Write-WIDTerminalLog -LogPath $LogPath -Level OK -Message "Windows Terminal provisioned and verified: $terminalVersion"
        return [PSCustomObject]@{ Status = 'Provisioned'; Version = [string]$terminalVersion; Architecture = $targetArchitecture }
    }
    catch {
        Write-WIDTerminalLog -LogPath $LogPath -Level ERROR -Message "Windows Terminal provisioning failed: $($_.Exception.Message)"
        throw
    }
    finally {
        if ($createdRunRoot -and (Test-Path -LiteralPath $runRoot)) {
            try {
                $directory = Get-Item -LiteralPath $runRoot -Force -ErrorAction Stop
                if ($directory.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                    throw 'Run directory became a reparse point; preserving it.'
                }
                Remove-Item -LiteralPath $runRoot -Recurse -Force -ErrorAction Stop
            }
            catch {
                Write-WIDTerminalLog -LogPath $LogPath -Level WARN -Message "Unable to clean temporary directory '$runRoot': $($_.Exception.Message)"
            }
        }
    }
}

Export-ModuleMember -Function ConvertTo-WIDTerminalArchitecture, Invoke-WIDWindowsTerminalProvisioning
