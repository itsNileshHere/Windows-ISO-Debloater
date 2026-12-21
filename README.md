# Windows-ISO-Debloater

![Stars](https://img.shields.io/github/stars/YAGOPOP/Windows-ISO-Debloater?style=for-the-badge)
![License](https://img.shields.io/github/license/YAGOPOP/Windows-ISO-Debloater?style=for-the-badge)

## Overview

A PowerShell utility for customizing Windows installation media. It can remove selected preinstalled AppX packages and Windows capabilities, optionally run a separate low-level Windows package removal workflow, apply registry defaults, optionally remove selected AI components, integrate storage drivers, and create a bootable ISO.

This fork aims to avoid fragile or undocumented system manipulation where practical. Review the changes described below before using the generated image: several existing customization choices remain opinionated and are not enabled through the main question list.

## Current behavior and important caveats

### Changes removed from this fork

The following mechanisms have been removed:

- Game Bar protocol redirection (`ms-gamebar*`) to `systray.exe` and the WinRT Game Bar activation/PresenceWriter overrides in `autounattend.xml`.
- Internal Windows Update Orchestrator `UScheduler` marker deletion and the fabricated `workCompleted=1` flags for Dev Home and Outlook.
- Registry/filesystem ownership takeover helpers, `SeTakeOwnershipPrivilege` activation, and their `takeown.exe`/`icacls.exe` fallback code.
- Fake Windows hardware-eligibility values, AppCompat marker deletion, and changes intended to hide unsupported-hardware notifications.

### Options that remain

- **AppX applications:** removal is enabled by default. Choose a Recommended profile, an interactive keep list, or a reusable custom JSON profile. The workflow inventories the mounted image first, removes only catalogued optional apps excluded from the keep profile, and preserves unknown packages by default.
- **Windows Terminal:** on Windows 10 images (builds below 22000), the script offers to provision the latest stable Microsoft Windows Terminal into the offline `install.wim` after AppX cleanup. The default answer is Yes; use `-InstallWindowsTerminal no` to opt out. The Preinstallation Kit is checked by asset size and SHA-256, package identity/publisher/signature and manifests, with dependencies selected for the target image architecture. Windows 11 images are left unchanged by this option.
- **Windows capabilities:** removal is enabled by default and uses an inventory-driven keep-profile workflow. The script inventories installed capabilities from the mounted image, matches known entries against `Data/CapabilityCatalog.json`, and removes known optional capabilities excluded from the selected profile. Unknown and ambiguous capabilities are preserved by default. Choose a Recommended profile, an interactive keep list, or a reusable custom JSON profile.
- **Low-level Windows packages:** these are independent from Capabilities and use their own inventory/catalog/keep-profile workflow. Only known packages whose DISM state is exactly `Installed` are eligible for removal; unknown, ambiguous, invalid, superseded, staged, pending, and other non-Installed records are preserved. Removal is **disabled by default**. Enable it with `-WindowsPackagesRemove yes` and choose a Recommended, Interactive, or CustomProfile keep list.
- **AI components:** enabled by default on Windows 11 builds (22000 or later). When enabled, the script removes matching provisioned AppX packages and applies the related AI settings. Use `-AIRemove no` to skip this step.
- **Windows Setup hardware checks:** the bypass is enabled by default and writes the five `LabConfig` values (TPM, Secure Boot, storage, CPU, and RAM checks) to the Windows Setup environment in `boot.wim` index 2. Use `-TPMBypass no` to skip it. It does not fake hardware eligibility or suppress compatibility warnings. Installing on unsupported hardware remains unsupported and may affect compatibility, servicing, or updates.
- **Optimized image mounting:** enabled by default. The script mounts `install.wim` and `boot.wim` with the DISM `-Optimize` / `/Optimize` option to reduce initial mount time; the first access to some directories can take longer. Disable it with `-OptimizeMount no`.
- **Automatic Windows Updates:** disabled by default through the `NoAutoUpdate=1` policy at `WindowsUpdate\AU`. This disables automatic updates; it does not stop the Windows Update service. Use `-DisableAutoUpdate no` to leave this policy unchanged.
- **OOBE region:** by default, the script sets Netherlands as the default country/region on the OOBE selection screen using `Oobe.xml` and GeoID `176`. The user can still select another region. Use `-NetherlandsRegion no` to leave the region unchanged. This does not change Windows display language or keyboard layout.
- **Device Encryption:** by default, the script writes `PreventDeviceEncryption=1` to prevent automatic Device Encryption on new installations. This does not decrypt or change already-encrypted drives.
- **OneDrive:** OneDrive is **not uninstalled**. The script still removes its default-profile startup entry and applies policy values that disable file sync and block Known Folder Move opt-in. These OneDrive restrictions are currently applied unconditionally.
- **Game capture:** GameDVR capture is disabled in the default user profile, and the `BcastDVRUserService` and `GameBarPresenceWriter` services are disabled. The Game Bar protocol/WinRT redirection described above has been removed; these separate GameDVR/Game Mode defaults remain.
- **Privacy and UI defaults:** registry settings still limit advertising/consumer suggestions and set `AllowTelemetry=0`. That value requests the minimum diagnostic-data level available to the Windows edition; it should not be read as a guarantee of zero telemetry.
- **OOBE:** the included answer file and offline OOBE registry values retain the current local-account/network setup behavior, including the `BypassNRO` values. Review `autounattend.xml` before using it in a managed or unattended deployment.
- **Component cleanup:** the script still runs DISM `/StartComponentCleanup /ResetBase` before exporting the image. ResetBase prevents uninstalling updates that have been integrated into the component store.
- **Driver integration:** when enabled, the script downloads the Drivers directory from the repository's moving `main` branch and passes `-ForceUnsigned` to DISM. Use this only with driver packages from a source you trust; this path does not pin the archive to a specific commit or verify its hash.

Microsoft Edge, Edge Update, and WebView2 Runtime are preserved by the current removal patterns.

## Tested versions

The original upstream README lists the following test images:

- **Windows 10:** Version 22H2 (Build 19045.3757)
- **Windows 11:** Version 24H2 (Build 26100.1742)

Those are upstream test notes, not a claim that every change in this fork has been independently re-tested against each build. Test the script with the exact Windows ISO you intend to deploy.

## Quick installation

Clone this fork so that the script has access to the accompanying data, profiles, and other repository files:

```powershell
git clone https://github.com/YAGOPOP/Windows-ISO-Debloater.git
Set-Location Windows-ISO-Debloater
```

Launch PowerShell as **Administrator** from the repository directory and run:

```powershell
.\isoDebloaterScript.ps1
```

You can also use **Code → Download ZIP** on [this repository](https://github.com/YAGOPOP/Windows-ISO-Debloater), extract the archive, and run the script from the extracted directory.

### Command-line arguments

```powershell
# Syntax
.\isoDebloaterScript.ps1 [OPTIONS]

# Required for automated mode
-noPrompt                         # Run without interactive prompts
-isoPath "path\to\windows.iso"   # Source Windows ISO
-winEdition 6                      # Numeric image index to process (from the listed install.wim/install.esd images)
-outputISO "D:\ISO\output.iso"  # Destination ISO (required with -noPrompt)

# Optional customization parameters
-useDISM "yes"                    # Use native DISM.exe instead of PowerShell DISM cmdlets
                                  # Default: no; PowerShell cmdlets are tried first, with native DISM fallback
-OptimizeMount "yes"              # Use DISM -Optimize when mounting install.wim and boot.wim [Default: yes]
-DisableAutoUpdate "yes"          # Set Windows Update policy NoAutoUpdate=1 [Default: yes]
-NetherlandsRegion "yes"          # Set Netherlands (GeoID 176) as the OOBE default region [Default: yes]
-AppxRemove "yes"                 # Enable provisioned AppX removal [Default: yes]
-AppxMode "Recommended"           # Recommended, Interactive, or CustomProfile
-AppxProfilePath "path\profile.json" # JSON keep profile; used with CustomProfile (relative paths use the current directory)
-InstallWindowsTerminal "yes" # Provision latest stable Windows Terminal on Windows 10 [Default: yes]
-CapabilitiesRemove "yes"         # Enable Windows capability removal only [Default: yes]
-CapabilitiesMode "Recommended"   # Recommended, Interactive, or CustomProfile
-CapabilitiesProfilePath "path\profile.json" # Capability JSON keep profile; used with CustomProfile
-WindowsPackagesRemove "yes"      # Enable Windows package keep-profile workflow [Default: no]
-WindowsPackagesMode "Recommended" # Recommended, Interactive, or CustomProfile
-WindowsPackagesProfilePath "path\profile.json" # Windows package JSON keep profile; used with CustomProfile
-AIRemove "yes"                   # Remove optional AI components on Windows 11 [Default: yes]
-TPMBypass "yes"                  # Apply LabConfig setup-check bypass [Default: yes]
-DisableDeviceEncryption "yes"    # Prevent automatic Device Encryption [Default: yes]
-UserFoldersEnable "yes"          # Restore user folders in Explorer [Default: yes]
-DriverIntegrate "yes"            # Integrate drivers from the Drivers folder [Default: no]
-ESDConvert "yes"                 # Convert install.wim to install.esd [Default: no]
-useOscdimg "yes"                 # Use oscdimg.exe to create the ISO [Default: yes]
```

When `-noPrompt` is used, `-isoPath`, `-winEdition`, and `-outputISO` are required. `-winEdition` must be a positive numeric image index from the displayed `install.wim`/`install.esd` list; localized edition names are not accepted. Any optional setting not supplied uses its documented default; AppX, Windows capability, and Windows package removal use their respective Recommended profiles when enabled. The Interactive AppX, Capabilities, and Windows Packages modes require a desktop session and cannot be combined with `-noPrompt`. For unattended CustomProfile mode, supply the matching `-AppxProfilePath`, `-CapabilitiesProfilePath`, or `-WindowsPackagesProfilePath`. Windows Packages removal is disabled by default and runs only when `-WindowsPackagesRemove yes` is supplied. In interactive mode, the script asks about the options that have prompts and opens a **Save As** dialog for the output ISO.

Examples:

```powershell
# Interactive mode with the AppX mode prompt
.\isoDebloaterScript.ps1

# Use the recommended AppX keep profile
.\isoDebloaterScript.ps1 -AppxMode Recommended

# Skip Windows Terminal provisioning (enabled by default on Windows 10 images)
.\isoDebloaterScript.ps1 -InstallWindowsTerminal no

# Interactively choose which discovered AppX applications to keep
.\isoDebloaterScript.ps1 -AppxMode Interactive

# Apply a saved custom AppX keep profile
.\isoDebloaterScript.ps1 -AppxMode CustomProfile -AppxProfilePath ".\Profiles\AppX\MyProfile.json"

# Interactively choose which installed Windows capabilities to keep
.\isoDebloaterScript.ps1 -CapabilitiesMode Interactive

# Apply the recommended capability keep profile
.\isoDebloaterScript.ps1 -CapabilitiesMode Recommended

# Apply a saved custom capability keep profile
.\isoDebloaterScript.ps1 -CapabilitiesMode CustomProfile -CapabilitiesProfilePath ".\Profiles\Capabilities\MyProfile.json"

# Enable Windows package removal and use the Recommended keep profile
.\isoDebloaterScript.ps1 -WindowsPackagesRemove yes -WindowsPackagesMode Recommended

# Interactively choose which installed Windows package groups to keep
.\isoDebloaterScript.ps1 -WindowsPackagesRemove yes -WindowsPackagesMode Interactive

# Apply a saved custom Windows package keep profile
.\isoDebloaterScript.ps1 -WindowsPackagesRemove yes -WindowsPackagesMode CustomProfile -WindowsPackagesProfilePath ".\Profiles\WindowsPackages\MyProfile.json"

# Fully automated with the recommended AppX profile and defaults for other optional settings
.\isoDebloaterScript.ps1 -noPrompt -isoPath "C:\ISO\Windows.iso" -winEdition 6 -outputISO "D:\ISO\Windows-custom.iso"

# Disable optimized image mounting and allow automatic Windows Updates
.\isoDebloaterScript.ps1 -OptimizeMount no -DisableAutoUpdate no

# Leave the OOBE region unchanged
.\isoDebloaterScript.ps1 -NetherlandsRegion no

# Skip the Windows Setup hardware-check bypass
.\isoDebloaterScript.ps1 -isoPath "C:\ISO\Windows.iso" -TPMBypass no

# Allow Windows to use its default automatic Device Encryption behavior
.\isoDebloaterScript.ps1 -DisableDeviceEncryption no

# Remove optional AI components
.\isoDebloaterScript.ps1 -AIRemove yes

# Integrate Intel RST/VMD drivers
.\isoDebloaterScript.ps1 -isoPath "C:\ISO\Windows.iso" -DriverIntegrate yes
```

## Step-by-step usage

1. Launch the script from an elevated PowerShell session.
2. Select the source Windows ISO and the Windows image/edition to process.
3. Review the removal and customization options.
4. The script mounts the image, applies the selected changes, and exports the modified image.
5. In interactive mode, choose the output location in the **Save As** dialog. In automated mode, provide `-outputISO`.

A bare output filename is saved beside the script. A relative path containing a directory is resolved from the current working directory. An absolute path is used as supplied.

The optimized mount option uses the DISM `-Optimize` PowerShell switch (or `/Optimize` with native DISM; there is no `-Optimized` cmdlet switch). It reduces initial mount time by deferring some work until directories are first accessed. The Windows Update option sets the documented machine policy `NoAutoUpdate=1`; manual update checks may still be initiated by an administrator. The Netherlands option writes an `Oobe.xml` file to `Windows\\System32\\Oobe\\Info` with `<location>176</location>`, which preselects the country/region but does not force the user to keep it.

## AppX profiles and package removal

AppX removal is inventory-driven. After mounting the selected Windows image, the script queries its provisioned AppX packages and matches their `DisplayName` values against `Data/AppXCatalog.json`.

Choose an AppX mode when prompted:

- **Recommended:** applies `Profiles/AppX/Recommended.json`. It preserves the previous default set of known optional-app removals, but does not remove packages that are not in the catalog.
- **Interactive:** opens a checklist of applications actually found in the selected image. Checked applications are kept. Unchecking a known optional application schedules it for removal; unknown applications are kept unless explicitly unchecked. Protected catalog entries cannot be unchecked.
- **CustomProfile:** loads a JSON keep profile. In interactive mode, the profile picker can be used; in automated mode, provide `-AppxProfilePath`.

The interactive checklist starts with the keep set from `Profiles/AppX/Recommended.json`; its **Recommended** button reapplies that same profile. Catalog entries describe known packages and matching aliases, while the profile alone defines which IDs are kept by default. The catalog's `Protected` flag remains a hard removal safeguard. The checklist can save the selection as a reusable JSON profile. Profiles use stable catalog IDs rather than package-version-specific `PackageName` values. `PackageName` remains an internal DISM identifier and is not used as the user-facing application name.

Example custom profile:

```json
{
  "SchemaVersion": 1,
  "Name": "My workstation",
  "Keep": [
    "calculator",
    "notepad",
    "quick-assist",
    "windows-web-experience"
  ]
}
```

A custom profile with an empty `Keep` array is rejected unless it explicitly contains `"RemoveAllKnown": true`. The interactive profile saver sets this flag when the user explicitly chooses to keep no known applications. Unknown applications are preserved by default; they can be explicitly selected for removal in the interactive checklist and are then recorded by their `DisplayName` identity. Inventory records missing either `DisplayName` or `PackageName` are preserved.

The AppX catalog contains metadata for known provisioned applications; it does not contain a default keep/remove setting. `Profiles/AppX/Recommended.json` is the source of the default keep set used both by Recommended mode and by the initial state and **Recommended** button in the interactive checklist. Windows Security is marked `Protected` and cannot be removed through this workflow. AI-related AppX packages are shown as managed by the separate AI option and are not independently removable through the AppX checklist.

Windows Capabilities and low-level Windows Packages are intentionally managed separately. Each category has its own inventory, catalog, keep profiles, interactive selector, and removal workflow.

## Windows capability profiles

Capability removal is inventory-driven. After mounting the selected Windows image, the script queries `Get-WindowsCapability` and considers only records whose state is `Installed`. Installed capability names are matched against `Data/CapabilityCatalog.json`; language-specific entries use the image language detected from the mounted image.

Choose a capability mode when prompted:

- **Recommended:** applies `Profiles/Capabilities/Recommended.json`. It preserves protected capabilities such as Windows Hello Face and removes the known optional capabilities that are not in the profile. Unknown or ambiguous capabilities are preserved.
- **Interactive:** opens a checklist of capabilities actually installed in the selected image. Checked entries are kept. Unchecking a known optional capability schedules it for removal; unknown capabilities are kept unless explicitly unchecked. Protected capabilities cannot be unchecked.
- **CustomProfile:** loads a JSON keep profile. In interactive mode, the profile picker can be used; in automated mode, provide `-CapabilitiesProfilePath`.

The interactive checklist starts with the keep set from `Profiles/Capabilities/Recommended.json`; its **Recommended** button reapplies that profile. The capability catalog contains metadata and matching patterns only; the Recommended profile defines which catalog IDs are kept by default. `Protected` remains a hard removal safeguard. The checklist can save a reusable JSON profile. Profiles use stable catalog IDs rather than version-specific capability names. The actual capability `Name` remains an internal servicing identifier and is passed to `Remove-WindowsCapability`.

Example custom profile:

```json
{
  "SchemaVersion": 1,
  "Name": "My workstation",
  "Keep": [
    "hello-face"
  ]
}
```

A custom profile with an empty `Keep` array is rejected unless it explicitly contains `"RemoveAllKnown": true`. Unknown capabilities are preserved by default; they can be explicitly selected for removal in the interactive checklist and are then recorded by their exact capability name. Invalid or ambiguously matched inventory entries are also preserved.

The capability catalog describes the known capability identities and matching patterns. It does not define default keep behavior; `Profiles/Capabilities/Recommended.json` is the source of the default keep set. Windows Hello Face is marked `Protected` and cannot be removed through this workflow. Windows Packages are managed independently through `Data/WindowsPackageCatalog.json` and `Profiles/WindowsPackages/Recommended.json`.


## Windows package profiles

Windows package removal is inventory-driven. After mounting the selected Windows image, the script queries `Get-WindowsPackage` once and matches package identities against `Data/WindowsPackageCatalog.json`. Language-specific package entries use the language detected from the selected image.

Only package records whose `PackageState` is exactly `Installed` can enter the removal plan. Records in other states (including superseded, staged, install-pending, or uninstall-pending states), records with missing identifiers/state, unknown package identities, and ambiguous catalog matches are preserved. A logical catalog entry can contain multiple installed package records (for example, versions or architecture variants); the profile acts on the logical entry, while the actual `PackageName` values remain internal servicing identifiers.

Windows package removal is disabled by default. Enable it with `-WindowsPackagesRemove yes`, then choose a mode. The package catalog contains metadata and matching patterns only; `Profiles/WindowsPackages/Recommended.json` defines the default keep set used by Recommended mode and by the interactive checklist's initial state and **Recommended** button:

- **Recommended:** applies `Profiles/WindowsPackages/Recommended.json`. It removes the known optional packages from the previous package list, while preserving Windows Hello Face and all unknown or non-Installed records.
- **Interactive:** opens a checklist of known optional package groups actually present in the image. Checked groups are kept; unchecked groups are scheduled for removal. Protected groups cannot be unchecked. The selector can save a reusable JSON profile.
- **CustomProfile:** loads a JSON keep profile. In automated mode, provide `-WindowsPackagesProfilePath`.

Example custom profile:

```json
{
  "SchemaVersion": 1,
  "Name": "My workstation",
  "Keep": [
    "windows-hello-face",
    "media-player-legacy"
  ]
}
```

A custom profile with an empty `Keep` array is rejected unless it explicitly contains `"RemoveAllKnown": true`. The interactive profile saver sets this flag when the user explicitly chooses to keep no known package groups. Unknown and ambiguous package records are never implicitly removed by these profiles. The package workflow shows an inventory summary and a removal preview before confirmation, reports each result as it completes, and includes the actual DISM failure message for unsuccessful package records.

The catalog carries forward the package families previously targeted by the legacy patterns: Internet Explorer, language handwriting/OCR/speech/text-to-speech, legacy Media Player, Steps Recorder, Math Input Panel, extended wallpaper content, and WordPad. Windows Hello Face is included as a protected catalog entry because the old script explicitly warned that removing it could break Windows Hello. The catalog contains no keep/remove defaults.

## ISO creation

The script supports two ISO creation methods.

### Oscdimg (default)

The script uses Microsoft's `oscdimg.exe` to create bootable ISO images. If it is not already available, the script downloads it. To select this method explicitly:

```powershell
.\isoDebloaterScript.ps1 -useOscdimg yes
```

When Windows ADK Deployment Tools are installed, the script discovers the ADK root through the `KitsRoot10` registry value and searches the architecture-specific Deployment Tools directories for `oscdimg.exe`. It uses the installed ADK copy automatically. If no installed copy is found, the script retains its existing download fallback and stores the executable in the temporary workspace.

Native DISM selection uses the same shared ADK discovery module. The script compares the discovered ADK DISM file version with the inbox Windows DISM version and selects the newer executable. If no newer ADK DISM is found, it uses the inbox copy. PowerShell DISM cmdlets remain available unless native DISM is explicitly requested or used as a fallback.

The discovery code is organized under `Modules/AdkResolver`, `Modules/DismResolver`, and `Modules/OscdimgResolver`. The bootstrap downloader fetches the complete `Modules` directory recursively.

### IMAPI2FS (alternative)

The alternative method uses the [IMAPI2FS Windows interface](https://learn.microsoft.com/en-us/windows/win32/api/_imapi/) through native Windows COM objects:

```powershell
.\isoDebloaterScript.ps1 -useOscdimg no
```

This method is experimental and may not work in every environment.

## Support and credits

If this project is useful, consider giving it a star on GitHub.

- [tiny11builder](https://github.com/ntdevlabs/tiny11builder) — inspiration and approach.
- [Winaero](https://winaero.com/) — registry customization references.
- [RemoveWindowsAI](https://github.com/zoicware/RemoveWindowsAI) — AI-removal references.
- Microsoft — Windows ADK and deployment tools.

## Disclaimer

This script modifies Windows installation images and registry hives. Changes can affect Windows features, compatibility, servicing, and future updates. Review the script and test the resulting ISO before deploying it.

- Use at your own risk.
- Back up important data before installing a modified Windows image.
- A hardware-check bypass does not make an unsupported PC supported.

## License

This project is licensed under the [GPL-3.0 License](LICENSE).
