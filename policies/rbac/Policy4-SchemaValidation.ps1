<#
.SYNOPSIS
    Schema validation for Intune Custom Role JSON.
.DESCRIPTION
    Validates the Intune custom role definition JSON against Microsoft Graph
    roleDefinition schema before deployment.
#>
[CmdletBinding()]
param(
    [Parameter()][string]$JsonPath = ".\Policy4-IntuneCustomRole-Remediated.json"
)

$Failures = 0

try {
    $json = Get-Content -Path $JsonPath -Raw | ConvertFrom-Json
    Write-Host "[PASS] JSON parsed successfully" -ForegroundColor Green
} catch {
    Write-Host "[FAIL] JSON parse error: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

# Validate isBuiltIn is false
if ($json.isBuiltIn -eq $false) {
    Write-Host "[PASS] isBuiltIn is false (custom role)" -ForegroundColor Green
} else {
    Write-Host "[FAIL] isBuiltIn must be false for custom roles. Value: $($json.isBuiltIn)" -ForegroundColor Red
    $Failures++
}

# Validate rolePermissions exist
if ($json.rolePermissions -and $json.rolePermissions.Count -gt 0) {
    Write-Host "[PASS] rolePermissions array present with $($json.rolePermissions.Count) entries" -ForegroundColor Green
} else {
    Write-Host "[FAIL] rolePermissions missing or empty" -ForegroundColor Red
    $Failures++
}

# Validate allowedResourceActions use correct namespace
$AllActions = $json.rolePermissions[0].resourceActions[0].allowedResourceActions
$ValidPrefix = "Microsoft.Intune/"
$InvalidActions = $AllActions | Where-Object { $_ -notmatch "^$([regex]::Escape($ValidPrefix))" }

if (-not $InvalidActions) {
    Write-Host "[PASS] All $($AllActions.Count) actions use valid '$ValidPrefix' namespace" -ForegroundColor Green
} else {
    Write-Host "[FAIL] Invalid action namespaces found:" -ForegroundColor Red
    $InvalidActions | ForEach-Object { Write-Host "       $_" -ForegroundColor Red }
    $Failures++
}

# Validate no Azure AD Graph permissions mixed in
$AADGraphPatterns = @("microsoft.directory/", "Microsoft.DirectoryServices/")
$MixedActions = $AllActions | Where-Object {
    $action = $_
    $AADGraphPatterns | Where-Object { $action -match $_ }
}

if (-not $MixedActions) {
    Write-Host "[PASS] No Azure AD Graph permissions mixed in (F-02 remediation verified)" -ForegroundColor Green
} else {
    Write-Host "[FAIL] Azure AD Graph permissions detected (F-02 not remediated):" -ForegroundColor Red
    $MixedActions | ForEach-Object { Write-Host "       $_" -ForegroundColor Red }
    $Failures++
}

# Validate displayName and description exist
if ($json.displayName -and $json.description) {
    Write-Host "[PASS] displayName and description present" -ForegroundColor Green
} else {
    Write-Host "[FAIL] displayName or description missing" -ForegroundColor Red
    $Failures++
}

if ($Failures -eq 0) {
    Write-Host "`n=== VALIDATION PASSED ===" -ForegroundColor Green
    exit 0
} else {
    Write-Host "`n=== VALIDATION FAILED ($Failures errors) ===" -ForegroundColor Red
    exit 1
}
