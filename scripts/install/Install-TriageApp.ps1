<#
.SYNOPSIS
    Production-Grade Win32 App Installation Wrapper for Intune
.DESCRIPTION
    Enterprise installation wrapper with:
    - Enterprise Logging Standard compliance
    - Process conflict detection (F-12 remediation)
    - Metered connection checking (F-15 remediation)
    - Architecture awareness
    - Return code mapping to Intune behaviors
    - Idempotent uninstall support
.PARAMETER AppName
    Application identifier for logging and registry tracking.
.PARAMETER InstallerPath
    Path to the native installer (MSI, EXE, or ODT setup).
.PARAMETER ConfigXml
    Path to configuration XML (for ODT deployments).
.PARAMETER Uninstall
    Switch to run in uninstall mode.
.PARAMETER UninstallXml
    Path to uninstall configuration XML (for ODT).
.EXAMPLE
    .\Install-TriageApp.ps1 -AppName "M365Apps" -InstallerPath "setup.exe" -ConfigXml "configuration.xml"
.NOTES
    Version: 2.0.0
    System context only. Requires HKLM write access.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$AppName,
    [Parameter(Mandatory)][string]$InstallerPath,
    [Parameter()][string]$ConfigXml,
    [switch]$Uninstall,
    [Parameter()][string]$UninstallXml
)

# --- Setup Environment ---
$env:IntuneAppName = $AppName
$StagingDir = Split-Path -Parent $InstallerPath
if (-not $StagingDir) { $StagingDir = $PSScriptRoot }

# --- Import Logging Standard ---
$LoggingModule = "..\modules\TriagePartners-LoggingStandard.psm1"
if (Test-Path $LoggingModule) {
    Import-Module $LoggingModule -Force
} else {
    function Write-TriageLog { param([string]$Message,[string]$Level="INFO",[string]$Component="Default") Write-Host "[$Level] [$Component] $Message" }
    function Invoke-TriageProcess { param([string]$FilePath,[string]$Arguments,[int]$TimeoutSeconds=7200,[string]$Component="ProcessRunner")
        $p = Start-Process -FilePath $FilePath -ArgumentList $Arguments -Wait -PassThru -NoNewWindow
        return @{ ExitCode = $p.ExitCode; StdOut = ""; StdErr = "" }
    }
    function Test-MeteredConnection { return $false }
}

$Component = "Install-$AppName"
Write-TriageLog -Message "=== Installation wrapper started. App: $AppName | Uninstall: $Uninstall ===" -Level "INFO" -Component $Component

# --- Validate installer exists ---
if (-not (Test-Path $InstallerPath)) {
    Write-TriageLog -Message "Installer not found: $InstallerPath" -Level "ERROR" -Component $Component
    exit 1
}

# --- Metered Connection Check (F-15) ---
if (Test-MeteredConnection -Component $Component) {
    Write-TriageLog -Message "Metered connection detected. Large downloads may incur charges. Proceeding with caution." -Level "WARN" -Component $Component
    # For critical apps, uncomment to abort:
    # Write-TriageLog -Message "Aborting on metered connection per enterprise policy." -Level "ERROR" -Component $Component
    # exit 1
}

# --- Architecture Detection ---
$Is64BitOS = [Environment]::Is64BitOperatingSystem
$Arch = if ($Is64BitOS) { "x64" } else { "x86" }
Write-TriageLog -Message "Architecture: $Arch | Installer: $InstallerPath" -Level "INFO" -Component $Component

# --- Process Conflict Detection (F-12) ---
$AppSpecificConflicts = switch -Wildcard ($AppName) {
    "*M365*"     { @("outlook","teams","winword","excel","powerpnt","onenote","msaccess") }
    "*Teams*"    { @("teams","Teams") }
    "*OneDrive*" { @("OneDrive","FileCoAuth") }
    default      { @() }
}

$ConflictingProcs = foreach ($proc in $AppSpecificConflicts) {
    Get-Process -Name $proc -ErrorAction SilentlyContinue
}

