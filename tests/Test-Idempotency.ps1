<#
.SYNOPSIS
    Pester tests for idempotency controls.
.NOTES
    Run: Invoke-Pester .\Test-Idempotency.ps1 -Output Detailed
#>
BeforeAll {
    function Get-MgIdentityConditionalAccessPolicy {
        param([switch]$All)
        return @([PSCustomObject]@{
            Id = "ca-001"; DisplayName = "CA-FieldTech-RiskLocation-Enforced"
            State = "enabledForReportingButNotEnforced"
        })
    }
    function Get-MgDeviceManagementRoleDefinition {
        param([switch]$All)
        return @([PSCustomObject]@{ Id = "role-001"; DisplayName = "Field Operations Viewer"; IsBuiltIn = $false })
    }
    function Get-ExistingPolicy {
        param([string]$DisplayName, [string]$PolicyType)
        switch ($PolicyType) {
            "ConditionalAccess" { return (Get-MgIdentityConditionalAccessPolicy -All | Where-Object { $_.DisplayName -eq $DisplayName } | Select-Object -First 1) }
            "IntuneRole" { return (Get-MgDeviceManagementRoleDefinition -All | Where-Object { $_.DisplayName -eq $DisplayName } | Select-Object -First 1) }
        }
    }
}

Describe "Idempotency - Conditional Access" {
    It "Detects existing policy" {
        $Existing = Get-ExistingPolicy -DisplayName "CA-FieldTech-RiskLocation-Enforced" -PolicyType "ConditionalAccess"
        $Existing | Should -Not -BeNullOrEmpty
    }
    It "Does not find non-existent policy" {
        $Existing = Get-ExistingPolicy -DisplayName "CA-Does-Not-Exist" -PolicyType "ConditionalAccess"
        $Existing | Should -BeNullOrEmpty
    }
}

Describe "Idempotency - Intune Custom Role" {
    It "Detects existing role" {
        $Existing = Get-ExistingPolicy -DisplayName "Field Operations Viewer" -PolicyType "IntuneRole"
        $Existing | Should -Not -BeNullOrEmpty
    }
    It "Does not find non-existent role" {
        $Existing = Get-ExistingPolicy -DisplayName "Non Existent" -PolicyType "IntuneRole"
        $Existing | Should -BeNullOrEmpty
    }
}
