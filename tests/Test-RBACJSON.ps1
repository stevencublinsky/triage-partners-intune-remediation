<#
.SYNOPSIS
    Pester tests for RBAC role definition JSON schema validation.
.NOTES
    Run: Invoke-Pester .\Test-RBACJSON.ps1 -Output Detailed
#>
BeforeAll {
    $JsonPath = "..\policies\rbac\Policy4-IntuneCustomRole-Remediated.json"
    if (-not (Test-Path $JsonPath)) { throw "RBAC JSON not found" }
    $Json = Get-Content -Path $JsonPath -Raw | ConvertFrom-Json
}

Describe "RBAC Role - Required Fields" {
    It "Has displayName" { $Json.displayName | Should -Not -BeNullOrEmpty }
    It "Has rolePermissions" { @($Json.rolePermissions).Count | Should -BeGreaterThan 0 }
    It "isBuiltIn is false" { $Json.isBuiltIn | Should -Be $false }
}

Describe "RBAC Role - F-02 Remediation" {
    It "No Azure AD Graph permissions (microsoft.directory/)" {
        $AllActions = $Json.rolePermissions[0].resourceActions[0].allowedResourceActions
        $AllActions | Where-Object { $_ -match "^microsoft\.directory/" } | Should -BeNullOrEmpty
    }
    It "All actions use Microsoft.Intune namespace" {
        $AllActions = $Json.rolePermissions[0].resourceActions[0].allowedResourceActions
        $AllActions | Where-Object { $_ -notmatch "^Microsoft\.Intune/" } | Should -BeNullOrEmpty
    }
}

Describe "RBAC Role - Least Privilege" {
    It "Has ManagedDevices Read" {
        $Actions = $Json.rolePermissions[0].resourceActions[0].allowedResourceActions
        $Actions | Should -Contain "Microsoft.Intune/ManagedDevices/Read"
    }
    It "No Write or Delete permissions" {
        $Actions = $Json.rolePermissions[0].resourceActions[0].allowedResourceActions
        $Actions | Where-Object { $_ -match "/(Create|Update|Delete|Write|Assign)$" } | Should -BeNullOrEmpty
    }
}
