<#
Intune Emergency Patching Script for Thrd Party Applications (Reusable)

COMPATIBLE WITH: Windows 10, Windows 11, Windows 365

By Christian Dwyer 

5/2/26

This is a custom detection script for third party applications in Intune.

To force an emergency patch for a third party application that is otherwise
only in the company portal and therefore optional the patching strategy is:

1. Update the company portal installer to the new version including the 
detection rule ensuring it is version specific.

2. Create a second app in Intune with the same package installer but
set the detection method as a custom script using this script ensuring the 
variables for application name and version have been correctly set - but 
include 'emergency patch' in the app name.

3. If the company portal version is available to all users, make this patch
required for all users and the same if the CP version is using all devices or
the grpaz_int_autopilot_devices group


Because the detection script is run before and after the app install, it returns 
"installed" if there is the correct version already installed, it also returns 
"installed" if there is no version at all installed, therefore stopping a rollout
to users not using the app. The only time the script returns "not installed" 
(therefore triggering an install) if the app is installed but the version is lower
than the required version.


Behavior:
- Returns "installed" (exit 0) if:
    - The app is NOT installed at all, OR
    - The installed version = TargetVersion, OR
    - The installed version > TargetVersion  (treat newer as compliant)
- Returns "not installed" (exit 1) if:
    - The app is installed but the version < TargetVersion


Notes:
- Set $AppNamePattern to a case-insensitive regex that matches DisplayName of the app.
  Examples:
    - 'Notepad\+\+'           (escape + in regex)
    - '^Google Chrome'        (expression for strings beginning with "Google Chrome")
    - 'Edge$'                 (expression for strings ending with "Edge")
      
- Checks both 64-bit and 32-bit uninstall registry hives for HKLM and HKCU.
- If multiple instances are found, it uses the highest version detected.
- Fail-safe: on unexpected errors, treats as "installed" to avoid accidental broad rollouts.

#>

# ------------------------ CONFIGURE THESE VARS DEPENDING ON APP NAME AND VERSION DESIRED ------------------------


# Regex pattern to match DisplayName (NOT case-sensitive) 

$AppNamePattern = 'Notepad\+\+'



# Target version you want to enforce as minimum

$TargetVersion  = [version]'8.9.1'


# -----------------------------------------------------------------------------------------------------------------

# Registry paths to search (machine + user, 64-bit + 32-bit views)
$UninstallPaths = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
    'HKCU:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
)

# Helper to safely try converting DisplayVersion to [version]
function Convert-ToVersion {
    param([string]$DisplayVersion)
    try {
        if ([string]::IsNullOrWhiteSpace($DisplayVersion)) { return $null }
        $normalized = $DisplayVersion -replace ',', '.'
        return [version]$normalized
    } catch {
        return $null
    }
}

try {
    $foundVersions = @()

    foreach ($path in $UninstallPaths) {
        if (-not (Test-Path -LiteralPath $path)) { continue }
        try {
            Get-ChildItem -LiteralPath $path -ErrorAction Stop | ForEach-Object {
                try {
                    $props = Get-ItemProperty -LiteralPath $_.PsPath -ErrorAction Stop
                    $name = $props.DisplayName
                    if ($null -ne $name -and ($name -match $AppNamePattern)) {
                        $ver = Convert-ToVersion $props.DisplayVersion
                        if ($ver) { $foundVersions += $ver }
                    }
                } catch {
                    # Ignore individual subkey read errors
                }
            }
        } catch {
            # Ignore hive read errors
        }
    }

    # If the app is not installed anywhere -> treat as compliant
    if (-not $foundVersions -or $foundVersions.Count -eq 0) {
        Write-Output "installed"
        exit 0
    }

    # If multiple, take the highest (e.g., x86 + x64)
    $installedVersion = $foundVersions | Sort-Object -Descending | Select-Object -First 1

    if ($installedVersion -lt $TargetVersion) {
        Write-Output "not installed"
        exit 1
    } else {
        # Equal or greater than target is treated as compliant
        Write-Output "installed"
        exit 0
    }
}
catch {
    # Fail-safe: treat as installed to avoid unintentional broad installs on script error
    Write-Output "installed"
    exit 0
}