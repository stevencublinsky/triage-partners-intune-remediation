<#
.SYNOPSIS
    Pester tests for Conditional Access Policy JSON schema validation.
.NOTES
    Run: Invoke-Pester .\Test-ConditionalAccessJSON.ps1 -Output Detailed
#>
BeforeAll {
    $JsonPath = "..\policies\conditional-access\Policy2-ConditionalAccess-Remediated.json"
    if (-not (Test-Path $JsonPath)) { throw "CA JSON not found" }
    $Json = Get-Content -Path $JsonPath -Raw | ConvertFrom-Json
}

Describe "CA Policy - Required Fields" {
    It "Has displayName property" { $Json.displayName | Should -Not -BeNullOrEmpty }
    It "Has state property" { $Json.state | Should -Not -BeNullOrEmpty }
    It "Has conditions property" { $Json.conditions | Should -Not -BeNullOrEmpty }
    It "Has grantControls property" { $Json.grantControls | Should -Not -BeNullOrEmpty }
}

Describe "CA Policy - Security Controls (F-06 Remediation)" {
    It "Includes MFA in grant controls" { $Json.grantControls.builtInControls | Should -Contain "mfa" }
    It "Includes compliantDevice in grant controls" { $Json.grantControls.builtInControls | Should -Contain "compliantDevice" }
    It "Uses AND operator" { $Json.grantControls.operator | Should -Be "AND" }
}

Describe "CA Policy - Device State (F-06 Remediation)" {
    It "Does NOT use deprecated deviceStates" { $Json.conditions.deviceStates | Should -BeNullOrEmpty }
    It "Uses deviceFilter with mode include" { $Json.conditions.devices.deviceFilter.mode | Should -Be "include" }
}

Describe "CA Policy - Session Controls" {
    It "Has sign-in frequency enabled" { $Json.sessionControls.signInFrequency.isEnabled | Should -Be $true }
    It "Sign-in frequency is 1 day or less" { $Json.sessionControls.signInFrequency.value | Should -BeLessOrEqual 1 }
    It "Persistent browser is never" { $Json.sessionControls.persistentBrowser.mode | Should -Be "never" }
}
