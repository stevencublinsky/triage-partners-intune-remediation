<#
.SYNOPSIS
    Triage Partners Enterprise Logging Standard Module
.DESCRIPTION
    Enforces real-time logging to the mandated path with strict tokenized format:
    [YYYY-MM-DD HH:MM:SS] [LEVEL] [COMPONENT] Message
    Captures STDOUT and STDERR from child processes asynchronously.
    Thread-safe via mutex locking for concurrent IME executions.
.NOTES
    Version: 2.0.0
    Author: Principal EMS Solutions Architect
    Date: 2026-07-12
    Compatibility: PowerShell 5.1+ (System context compatible)
#>

function Write-TriageLog {
    <#
    .SYNOPSIS
        Writes a tokenized log entry conforming to the Enterprise Logging Standard.
    .PARAMETER Message
        The log message body.
    .PARAMETER Level
        Severity level: INFO, WARN, ERROR, DEBUG.
    .PARAMETER Component
        Functional component tag (e.g., "PolicyDeployer", "Detection").
    .PARAMETER LogPath
        Target directory for log files. Defaults to Intune IME path.
    .PARAMETER LogFileName
        Name of the log file.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Message,
        [Parameter()][ValidateSet("INFO","WARN","ERROR","DEBUG")][string]$Level = "INFO",
        [Parameter()][string]$Component = "Default",
        [Parameter()][string]$LogPath = "C:\ProgramData\Microsoft\IntuneManagementExtension\Logs",
        [Parameter()][string]$LogFileName = "TriagePartners_Policy.log"
    )

    # Ensure log directory exists (System context safe)
    if (-not (Test-Path -Path $LogPath)) {
        try {
            New-Item -ItemType Directory -Path $LogPath -Force -ErrorAction Stop | Out-Null
        } catch {
            $LogPath = "$env:TEMP\TriagePartnersLogs"
            New-Item -ItemType Directory -Path $LogPath -Force -ErrorAction SilentlyContinue | Out-Null
        }
    }

    $LogFile = Join-Path $LogPath $LogFileName
    $Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $LogEntry = "[$Timestamp] [$Level] [$Component] $Message"

    # Thread-safe file write using named mutex
    $MutexName = "TriageLogMutex_$($LogFileName -replace '\W','')"
    $Mutex = $null
    $Created = $false

    try {
        $Mutex = [System.Threading.Mutex]::new($false, $MutexName, [ref]$Created)
        [void]$Mutex.WaitOne(5000)  # 5 second timeout

        # Use StreamWriter for atomic append
        $Stream = [System.IO.StreamWriter]::new($LogFile, $true)
        $Stream.WriteLine($LogEntry)
        $Stream.Close()
    } catch {
        # Fallback to Add-Content if stream write fails
        Add-Content -Path $LogFile -Value $LogEntry -ErrorAction SilentlyContinue
    } finally {
        if ($Mutex) {
            [void]$Mutex.ReleaseMutex()
            $Mutex.Dispose()
        }
    }

    # Emit to STDOUT so Intune IME captures it
    Write-Output $LogEntry
}

function Invoke-TriageProcess {
    <#
    .SYNOPSIS
        Executes a child process with async STDOUT/STDERR capture and timeout.
    .DESCRIPTION
        Wraps ProcessStartInfo with async stream reading to prevent deadlocks
        on verbose installers (MSI, ODT). Returns exit code and captured output.
    .PARAMETER FilePath
        Path to the executable.
    .PARAMETER Arguments
        Command-line arguments.
    .PARAMETER TimeoutSeconds
        Maximum wait time before killing the process. Default: 7200 (2 hours).
    .PARAMETER Component
        Component tag for logging.
    .OUTPUTS
        PSCustomObject with ExitCode, StdOut, StdErr properties.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter()][string]$Arguments,
        [Parameter()][int]$TimeoutSeconds = 7200,
        [Parameter()][string]$Component = "ProcessRunner"
    )

    Write-TriageLog -Message "Starting: $FilePath $Arguments" -Level "INFO" -Component $Component

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    $psi.Arguments = $Arguments
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = (Get-Location).Path

    try {
        $proc = [System.Diagnostics.Process]::Start($psi)
    } catch {
        Write-TriageLog -Message "Failed to start process: $($_.Exception.Message)" -Level "ERROR" -Component $Component
        return @{ ExitCode = 1; StdOut = ""; StdErr = $_.Exception.Message }
    }

    # Asynchronous read to prevent deadlocks on verbose MSI output
    $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
    $stderrTask = $proc.StandardError.ReadToEndAsync()

    $completed = $proc.WaitForExit($TimeoutSeconds * 1000)

    if (-not $completed) {
        Write-TriageLog -Message "PROCESS TIMEOUT after $TimeoutSeconds seconds. Killing PID $($proc.Id)." -Level "ERROR" -Component $Component
        try {
            Stop-Process -Id $proc.Id -Force -ErrorAction Stop
        } catch {
            Write-TriageLog -Message "Failed to kill timed-out process: $($_.Exception.Message)" -Level "WARN" -Component $Component
        }
        return @{ ExitCode = 1; StdOut = ""; StdErr = "Process timed out after $TimeoutSeconds seconds" }
    }

    $stdout = $stdoutTask.Result
    $stderr = $stderrTask.Result

    if ($stdout) {
        Write-TriageLog -Message "STDOUT: $stdout" -Level "DEBUG" -Component $Component
    }
    if ($stderr) {
        Write-TriageLog -Message "STDERR: $stderr" -Level "WARN" -Component $Component
    }

    Write-TriageLog -Message "Process exited with code: $($proc.ExitCode)" -Level "INFO" -Component $Component

    return @{
        ExitCode = $proc.ExitCode
        StdOut   = $stdout
        StdErr   = $stderr
    }
}

function Test-MeteredConnection {
    <#
    .SYNOPSIS
        Detects if the current network connection is metered.
    .OUTPUTS
        Boolean. $true if metered, $false otherwise.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][string]$Component = "NetworkCheck"
    )

    try {
        $Profile = Get-NetConnectionProfile -ErrorAction Stop | Select-Object -First 1
        if ($Profile.NetworkCostType -in @("Fixed", "Variable")) {
            Write-TriageLog -Message "Metered connection detected (Type: $($Profile.NetworkCostType))." -Level "WARN" -Component $Component
            return $true
        }
    } catch {
        Write-TriageLog -Message "Could not determine network cost: $($_.Exception.Message)" -Level "WARN" -Component $Component
    }

    Write-TriageLog -Message "Connection is unmetered. Proceeding." -Level "DEBUG" -Component $Component
    return $false
}

Export-ModuleMember -Function Write-TriageLog, Invoke-TriageProcess, Test-MeteredConnection
