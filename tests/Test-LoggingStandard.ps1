<#
.SYNOPSIS
    Pester tests for the Enterprise Logging Standard module.
.DESCRIPTION
    Validates Write-TriageLog and Invoke-TriageProcess functions
    against the mandated tokenized format and behavior contracts.
.NOTES
    Run: Invoke-Pester .\Test-LoggingStandard.ps1 -Output Detailed
#>
BeforeAll {
    $ModulePath = "..\scripts\modules\TriagePartners-LoggingStandard.psm1"
    if (Test-Path $ModulePath) {
        Import-Module $ModulePath -Force
    } else {
        throw "Logging module not found at: $ModulePath"
    }
    $TestLogPath = "TestDrive:\Logs"
    $TestLogFile = "Test_Policy.log"
}

Describe "Write-TriageLog" {
    It "Creates log file with correct tokenized format" {
        Write-TriageLog -Message "Test message" -Level "INFO" -Component "Test" -LogPath $TestLogPath -LogFileName $TestLogFile
        $LogFile = Join-Path $TestLogPath $TestLogFile
        $LogFile | Should -Exist
        $Content = Get-Content $LogFile -Raw
        $Content | Should -Match "\[\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\] \[INFO\] \[Test\] Test message"
    }
    It "Supports all severity levels" {
        foreach ($level in @("INFO","WARN","ERROR","DEBUG")) {
            Write-TriageLog -Message "Level test $level" -Level $level -Component "Levels" -LogPath $TestLogPath -LogFileName $TestLogFile
        }
        $Content = Get-Content (Join-Path $TestLogPath $TestLogFile)
        foreach ($level in @("INFO","WARN","ERROR","DEBUG")) {
            $Content | Where-Object { $_ -match "\[$level\]" } | Should -Not -BeNullOrEmpty
        }
    }
    It "Appends to existing log file (does not overwrite)" {
        1..5 | ForEach-Object {
            Write-TriageLog -Message "Append test $_" -Level "INFO" -Component "Append" -LogPath $TestLogPath -LogFileName $TestLogFile
        }
        $Content = Get-Content (Join-Path $TestLogPath $TestLogFile)
        ($Content | Where-Object { $_ -match "Append test" }).Count | Should -BeGreaterOrEqual 5
    }
    It "Emits to STDOUT for Intune IME capture" {
        $Output = Write-TriageLog -Message "STDOUT test" -Level "INFO" -Component "STDOUT" -LogPath $TestLogPath -LogFileName $TestLogFile
        $Output | Should -Match "STDOUT test"
    }
}

Describe "Invoke-TriageProcess" {
    It "Executes a simple command and returns exit code 0" {
        $Result = Invoke-TriageProcess -FilePath "cmd.exe" -Arguments "/c echo test" -TimeoutSeconds 30 -Component "Test"
        $Result.ExitCode | Should -Be 0
        $Result.StdOut.Trim() | Should -Be "test"
    }
    It "Captures STDERR output" {
        $Result = Invoke-TriageProcess -FilePath "cmd.exe" -Arguments "/c echo error 1>&2" -TimeoutSeconds 30 -Component "Test"
        $Result.StdErr.Trim() | Should -Be "error"
    }
    It "Returns non-zero exit code on command failure" {
        $Result = Invoke-TriageProcess -FilePath "cmd.exe" -Arguments "/c exit 5" -TimeoutSeconds 30 -Component "Test"
        $Result.ExitCode | Should -Be 5
    }
    It "Handles timeout correctly" {
        $Start = Get-Date
        $Result = Invoke-TriageProcess -FilePath "cmd.exe" -Arguments "/c timeout /t 10 /nobreak" -TimeoutSeconds 2 -Component "Test"
        $Elapsed = (Get-Date) - $Start
        $Result.ExitCode | Should -Be 1
        $Result.StdErr | Should -Match "timed out"
        $Elapsed.TotalSeconds | Should -BeLessThan 5
    }
}
