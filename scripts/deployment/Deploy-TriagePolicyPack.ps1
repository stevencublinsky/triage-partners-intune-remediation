<#
.SYNOPSIS
    Triage Partners — Remediated Policy Pack Deployment Orchestrator
.DESCRIPTION
    Deploys all remediated policies via Microsoft Graph API v1.0.
    Uses certificate-based authentication (app-only) or interactive delegated flow.
    Implements idempotency: skips creation if policy already exists.
    All logging conforms to Enterprise Logging Standard.
    Pre-validates break-glass group existence (fail-safe).
.PARAMETER TenantId
    Microsoft Entra Tenant ID or verified domain name.
.PARAMETER ClientId
    App Registration Client ID (for certificate auth).
.PARAMETER CertificateThumbprint
    Certificate thumbprint from LocalMachine\My store.
.PARAMETER UseInteractiveAuth
    Switch to use interactive delegated authentication (for initial setup).
.PARAMETER BreakGlassGroupName
    Display name of the break-glass security group. Must exist before deployment.
.EXAMPLE
    .\Deploy-TriagePolicyPack.ps1 -TenantId "triagepartners.onmicrosoft.com" -UseInteractiveAuth
.EXAMPLE
    .\Deploy-TriagePolicyPack.ps1 -TenantId "triagepartners.onmicrosoft.com" -ClientId "YOUR-APP-ID" -CertificateThumbprint "CERT-THUMBPRINT"
.NOTES
    Version: 2.0.0
    Requires: Microsoft.Graph.* modules v2.28.0+
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$TenantId,
    [Parameter()][string]$ClientId,
    [Parameter()][string]$CertificateThumbprint,
    [switch]$UseInteractiveAuth,
    [Parameter()][string]$BreakGlassGroupName = "Break-Glass-Admins",
    [Parameter()][string]$PoliciesRoot = "..\..\policies"
)

# --- Module Validation ---
$RequiredModules = @(
    "Microsoft.Graph.Authentication",
    "Microsoft.Graph.Identity.SignIns",
    "Microsoft.Graph.Identity.DirectoryManagement",
    "Microsoft.Graph.DeviceManagement"
)

foreach ($mod in $RequiredModules) {
    if (-not (Get-Module -ListAvailable -Name $mod)) {
        throw "Required module '$mod' not found. Install: Install-Module Microsoft.Graph -Scope AllUsers -Force"
    }
}

# --- Import Logging Standard ---
$LoggingModule = "..\modules\TriagePartners-LoggingStandard.psm1"
if (Test-Path $LoggingModule) {
    Import-Module $LoggingModule -Force
} else {
    function Write-TriageLog { param([string]$Message,[string]$Level="INFO",[string]$Component="Default") Write-Host "[$Level] [$Component] $Message" }
}

$Component = "PolicyDeployer"
Write-TriageLog -Message "=== TRIAGE PARTNERS POLICY PACK DEPLOYMENT v2.0 STARTED ===" -Level "INFO" -Component $Component

# --- Authentication ---
try {
    if ($UseInteractiveAuth) {
        Write-TriageLog -Message "Initiating interactive delegated authentication..." -Level "INFO" -Component $Component
        $Scopes = @(
            "Policy.ReadWrite.ConditionalAccess",
            "RoleManagement.ReadWrite.Directory",
            "DeviceManagementConfiguration.ReadWrite.All",
            "DeviceManagementApps.ReadWrite.All",
            "DeviceManagementRBAC.ReadWrite.All",
            "Directory.Read.All"
        )
        Connect-MgGraph -TenantId $TenantId -Scopes $Scopes -NoWelcome
    } else {
        if (-not $ClientId -or -not $CertificateThumbprint) {
            throw "Certificate-based auth requires -ClientId and -CertificateThumbprint. Use -UseInteractiveAuth for manual deployment."
        }
        Write-TriageLog -Message "Initiating certificate-based app-only authentication..." -Level "INFO" -Component $Component
        Connect-MgGraph -TenantId $TenantId -ClientId $ClientId -CertificateThumbprint $CertificateThumbprint -NoWelcome
    }

    $Context = Get-MgContext
    Write-TriageLog -Message "Authentication successful. Tenant: $($Context.TenantId) | App: $($Context.AppName)" -Level "INFO" -Component $Component
} catch {
    Write-TriageLog -Message "AUTHENTICATION FAILED: $($_.Exception.Message)" -Level "ERROR" -Component $Component
    exit 1
}

