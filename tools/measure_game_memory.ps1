# Sample an existing process without changing or restarting it.
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateRange(1, 2147483647)]
    [int]$ProcessId,

    [Parameter(Mandatory = $true)]
    [string]$OutputPath,

    [ValidateRange(1, 3600)]
    [int]$IntervalSeconds = 30,

    [ValidateRange(1, 86400)]
    [int]$DurationSeconds = 1800
)

$ErrorActionPreference = 'Stop'
$process = Get-Process -Id $ProcessId -ErrorAction Stop
try {
    $startTime = $process.StartTime.ToUniversalTime().Ticks
} finally {
    $process.Dispose()
}

$fullPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
# CreateNew preserves existing captures and other files.
$file = [System.IO.File]::Open($fullPath, [System.IO.FileMode]::CreateNew,
    [System.IO.FileAccess]::Write, [System.IO.FileShare]::Read)
$writer = $null
try {
    $writer = New-Object System.IO.StreamWriter($file, (New-Object System.Text.UTF8Encoding($false)))
    $writer.AutoFlush = $true
    $writer.WriteLine('utc,elapsed_ms,pid,private_bytes,working_set_bytes,virtual_bytes,handle_count,thread_count')
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    Write-Host ("Sampling process {0}; press Ctrl+C to stop. CSV: {1}" -f $ProcessId, $fullPath)
    while ($true) {
        try {
            $process = Get-Process -Id $ProcessId -ErrorAction Stop
        } catch [Microsoft.PowerShell.Commands.ProcessCommandException] {
            Write-Host 'The process exited; sampling stopped.'
            break
        }
        try {
            # A new process can reuse an exited process's PID.
            if ($process.StartTime.ToUniversalTime().Ticks -ne $startTime) {
                Write-Host 'The process changed; sampling stopped.'
                break
            }
            $process.Refresh()
            $utc = [DateTime]::UtcNow.ToString('o', [Globalization.CultureInfo]::InvariantCulture)
            $elapsed = $clock.ElapsedMilliseconds
            $private = [Int64]$process.PrivateMemorySize64
            $working = [Int64]$process.WorkingSet64
            $virtual = [Int64]$process.VirtualMemorySize64
            $handles = [Int64]$process.HandleCount
            $threads = [Int64]$process.Threads.Count
            $writer.WriteLine(('{0},{1},{2},{3},{4},{5},{6},{7}' -f
                $utc, $elapsed, $ProcessId, $private, $working, $virtual, $handles, $threads))
        } finally {
            $process.Dispose()
        }
        $remaining = ($DurationSeconds * 1000) - $clock.ElapsedMilliseconds
        if ($remaining -le 0) { break }
        Start-Sleep -Milliseconds ([int][Math]::Min($IntervalSeconds * 1000, $remaining))
    }
} finally {
    if ($null -ne $writer) { $writer.Dispose() } else { $file.Dispose() }
}