if ($ConflictingProcs) {
    Write-TriageLog -Message "Conflicting processes detected: $($ConflictingProcs.Name -join ', '). Requesting termination." -Level "WARN" -Component $Component
    foreach ($proc in $ConflictingProcs) {
        try {
            Stop-Process -Id $proc.Id -Force -ErrorAction Stop
            Write-TriageLog -Message "Terminated: $($proc.Name) (PID: $($proc.Id))" -Level "INFO" -Component $Component
        } catch {
            Write-TriageLog -Message "Failed to terminate $($proc.Name): $($_.Exception.Message)" -Level "WARN" -Component $Component
        }
    }
    Start-Sleep -Seconds 5
}

# --- MSI Verbose Logging Path ---
$MsiLogDir = "C:\ProgramData\Microsoft\IntuneManagementExtension\Logs"
if (-not (Test-Path $MsiLogDir)) { New-Item -ItemType Directory -Path $MsiLogDir -Force | Out-Null }
$MsiLog = Join-Path $MsiLogDir "${AppName}_MSI.log"

# --- Execution Logic ---
try {
    if ($Uninstall) {
        Write-TriageLog -Message "Initiating uninstallation sequence." -Level "INFO" -Component $Component

        if ($InstallerPath -match "\.msi$") {
            $Arguments = "/x `"$InstallerPath`" /qn /norestart /L*V `"$MsiLog`""
            $Result = Invoke-TriageProcess -FilePath "msiexec.exe" -Arguments $Arguments -Component $Component
        } elseif ($UninstallXml) {
            $Arguments = "/configure `"$UninstallXml`""
            $Result = Invoke-TriageProcess -FilePath $InstallerPath -Arguments $Arguments -Component $Component
        } else {
            $Result = Invoke-TriageProcess -FilePath $InstallerPath -Arguments "/uninstall PROPLUS /quiet" -Component $Component
        }
    } else {
        Write-TriageLog -Message "Initiating installation sequence." -Level "INFO" -Component $Component

        # Pre-install: mark registry with installation timestamp
        $InstallMarkerPath = "HKLM:\SOFTWARE\TriagePartners\InstallTracking"
        if (-not (Test-Path $InstallMarkerPath)) {
            New-Item -Path $InstallMarkerPath -Force | Out-Null
        }
        Set-ItemProperty -Path $InstallMarkerPath -Name $AppName -Value (Get-Date -Format "o") -Force

        if ($InstallerPath -match "\.msi$") {
            $Arguments = "/i `"$InstallerPath`" /qn /norestart /L*V `"$MsiLog`""
            $Result = Invoke-TriageProcess -FilePath "msiexec.exe" -Arguments $Arguments -Component $Component
        } elseif ($ConfigXml) {
            $Arguments = "/configure `"$ConfigXml`""
            $Result = Invoke-TriageProcess -FilePath $InstallerPath -Arguments $Arguments -Component $Component
        } else {
            $Result = Invoke-TriageProcess -FilePath $InstallerPath -Arguments "/silent /norestart" -Component $Component
        }
    }

    # --- Return Code Mapping to Intune Behaviors ---
    switch ($Result.ExitCode) {
        0 {
            Write-TriageLog -Message "Operation completed successfully (Exit 0)." -Level "INFO" -Component $Component
            exit 0
        }
        3010 {
            Write-TriageLog -Message "Success. Soft reboot required (Exit 3010)." -Level "INFO" -Component $Component
            exit 3010
        }
        1641 {
            Write-TriageLog -Message "Success. Hard reboot initiated (Exit 1641)." -Level "INFO" -Component $Component
            exit 1641
        }
        1618 {
            Write-TriageLog -Message "Another installation in progress. Retry required (Exit 1618)." -Level "WARN" -Component $Component
            exit 1618
        }
        1603 {
            Write-TriageLog -Message "Fatal installation error (Exit 1603). Check MSI log: $MsiLog" -Level "ERROR" -Component $Component
            exit 1603
        }
        1619 {
            Write-TriageLog -Message "Installation package unreadable (Exit 1619)." -Level "ERROR" -Component $Component
            exit 1619
        }
        default {
            Write-TriageLog -Message "Unexpected exit code: $($Result.ExitCode). StdErr: $($Result.StdErr)" -Level "ERROR" -Component $Component
            exit $Result.ExitCode
        }
    }
} catch {
    Write-TriageLog -Message "CRITICAL EXCEPTION: $($_.Exception.Message)`n$($_.ScriptStackTrace)" -Level "ERROR" -Component $Component
    exit 1
}