# --- Pre-Deployment: Resolve Break-Glass Group (Fail-Safe) ---
try {
    $BreakGlassGroup = Get-MgGroup -Filter "displayName eq '$BreakGlassGroupName'" -ErrorAction Stop
    if (-not $BreakGlassGroup) {
        throw "Break-glass group '$BreakGlassGroupName' not found. CREATE THIS GROUP BEFORE DEPLOYING POLICY 2."
    }
    $BreakGlassGroupId = $BreakGlassGroup.Id
    Write-TriageLog -Message "Break-glass group resolved: $BreakGlassGroupId ($BreakGlassGroupName)" -Level "INFO" -Component $Component
} catch {
    Write-TriageLog -Message "BREAK-GLASS VALIDATION FAILED: $($_.Exception.Message)" -Level "ERROR" -Component $Component
    exit 1
}

# --- Idempotency Helper ---
function Get-ExistingPolicy {
    param([string]$DisplayName, [string]$PolicyType)
    switch ($PolicyType) {
        "ConditionalAccess" {
            $policies = Get-MgIdentityConditionalAccessPolicy -All -ErrorAction SilentlyContinue
            return $policies | Where-Object { $_.DisplayName -eq $DisplayName } | Select-Object -First 1
        }
        "IntuneRole" {
            $roles = Get-MgDeviceManagementRoleDefinition -All -ErrorAction SilentlyContinue
            return $roles | Where-Object { $_.DisplayName -eq $DisplayName } | Select-Object -First 1
        }
    }
}

# ==================== POLICY 2: CONDITIONAL ACCESS ====================
$CA_PolicyName = "CA-FieldTech-RiskLocation-Enforced"
Write-TriageLog -Message "--- Processing Conditional Access Policy: $CA_PolicyName ---" -Level "INFO" -Component $Component

$ExistingCA = Get-ExistingPolicy -DisplayName $CA_PolicyName -PolicyType "ConditionalAccess"
if ($ExistingCA) {
    Write-TriageLog -Message "Policy already exists (ID: $($ExistingCA.Id)). Skipping creation." -Level "INFO" -Component $Component
} else {
    try {
        $CA_JsonPath = Join-Path $PoliciesRoot "conditional-access\Policy2-ConditionalAccess-Remediated.json"
        if (-not (Test-Path $CA_JsonPath)) {
            throw "Conditional Access JSON not found at: $CA_JsonPath"
        }

        $CA_JSON = Get-Content -Path $CA_JsonPath -Raw | ConvertFrom-Json

        # Inject break-glass exclusion dynamically (never hardcoded in JSON)
        $CA_JSON.conditions.users.excludeGroups = @($BreakGlassGroupId)

        # Validate JSON schema before sending
        if (-not $CA_JSON.displayName -or -not $CA_JSON.conditions -or -not $CA_JSON.grantControls) {
            throw "Conditional Access JSON failed schema validation. Missing required fields."
        }

        # Validate MFA + CompliantDevice are both present
        $Controls = $CA_JSON.grantControls.builtInControls
        if ($Controls -notcontains "mfa" -or $Controls -notcontains "compliantDevice") {
            throw "Conditional Access JSON missing required grant controls (mfa, compliantDevice)."
        }

        $NewCA = New-MgIdentityConditionalAccessPolicy -BodyParameter $CA_JSON
        Write-TriageLog -Message "Conditional Access policy created. ID: $($NewCA.Id) | State: $($NewCA.State)" -Level "INFO" -Component $Component
    } catch {
        Write-TriageLog -Message "CONDITIONAL ACCESS DEPLOYMENT FAILED: $($_.Exception.Message)" -Level "ERROR" -Component $Component
        exit 1
    }
}

# ==================== POLICY 4: RBAC DIRECTORY ROLES ====================
Write-TriageLog -Message "--- Processing Azure AD Directory Role Assignments ---" -Level "INFO" -Component $Component

$RoleMap = @(
    @{ UserUPN = "itdirector@triagepartners.com"; RoleName = "Intune Administrator" },
    @{ UserUPN = "sysengineer@triagepartners.com"; RoleName = "Cloud Device Administrator" },
    @{ UserUPN = "cfo@triagepartners.com"; RoleName = "Security Reader" },
    @{ UserUPN = "fieldops@triagepartners.com"; RoleName = "Helpdesk Administrator" }
)

