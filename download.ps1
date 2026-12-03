# Download the current fork's script and its companion files.
$scriptUrl = "https://raw.githubusercontent.com/YAGOPOP/Windows-ISO-Debloater/main/isoDebloaterScript.ps1"
$autounattendXmlUrl = "https://raw.githubusercontent.com/YAGOPOP/Windows-ISO-Debloater/main/autounattend.xml"

$scriptDirectory = Join-Path -Path $env:TEMP -ChildPath "WID\Sctipt"

New-Item -ItemType Directory -Path $scriptDirectory -Force -ErrorAction Stop | Out-Null

$scriptPath = Join-Path -Path $scriptDirectory -ChildPath "isoDebloaterScript.ps1"
$xmlPath = Join-Path -Path $scriptDirectory -ChildPath "autounattend.xml"

Invoke-WebRequest -Uri $scriptUrl -OutFile $scriptPath -UseBasicParsing -ErrorAction Stop
Invoke-WebRequest -Uri $autounattendXmlUrl -OutFile $xmlPath -UseBasicParsing -ErrorAction Stop

# Download a repository directory recursively while preserving its structure.
function Download-GitHubDirectory {
    param(
        [Parameter(Mandatory = $true)]
        [string]$RepositoryPath,

        [Parameter(Mandatory = $true)]
        [string]$DestinationPath
    )

    $encodedPath = (($RepositoryPath -split "/") | ForEach-Object {
        [uri]::EscapeDataString($_)
    }) -join "/"

    $apiUrl = "https://api.github.com/repos/YAGOPOP/Windows-ISO-Debloater/contents/$encodedPath?ref=main"
    $items = Invoke-RestMethod -Uri $apiUrl -Headers @{
        "User-Agent" = "Windows-ISO-Debloater-Bootstrap"
    } -ErrorAction Stop

    foreach ($item in @($items)) {
        if ($item.type -eq "dir") {
            $subdirectory = Join-Path -Path $DestinationPath -ChildPath $item.name
            New-Item -ItemType Directory -Path $subdirectory -Force -ErrorAction Stop | Out-Null

            Download-GitHubDirectory -RepositoryPath $item.path -DestinationPath $subdirectory
        }
        elseif ($item.type -eq "file") {
            $destinationFile = Join-Path -Path $DestinationPath -ChildPath $item.name
            Invoke-WebRequest -Uri $item.download_url -OutFile $destinationFile -UseBasicParsing -ErrorAction Stop
        }
    }
}

$dataDirectory = Join-Path -Path $scriptDirectory -ChildPath "Data"
New-Item -ItemType Directory -Path $dataDirectory -Force -ErrorAction Stop | Out-Null
Download-GitHubDirectory -RepositoryPath "Data" -DestinationPath $dataDirectory

$modulesDirectory = Join-Path -Path $scriptDirectory -ChildPath "Modules"
New-Item -ItemType Directory -Path $modulesDirectory -Force -ErrorAction Stop | Out-Null
Download-GitHubDirectory -RepositoryPath "Modules" -DestinationPath $modulesDirectory

function Test-WindowsTerminalInstalled {
    $terminalPath = "$env:LocalAppData\Microsoft\WindowsApps\wt.exe"
    return (Test-Path -Path $terminalPath)
}

if (Test-WindowsTerminalInstalled) {
    Start-Process -FilePath "$env:LocalAppData\Microsoft\WindowsApps\wt.exe" -ArgumentList "powershell -NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`"" -Verb RunAs
} else {
    Start-Process -FilePath "PowerShell" -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`"" -Verb RunAs
}
Start-Sleep -Milliseconds 200
Exit
