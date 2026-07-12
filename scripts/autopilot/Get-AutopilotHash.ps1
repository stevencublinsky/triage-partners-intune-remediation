<#
.SYNOPSIS
    Collects and uploads Windows Autopilot hardware hash with validation and logging.
.DESCRIPTION
    Replaces the original script (F-16 remediation) with proper error handling,
    enterprise logging, admin privilege validation, and module dependency checks.
.PARAMETER GroupTag
    Autopilot group tag for device categorization.
.PARAMETER AssignedUser
    UPN of the user to pre-assign to this device.
.PARAMETER Online
    Upload hash directly to Intune via Microsoft Graph.
.NOTES
    Version: 2.0.0
    Requires: Get-WindowsAutopilotInfo script from PowerShell Gallery
    Must run as Administrator (required for hash extraction)
#>
[CmdletBinding()]
param(
    [Parameter()][string]$GroupTag = "FieldTech",
    [Parameter()][string]$AssignedUser = "",
    [switch]$Online
)

# --- Import Logging Standard ---
$LoggingModule = "..\modules\TriagePartners-LoggingStandard.psm1"
if (Test-Path $LoggingModule) {
    Import-Module $LoggingModule -Force
} else {
    function Write-TriageLog { param([string]$Message,[string]$Level="INFO",[string]$Component="Default") Write-Host "[$Level] [$Component] $Message" }
}

$Component = "Autopilot-Hash"
Write-TriageLog -Message "=== Autopilot Hardware Hash Collection Started ===" -Level "INFO" -Component $Component

# --- Admin Privilege Check ---
$IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)

if (-not $IsAdmin) {
    Write-TriageLog -Message "SCRIPT NOT RUNNING AS ADMINISTRATOR. Elevate and retry." -Level "ERROR" -Component $Component
    exit 1
}
Write-TriageLog -Message "Administrator privileges confirmed." -Level "INFO" -Component $Component

# --- Module/Script Dependency Check ---
$AutopilotScript = "Get-WindowsAutopilotInfo"
try {
    $Installed = Get-InstalledScript -Name $AutopilotScript -ErrorAction SilentlyContinue
    if (-not $Installed) {
        Write-TriageLog -Message "Installing $AutopilotScript from PowerShell Gallery..." -Level "INFO" -Component $Component
        Install-Script -Name $AutopilotScript -Force -ErrorAction Stop -Scope AllUsers
        Write-TriageLog -Message "Installation complete." -Level "INFO" -Component $Component
    } else {
        Write-TriageLog -Message "$AutopilotScript v$($Installed.Version) already installed." -Level "INFO" -Component $Component
    }
} catch {
    Write-TriageLog -Message "Failed to install $AutopilotScript : $($_.Exception.Message)" -Level "ERROR" -Component $Component
    exit 1
}

# --- Network State Check ---
try {
    $Profile = Get-NetConnectionProfile -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($Profile.IPv4Connectivity -ne "Internet" -and $Profile.IPv6Connectivity -ne "Internet") {
        Write-TriageLog -Message "No internet connectivity detected. Online upload will fail." -Level "WARN" -Component $Component
        if ($Online) {
            Write-TriageLog -Message "Aborting due to -Online requirement without connectivity." -Level "ERROR" -Component $Component
            exit 1
        }
    } else {
        Write-TriageLog -Message "Internet connectivity: $($Profile.Name) ($($Profile.IPv4Connectivity))" -Level "INFO" -Component $Component
    }
} catch {
    Write-TriageLog -Message "Could not verify network state: $($_.Exception.Message)" -Level "WARN" -Component $Component
}

# --- Build Parameters ---
$Params = @{
    GroupTag = $GroupTag
}
if ($AssignedUser) {
    $Params.Add("AssignedUser", $AssignedUser)
}
if ($Online) {
    $Params.Add("Online", $true)
}

# --- Execute Hash Collection ---
try {
    Write-TriageLog -Message "Collecting hardware hash... GroupTag=$GroupTag | AssignedUser=$AssignedUser | Online=$Online" -Level "INFO" -Component $Component

    $ScriptPath = (Get-Command -Name "Get-WindowsAutopilotInfo.ps1" -ErrorAction Stop).Source
    & $ScriptPath @Params

    Write-TriageLog -Message "Hardware hash collection completed successfully." -Level "INFO" -Component $Component
    exit 0
} catch {
    Write-TriageLog -Message "CRITICAL ERROR during hash collection: $($_.Exception.Message)`n$($_.ScriptStackTrace)" -Level "ERROR" -Component $Component
    exit 1
}
