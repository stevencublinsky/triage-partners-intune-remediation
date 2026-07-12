<#
.SYNOPSIS
    Architecture-Aware Application Detection Script for Intune Win32
.DESCRIPTION
    Searches registry (x64 + Wow6432Node) and filesystem for application presence.
    Performs exact version comparison against minimum required version.
    Handles 32-bit/64-bit registry and filesystem redirection correctly.

    STDOUT: "Found" on success (Intune requirement)
    Exit 0: Application detected and meets version requirement
    Exit 1: Application not detected or version insufficient
.NOTES
    Must be run in System context (Intune IME default).
    No log output to STDOUT on failure — Intune expects empty output + non-zero exit.
    Version: 2.0.0
#>
[CmdletBinding()]
param(
    [Parameter()][string]$DisplayName = "Microsoft 365 Apps for Enterprise",
    [Parameter()][string]$MinimumVersion = "16.0.17000.00000",
    [Parameter()][string]$ExePath = "C:\Program Files\Microsoft Office\root\Office16\WINWORD.EXE",
    [Parameter()][string]$RegistryName = "Microsoft Office",
    [Parameter()][string]$LogPath = "C:\ProgramData\Microsoft\IntuneManagementExtension\Logs"
)

# --- Minimal logging to separate file (never pollutes STDOUT) ---
$LogFile = Join-Path $LogPath "TriagePartners_Detection.log"
function Write-DetectLog {
    param([string]$m)
    if (-not (Test-Path $LogPath)) { New-Item -ItemType Directory -Path $LogPath -Force | Out-Null }
    Add-Content -Path $LogFile -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') [DETECT] $m" -ErrorAction SilentlyContinue
}

Write-DetectLog "Detection started for: $DisplayName (min ver: $MinimumVersion)"

# --- Architecture Detection ---
$Is64BitOS = [Environment]::Is64BitOperatingSystem
$Arch = if ($Is64BitOS) { "x64" } else { "x86" }
Write-DetectLog "OS Architecture: $Arch"

# --- Registry Search Paths (F-13 remediation: both native and Wow6432Node) ---
$RegPaths = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*"
)
if ($Is64BitOS) {
    $RegPaths += "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
}

$Found = $false
$DetectedVersion = $null

foreach ($path in $RegPaths) {
    try {
        $Apps = Get-ItemProperty -Path $path -ErrorAction SilentlyContinue |
                Where-Object {
                    $_.DisplayName -like "*$DisplayName*" -or
                    $_.DisplayName -like "*$RegistryName*"
                }

        foreach ($app in $Apps) {
            $InstalledVersion = $app.DisplayVersion
            Write-DetectLog "Registry match: $($app.DisplayName) | Version: $InstalledVersion | Publisher: $($app.Publisher)"

            if ($InstalledVersion -and
                (try { [version]$InstalledVersion -ge [version]$MinimumVersion } catch { $false })) {
                $Found = $true
                $DetectedVersion = $InstalledVersion
                Write-DetectLog "VERSION MATCH: $InstalledVersion >= $MinimumVersion"
            } else {
                Write-DetectLog "Version mismatch or null: $InstalledVersion"
            }
        }
    } catch {
        Write-DetectLog "Registry read error on $path : $($_.Exception.Message)"
    }
}

# --- File System Validation (F-13: SysWOW64 redirection awareness) ---
if (-not $Found -and $ExePath) {
    $TestPath = $ExePath

    # Handle SysWOW64 redirect for 32-bit apps on x64 OS
    if ($Is64BitOS -and $ExePath -like "*System32*") {
        $TestPath = $ExePath -replace "System32", "SysWOW64"
        Write-DetectLog "Checking SysWOW64 redirect: $TestPath"
    }

    if (Test-Path -Path $TestPath) {
        try {
            $FileInfo = Get-ItemProperty -Path $TestPath
            $FileVersion = $FileInfo.VersionInfo.FileVersion
            Write-DetectLog "File found: $TestPath | FileVersion: $FileVersion"

            if ($FileVersion -and
                (try { [version]$FileVersion -ge [version]$MinimumVersion } catch { $false })) {
                $Found = $true
                $DetectedVersion = $FileVersion
            }
        } catch {
            Write-DetectLog "File version read error: $($_.Exception.Message)"
        }
    } else {
        Write-DetectLog "File not found: $TestPath"
    }
}

# --- Output & Exit (Intune contract) ---
if ($Found) {
    # CRITICAL: Only STDOUT output on success. Intune reads this string.
    Write-Output "Found"
    Write-DetectLog "DETECTION SUCCESS: Found v$DetectedVersion. Exiting 0."
    exit 0
} else {
    # No STDOUT on failure. Intune expects empty output + non-zero exit code.
    Write-DetectLog "DETECTION FAILURE: Not found or version insufficient. Exiting 1."
    exit 1
}
