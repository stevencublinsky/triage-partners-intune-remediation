<#
.SYNOPSIS
    Azure AD Directory Role Assignments — Remediated.
.DESCRIPTION
    Assigns standard built-in directory roles using Microsoft Graph PowerShell SDK.
    Replaces deprecated Connect-AzureAD with Connect-MgGraph.
    Implements idempotency: skips if role already assigned.
.NOTES
    Requires: Microsoft.Graph.Identity.DirectoryManagement
    Scopes: RoleManagement.ReadWrite.Directory, Directory.Read.All
#>
[CmdletBinding()]
param(
    [Parameter()][string]$ITDirectorUPN = "itdirector@triagepartners.com",
    [Parameter()][string]$SystemEngineerUPN = "sysengineer@triagepartners.com",
    [Parameter()][string]$CFOUPN = "cfo@triagepartners.com",
    [Parameter()][string]$FieldOpsManagerUPN = "fieldops@triagepartners.com"
)

# --- Import Logging Standard ---
$ModulePath = "..\..\scripts\modules\TriagePartners-LoggingStandard.psm1"
if (Test-Path $ModulePath) { Import-Module $ModulePath -Force }
function Write-Log { param([string]$m) Write-Host "[RBAC] $m" }

$RoleMap = @(
    @{ UserUPN = $ITDirectorUPN; RoleName = "Intune Administrator" },
    @{ UserUPN = $SystemEngineerUPN; RoleName = "Cloud Device Administrator" },
    @{ UserUPN = $CFOUPN; RoleName = "Security Reader" },
    @{ UserUPN = $FieldOpsManagerUPN; RoleName = "Helpdesk Administrator" }
)

foreach ($assignment in $RoleMap) {
    try {
        $User = Get-MgUser -Filter "userPrincipalName eq '$($assignment.UserUPN)'" -ErrorAction Stop
        if (-not $User) { throw "User not found: $($assignment.UserUPN)" }

        $Role = Get-MgDirectoryRole -Filter "displayName eq '$($assignment.RoleName)'" -ErrorAction SilentlyContinue
        if (-not $Role) {
            $Template = Get-MgDirectoryRoleTemplate -Filter "displayName eq '$($assignment.RoleName)'" -ErrorAction Stop
            $Role = New-MgDirectoryRole -RoleTemplateId $Template.Id
            Write-Log "Activated directory role: $($assignment.RoleName)"
        }

        # Idempotency: check existing membership
        $ExistingMembers = Get-MgDirectoryRoleMember -DirectoryRoleId $Role.Id -All
        $AlreadyAssigned = $ExistingMembers | Where-Object { $_.Id -eq $User.Id }

        if (-not $AlreadyAssigned) {
            New-MgDirectoryRoleMemberByRef -DirectoryRoleId $Role.Id -BodyParameter @{
                "@odata.id" = "https://graph.microsoft.com/v1.0/directoryObjects/$($User.Id)"
            }
            Write-Log "ASSIGNED: $($assignment.RoleName) -> $($assignment.UserUPN)"
        } else {
            Write-Log "SKIPPED (already assigned): $($assignment.RoleName) -> $($assignment.UserUPN)"
        }
    } catch {
        Write-Log "ERROR assigning $($assignment.RoleName): $($_.Exception.Message)"
    }
}
