<#
.SYNOPSIS
    Azure Monitor Agent (AMA) Deployment Script for Intune Win32
.DESCRIPTION
    Deploys the modern Azure Monitor Agent (AMA) replacing the deprecated MMA.
    Uses Azure AD identity + Data Collection Rule (DCR) association.
    No hardcoded secrets (F-01 remediation). No deprecated MMA (F-04 remediation).
    Checks metered connections before large downloads (F-15 remediation).
.PARAMETER WorkspaceResourceId
    Full Azure Resource ID of the Log Analytics workspace.
    Example: /subscriptions/{sub}/resourcegroups/{rg}/providers/Microsoft.OperationalInsights/workspaces/{name}
.PARAMETER DcrResourceId
    Full Azure Resource ID of the Data Collection Rule.
.NOTES
    Version: 2.0.0
    Requires: Azure Monitor Agent must be associated with DCR post-install via
    Azure Policy or Az.Monitor module run from Azure Automation / Cloud Shell.
#>
[CmdletBinding()]
param(
    [Parameter()][string]$WorkspaceResourceId = "",
    [Parameter()][string]$DcrResourceId = ""
)

# --- Import Logging Standard ---
$LoggingModule = "..\modules\TriagePartners-LoggingStandard.psm1"
if (Test-Path $LoggingModule) {
    Import-Module $LoggingModule -Force
} else {
    function Write-TriageLog { param([string]$Message,[string]$Level="INFO",[string]$Component="Default") Write-Host "[$Level] [$Component] $Message" }
    function Test-MeteredConnection { return $false }
}

$Component = "AMA-Deploy"
Write-TriageLog -Message "=== Azure Monitor Agent Deployment Started ===" -Level "INFO" -Component $Component

# --- Check for Metered Connection (F-15) ---
if (Test-MeteredConnection -Component $Component) {
    Write-TriageLog -Message "Metered connection detected. Aborting to prevent data charges. Intune will retry." -Level "WARN" -Component $Component
    exit 0  # Soft exit; Intune will retry per retry schedule
}

# --- Verify AMA Not Already Installed ---
$AMA_Service = Get-Service -Name "AzureMonitorWindowsAgent" -ErrorAction SilentlyContinue
$AMA_Installed = Get-WmiObject -Class Win32_Product | Where-Object { $_.Name -like "*Azure Monitor Agent*" }

if ($AMA_Service -or $AMA_Installed) {
    Write-TriageLog -Message "Azure Monitor Agent already installed. Exiting cleanly." -Level "INFO" -Component $Component
    exit 0
}

# --- Block Deprecated MMA if Present ---
$MMA_Service = Get-Service -Name "HealthService" -ErrorAction SilentlyContinue
if ($MMA_Service) {
    Write-TriageLog -Message "WARNING: Legacy MMA (HealthService) detected. Consider migrating to AMA." -Level "WARN" -Component $Component
}

# --- Download AMA Installer ---
$Installer = "$env:TEMP\AzureMonitorAgentClientSetup.msi"
$Url = "https://aka.ms/AMAWindowsAgent"

try {
    Write-TriageLog -Message "Downloading AMA from $Url ..." -Level "INFO" -Component $Component
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -Uri $Url -OutFile $Installer -UseBasicParsing -ErrorAction Stop

    $FileSize = (Get-Item $Installer).Length
    Write-TriageLog -Message "Download complete. Size: $([math]::Round($FileSize/1MB,2)) MB" -Level "INFO" -Component $Component
} catch {
    Write-TriageLog -Message "Download failed: $($_.Exception.Message)" -Level "ERROR" -Component $Component
    exit 1
}

# --- Validate Installer Signature ---
try {
    $Signature = Get-AuthenticodeSignature -FilePath $Installer
    if ($Signature.Status -ne "Valid") {
        Write-TriageLog -Message "Installer signature invalid: $($Signature.Status)" -Level "ERROR" -Component $Component
        exit 1
    }
    Write-TriageLog -Message "Installer signature valid: $($Signature.SignerCertificate.Subject)" -Level "INFO" -Component $Component
} catch {
    Write-TriageLog -Message "Signature check skipped: $($_.Exception.Message)" -Level "WARN" -Component $Component
}

# --- Install AMA with Verbose Logging ---
$MsiLog = "C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\AMA_MSI.log"
$Arguments = "/i `"$Installer`" /qn /norestart /L*V `"$MsiLog`""

try {
    Write-TriageLog -Message "Installing AMA..." -Level "INFO" -Component $Component
    $proc = Start-Process -FilePath "msiexec.exe" -ArgumentList $Arguments -Wait -PassThru -NoNewWindow

    Write-TriageLog -Message "MSI exited with code: $($proc.ExitCode)" -Level "INFO" -Component $Component

    switch ($proc.ExitCode) {
        0 {
            Write-TriageLog -Message "AMA installed successfully." -Level "INFO" -Component $Component
        }
        3010 {
            Write-TriageLog -Message "AMA installed. Reboot required (3010)." -Level "INFO" -Component $Component
        }
        default {
            Write-TriageLog -Message "Installation failed with exit code $($proc.ExitCode). Check: $MsiLog" -Level "ERROR" -Component $Component
            exit $proc.ExitCode
        }
    }
} catch {
    Write-TriageLog -Message "Installation exception: $($_.Exception.Message)" -Level "ERROR" -Component $Component
    exit 1
}

# --- Post-Install: Verify Service ---
Start-Sleep -Seconds 10
$PostService = Get-Service -Name "AzureMonitorWindowsAgent" -ErrorAction SilentlyContinue
if (-not $PostService) {
    Write-TriageLog -Message "AMA service not found after installation. Possible silent failure." -Level "ERROR" -Component $Component
    exit 1
}

if ($PostService.Status -ne "Running") {
    try {
        Start-Service -Name "AzureMonitorWindowsAgent" -ErrorAction Stop
        Write-TriageLog -Message "AMA service started manually." -Level "INFO" -Component $Component
    } catch {
        Write-TriageLog -Message "Failed to start AMA service: $($_.Exception.Message)" -Level "ERROR" -Component $Component
        exit 1
    }
}

Write-TriageLog -Message "AMA deployment completed successfully. Service: $($PostService.Status)" -Level "INFO" -Component $Component

# --- Post-Install Note: DCR Association ---
Write-TriageLog -Message "NOTE: Associate this device with DCR via Azure Policy or Az.Monitor. DCR: $DcrResourceId" -Level "INFO" -Component $Component

exit 0