foreach ($assignment in $RoleMap) {
    try {
        $User = Get-MgUser -Filter "userPrincipalName eq '$($assignment.UserUPN)'" -ErrorAction Stop
        if (-not $User) { throw "User not found: $($assignment.UserUPN)" }

        $Role = Get-MgDirectoryRole -Filter "displayName eq '$($assignment.RoleName)'" -ErrorAction SilentlyContinue
        if (-not $Role) {
            $Template = Get-MgDirectoryRoleTemplate -Filter "displayName eq '$($assignment.RoleName)'" -ErrorAction Stop
            $Role = New-MgDirectoryRole -RoleTemplateId $Template.Id
            Write-TriageLog -Message "Activated directory role: $($assignment.RoleName)" -Level "INFO" -Component $Component
        }

        # Idempotency: check existing membership
        $ExistingMembers = Get-MgDirectoryRoleMember -DirectoryRoleId $Role.Id -All
        $AlreadyAssigned = $ExistingMembers | Where-Object { $_.Id -eq $User.Id }

        if (-not $AlreadyAssigned) {
            New-MgDirectoryRoleMemberByRef -DirectoryRoleId $Role.Id -BodyParameter @{
                "@odata.id" = "https://graph.microsoft.com/v1.0/directoryObjects/$($User.Id)"
            }
            Write-TriageLog -Message "ASSIGNED: $($assignment.RoleName) -> $($assignment.UserUPN)" -Level "INFO" -Component $Component
        } else {
            Write-TriageLog -Message "SKIPPED: $($assignment.RoleName) already assigned to $($assignment.UserUPN)" -Level "INFO" -Component $Component
        }
    } catch {
        Write-TriageLog -Message "RBAC ERROR for $($assignment.UserUPN): $($_.Exception.Message)" -Level "ERROR" -Component $Component
    }
}

# ==================== POLICY 4: INTUNE CUSTOM ROLE ====================
$IntuneRoleName = "Field Operations Viewer"
Write-TriageLog -Message "--- Processing Intune Custom Role: $IntuneRoleName ---" -Level "INFO" -Component $Component

$ExistingIntuneRole = Get-ExistingPolicy -DisplayName $IntuneRoleName -PolicyType "IntuneRole"

if ($ExistingIntuneRole) {
    Write-TriageLog -Message "Intune custom role already exists. Skipping." -Level "INFO" -Component $Component
} else {
    try {
        $RoleJsonPath = Join-Path $PoliciesRoot "rbac\Policy4-IntuneCustomRole-Remediated.json"
        if (-not (Test-Path $RoleJsonPath)) {
            throw "Intune Role JSON not found at: $RoleJsonPath"
        }

        $IntuneRoleJSON = Get-Content -Path $RoleJsonPath -Raw | ConvertFrom-Json

        # Validate schema
        if (-not $IntuneRoleJSON.displayName -or -not $IntuneRoleJSON.rolePermissions) {
            throw "Intune Role JSON failed schema validation. Missing required fields."
        }
        if ($IntuneRoleJSON.isBuiltIn -ne $false) {
            throw "Intune Role JSON: isBuiltIn must be false for custom roles."
        }

        # Validate no Azure AD Graph permissions (F-02 remediation)
        $AllActions = $IntuneRoleJSON.rolePermissions[0].resourceActions[0].allowedResourceActions
        $InvalidActions = $AllActions | Where-Object { $_ -notmatch "^Microsoft\.Intune/" }
        if ($InvalidActions) {
            throw "F-02 NOT REMEDIATED: Invalid action namespaces detected: $($InvalidActions -join ', ')"
        }

        $NewRole = New-MgDeviceManagementRoleDefinition -BodyParameter $IntuneRoleJSON
        Write-TriageLog -Message "Intune custom role created. ID: $($NewRole.Id)" -Level "INFO" -Component $Component
    } catch {
        Write-TriageLog -Message "INTUNE CUSTOM ROLE DEPLOYMENT FAILED: $($_.Exception.Message)" -Level "ERROR" -Component $Component
    }
}

Write-TriageLog -Message "=== TRIAGE PARTNERS POLICY PACK DEPLOYMENT COMPLETED ===" -Level "INFO" -Component $Component

# Disconnect cleanly
try { Disconnect-MgGraph -ErrorAction SilentlyContinue } catch {}
