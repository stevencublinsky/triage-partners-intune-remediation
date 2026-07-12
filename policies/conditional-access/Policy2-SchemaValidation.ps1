<#
.SYNOPSIS
    Schema validation for Conditional Access Policy JSON.
.DESCRIPTION
    Validates that the remediated Conditional Access JSON contains all required fields
    and follows the Microsoft Graph API v1.0 schema before deployment.
.NOTES
    Run this before deploying Policy 2 to catch schema errors early.
#>
[CmdletBinding()]
param(
    [Parameter()][string]$JsonPath = ".\Policy2-ConditionalAccess-Remediated.json"
)

$Failures = 0

try {
    $json = Get-Content -Path $JsonPath -Raw | ConvertFrom-Json
    Write-Host "[PASS] JSON parsed successfully" -ForegroundColor Green
} catch {
    Write-Host "[FAIL] JSON parse error: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

# Required top-level fields
$RequiredFields = @("displayName", "state", "conditions", "grantControls")
foreach ($field in $RequiredFields) {
    if ($json.PSObject.Properties[$field]) {
        Write-Host "[PASS] Required field present: $field" -ForegroundColor Green
    } else {
        Write-Host "[FAIL] Missing required field: $field" -ForegroundColor Red
        $Failures++
    }
}

# Validate MFA is present
if ($json.grantControls.builtInControls -contains "mfa") {
    Write-Host "[PASS] MFA grant control present" -ForegroundColor Green
} else {
    Write-Host "[FAIL] MFA grant control missing" -ForegroundColor Red
    $Failures++
}

# Validate compliantDevice is present
if ($json.grantControls.builtInControls -contains "compliantDevice") {
    Write-Host "[PASS] CompliantDevice grant control present" -ForegroundColor Green
} else {
    Write-Host "[FAIL] CompliantDevice grant control missing" -ForegroundColor Red
    $Failures++
}

# Validate operator is AND (not OR) for multi-control policies
if ($json.grantControls.operator -eq "AND") {
    Write-Host "[PASS] Grant operator is AND (all controls required)" -ForegroundColor Green
} else {
    Write-Host "[WARN] Grant operator is '$($json.grantControls.operator)' — verify this is intentional" -ForegroundColor Yellow
}

# Validate deviceFilter mode is "include" (not exclude, which would invert the policy)
if ($json.conditions.devices.deviceFilter.mode -eq "include") {
    Write-Host "[PASS] Device filter mode is 'include'" -ForegroundColor Green
} else {
    Write-Host "[FAIL] Device filter mode must be 'include' for this policy. Current: $($json.conditions.devices.deviceFilter.mode)" -ForegroundColor Red
    $Failures++
}

# Validate deviceStates is null (remediation removed the broken field)
if ($json.conditions.deviceStates -eq $null) {
    Write-Host "[PASS] deviceStates is null (deprecated field correctly removed)" -ForegroundColor Green
} else {
    Write-Host "[FAIL] deviceStates must be null. Use deviceFilter instead." -ForegroundColor Red
    $Failures++
}

# Validate sign-in frequency is enabled and reasonable
if ($json.sessionControls.signInFrequency.isEnabled -eq $true -and
    $json.sessionControls.signInFrequency.value -le 1) {
    Write-Host "[PASS] Sign-in frequency enabled: $($json.sessionControls.signInFrequency.value) $($json.sessionControls.signInFrequency.type)" -ForegroundColor Green
} else {
    Write-Host "[WARN] Sign-in frequency setting may be too permissive" -ForegroundColor Yellow
}

# Validate persistent browser is "never" for field devices
if ($json.sessionControls.persistentBrowser.mode -eq "never") {
    Write-Host "[PASS] Persistent browser session set to 'never'" -ForegroundColor Green
} else {
    Write-Host "[WARN] Persistent browser is '$($json.sessionControls.persistentBrowser.mode)' — field devices should use 'never'" -ForegroundColor Yellow
}

# Summary
if ($Failures -eq 0) {
    Write-Host "`n=== VALIDATION PASSED ===" -ForegroundColor Green
    Write-Host "Policy 2 JSON is ready for deployment." -ForegroundColor Green
    exit 0
} else {
    Write-Host "`n=== VALIDATION FAILED ($Failures errors) ===" -ForegroundColor Red
    Write-Host "Fix errors before deploying." -ForegroundColor Red
    exit 1
}
