<#
.SYNOPSIS
    Pester tests for the architecture-aware detection script.
.DESCRIPTION
    Validates Detect-TriageApp.ps1 behavior against Intune detection contract.
.NOTES
    Run: Invoke-Pester .\Test-DetectionScript.ps1 -Output Detailed
#>
BeforeAll {
    $DetectionScript = "..\scripts\detection\Detect-TriageApp.ps1"
    if (-not (Test-Path $DetectionScript)) { throw "Detection script not found" }
}

Describe "Detect-TriageApp - App Not Installed" {
    It "Returns exit code 1 when app is not found" {
        $Result = & $DetectionScript -DisplayName "NonExistentApp-Test-12345" -MinimumVersion "1.0.0.0" -ExePath "C:\NonExistent\app.exe" 2>$null
        $LASTEXITCODE | Should -Be 1
    }
    It "Outputs nothing to STDOUT when app is not found" {
        $Output = & $DetectionScript -DisplayName "NonExistentApp-Test-12345" -MinimumVersion "1.0.0.0" 2>$null
        $Output | Should -BeNullOrEmpty
    }
}

Describe "Detect-TriageApp - Parameter Validation" {
    It "Handles invalid version strings gracefully" {
        { & $DetectionScript -DisplayName "Test" -MinimumVersion "not-a-version" 2>$null } | Should -Not -Throw
    }
}
