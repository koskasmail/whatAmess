Here is the headless PowerShell script (SpeedTestSilent.ps1) that reads speedPath.json without displaying a GUI, runs the write speed test on every path where "Enabled": true, and exports all results to DiskspeedTest_yyyyMMddTHHmmss.json.

PowerShell Script (SpeedTestSilent.ps1)

Save this file in the same folder as your speedPath.json file.
powershell
# --- CONFIGURATION ---
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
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
Use code with caution.

Example Output (DiskspeedTest_20261231T114200.json)

json
{
  "JobStartTime": "2026-12-31T11:42:00",
  "JobEndTime": "2026-12-31T11:42:05",
  "TestFileSizeMB": 100,
  "Results": [
    {
      "Name": "Local C Drive",
      "Path": "C:\\Temp",
      "Description": "Primary NVMe SSD",
      "StartTime": "2026-12-31T11:42:00.120",
      "EndTime": "2026-12-31T11:42:00.340",
      "DurationSeconds": 0.22,
      "WriteSpeedMBs": 454.55,
      "Status": "Success"
    }
  ]
}
Use code with caution.

Running Completely Hidden (Optional)

If you run this via Windows Task Scheduler or a shortcut and want to prevent even a brief black console window flash, run powershell.exe with these arguments:
text
powershell.exe -WindowStyle Hidden -ExecutionPolicy Bypass -File "C:\YourFolder\SpeedTestSilent.ps1"
Use code with caution.
Would you like to add any of the following options to this silent script:
• Command-line parameters (e.g., passing -TestSizeMB 500 or a custom -OutputFolder path)
• Read speed testing (measuring read MB/s before deleting the temporary file)
• Log rotation (automatically deleting output JSON files older than a certain number of days)
