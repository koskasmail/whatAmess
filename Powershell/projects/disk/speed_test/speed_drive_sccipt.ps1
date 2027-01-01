# --- CONFIGURATION ---
# Resolve script directory, falling back to current working directory if run from memory/selection
$ScriptDir = if ($PSScriptRoot) {
    $PSScriptRoot
} elseif ($MyInvocation.MyCommand.Path) {
    Split-Path -Parent $MyInvocation.MyCommand.Path
} else {
    $PWD.Path
}

$JsonPath = Join-Path $ScriptDir "speedPath.json"
$TestFileSizeMB = 100 # Size of test file in Megabytes

# Stop execution silently if config file is missing
if (-not (Test-Path $JsonPath)) {
    exit 1
}

# Load JSON Data
try {
    $PathData = Get-Content -Path $JsonPath -Raw | ConvertFrom-Json
} catch {
    exit 1
}

# Filter only enabled paths
$EnabledTargets = $PathData | Where-Object { $_.Enabled -eq $true }

$JobStartTime = Get-Date
$Results = @()

# Prepare 1MB buffer chunk in memory
$BufferSize = 1MB
$Buffer = New-Object byte[] $BufferSize
(New-Object Random).NextBytes($Buffer)

foreach ($Target in $EnabledTargets) {
    $StartTime = Get-Date
    $Status = "Success"
    $SpeedMBs = 0
    $DurationSec = 0
    $TestFile = Join-Path $Target.Path "SpeedTest_$([guid]::NewGuid().ToString('N')).tmp"
    $FileStream = $null

    try {
        if (-not (Test-Path $Target.Path)) {
            throw "Path does not exist or is unreachable."
        }

        $Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

        # Write file bypassing OS write cache
        $FileStream = [System.IO.FileStream]::new(
            $TestFile,
            [System.IO.FileMode]::Create,
            [System.IO.FileAccess]::Write,
            [System.IO.FileShare]::None,
            $BufferSize,
            [System.IO.FileOptions]::WriteThrough
        )

        for ($i = 0; $i -lt $TestFileSizeMB; $i++) {
            $FileStream.Write($Buffer, 0, $Buffer.Length)
        }
        $FileStream.Flush()
        $FileStream.Close()
        $FileStream.Dispose()

        $Stopwatch.Stop()
        $EndTime = Get-Date

        $DurationSec = [math]::Round($Stopwatch.Elapsed.TotalSeconds, 4)
        if ($DurationSec -gt 0) {
            $SpeedMBs = [math]::Round($TestFileSizeMB / $DurationSec, 2)
        }

        Remove-Item -Path $TestFile -Force -ErrorAction SilentlyContinue

    } catch {
        $EndTime = Get-Date
        $DurationSec = [math]::Round(($EndTime - $StartTime).TotalSeconds, 4)
        $Status = "Failed: $($_.Exception.Message)"
        if ($FileStream) { $FileStream.Dispose() }
        if (Test-Path $TestFile) { Remove-Item -Path $TestFile -Force -ErrorAction SilentlyContinue }
    }

    $Results += [PSCustomObject]@{
        Name            = $Target.Name
        Path            = $Target.Path
        Description     = $Target.Description
        StartTime       = $StartTime.ToString("yyyy-MM-ddTHH:mm:ss.fff")
        EndTime         = $EndTime.ToString("yyyy-MM-ddTHH:mm:ss.fff")
        DurationSeconds = $DurationSec
        WriteSpeedMBs   = $SpeedMBs
        Status          = $Status
    }
}

$JobEndTime = Get-Date

# Build final JSON structure
$ReportObject = [PSCustomObject]@{
    JobStartTime   = $JobStartTime.ToString("yyyy-MM-ddTHH:mm:ss")
    JobEndTime     = $JobEndTime.ToString("yyyy-MM-ddTHH:mm:ss")
    TestFileSizeMB = $TestFileSizeMB
    Results        = $Results
}

# Export to DiskspeedTest_yyyyMMddTHHmmss.json
$OutputFileName = "DiskspeedTest_$($JobStartTime.ToString('yyyyMMddTHHmmss')).json"
$OutputPath = Join-Path $ScriptDir $OutputFileName

$ReportObject | ConvertTo-Json -Depth 4 | Out-File -FilePath $OutputPath -Encoding UTF8
