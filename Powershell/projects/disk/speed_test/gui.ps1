Here is a complete PowerShell GUI script using Windows Forms that reads paths from speedPath.json, lets you select paths via checkboxes, benchmarks write speeds by creating and deleting a temporary test file, and outputs an HTML report.

1. Configuration File (speedPath.json)

Create a file named speedPath.json in the same folder as your script:
json
[
  {
    "Name": "Local C Drive",
    "Path": "C:\\Temp",
    "Description": "Primary NVMe SSD",
    "Enabled": true
  },
  {
    "Name": "Network Share 1",
    "Path": "\\\\ServerName\\SharedFolder",
    "Description": "Main File Server (1Gbps)",
    "Enabled": false
  },
  {
    "Name": "Backup NAS",
    "Path": "Z:\\Backups",
    "Description": "Secondary Storage",
    "Enabled": true
  }
]
Use code with caution.

2. PowerShell Script (SpeedTest.ps1)

Save the following code as SpeedTest.ps1 and run it. By default, it writes a 100 MB test file to each checked destination, measures the time, calculates MB/s, cleans up the test file, and opens an HTML report.
powershell
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# --- CONFIGURATION ---
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$JsonPath = Join-Path $ScriptDir "speedPath.json"
$TestFileSizeMB = 100 # Size of test file in Megabytes

# Verify JSON exists
if (-not (Test-Path $JsonPath)) {
    [System.Windows.Forms.MessageBox]::Show("Configuration file not found:`n$JsonPath", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
    exit
}

# Load JSON Data
try {
    $PathData = Get-Content -Path $JsonPath -Raw | ConvertFrom-Json
} catch {
    [System.Windows.Forms.MessageBox]::Show("Failed to parse speedPath.json:`n$_", "JSON Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
    exit
}

# --- GUI SETUP ---
$Form = New-Object System.Windows.Forms.Form
$Form.Text = "Disk & Network Write Speed Tester"
$Form.Size = New-Object System.Drawing.Size(700, 450)
$Form.StartPosition = "CenterScreen"
$Form.FormBorderStyle = "FixedDialog"
$Form.MaximizeBox = $false

# DataGridView Setup
$Grid = New-Object System.Windows.Forms.DataGridView
$Grid.Location = New-Object System.Drawing.Point(15, 15)
$Grid.Size = New-Object System.Drawing.Size(655, 320)
$Grid.AllowUserToAddRows = $false
$Grid.AllowUserToDeleteRows = $false
$Grid.RowHeadersVisible = $false
$Grid.SelectionMode = "FullRowSelect"
$Grid.AutoSizeColumnsMode = "Fill"
$Grid.BackgroundColor = [System.Drawing.Color]::White

# Define Columns
$ColCheck = New-Object System.Windows.Forms.DataGridViewCheckBoxColumn
$ColCheck.HeaderText = "Enable"
$ColCheck.Name = "Enabled"
$ColCheck.FillWeight = 12

$ColName = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$ColName.HeaderText = "Name"
$ColName.Name = "Name"
$ColName.ReadOnly = $true
$ColName.FillWeight = 23

$ColPath = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$ColPath.HeaderText = "Path"
$ColPath.Name = "Path"
$ColPath.ReadOnly = $true
$ColPath.FillWeight = 35

$ColDesc = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$ColDesc.HeaderText = "Description"
$ColDesc.Name = "Description"
$ColDesc.ReadOnly = $true
$ColDesc.FillWeight = 30

$Grid.Columns.AddRange(@($ColCheck, $ColName, $ColPath, $ColDesc))

# Populate Grid from JSON
foreach ($Item in $PathData) {
    $IsChecked = [bool]$Item.Enabled
    [void]$Grid.Rows.Add($IsChecked, $Item.Name, $Item.Path, $Item.Description)
}

# Status Label
$StatusLabel = New-Object System.Windows.Forms.Label
$StatusLabel.Location = New-Object System.Drawing.Point(15, 345)
$StatusLabel.Size = New-Object System.Drawing.Size(655, 20)
$StatusLabel.Text = "Ready. Test file size: $TestFileSizeMB MB."

# Buttons
$BtnSubmit = New-Object System.Windows.Forms.Button
$BtnSubmit.Text = "Submit"
$BtnSubmit.Location = New-Object System.Drawing.Point(15, 370)
$BtnSubmit.Size = New-Object System.Drawing.Size(100, 30)

$BtnClear = New-Object System.Windows.Forms.Button
$BtnClear.Text = "Clear"
$BtnClear.Location = New-Object System.Drawing.Point(125, 370)
$BtnClear.Size = New-Object System.Drawing.Size(100, 30)

$BtnExit = New-Object System.Windows.Forms.Button
$BtnExit.Text = "Exit"
$BtnExit.Location = New-Object System.Drawing.Point(570, 370)
$BtnExit.Size = New-Object System.Drawing.Size(100, 30)

# --- BUTTON EVENTS ---

# Clear: Uncheck all checkboxes
$BtnClear.Add_Click({
    foreach ($Row in $Grid.Rows) {
        $Row.Cells["Enabled"].Value = $false
    }
    $Grid.RefreshEdit()
})

# Exit: Close application
$BtnExit.Add_Click({
    $Form.Close()
})

# Submit: Run Speed Test & Generate Report
$BtnSubmit.Add_Click({
    $Grid.EndEdit()
    
    # Gather selected rows
    $SelectedTargets = @()
    foreach ($Row in $Grid.Rows) {
        if ($Row.Cells["Enabled"].Value -eq $true) {
            $SelectedTargets += [PSCustomObject]@{
                Name        = $Row.Cells["Name"].Value
                Path        = $Row.Cells["Path"].Value
                Description = $Row.Cells["Description"].Value
            }
        }
    }

    if ($SelectedTargets.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("Please select at least one path to test.", "No Selection", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
        return
    }

    # Disable UI during test
    $BtnSubmit.Enabled = $false
    $BtnClear.Enabled = $false
    $Grid.Enabled = $false

    $JobStartTime = Get-Date
    $Results = @()
    
    # Prepare 1MB buffer chunk in memory to write
    $BufferSize = 1MB
    $Buffer = New-Object byte[] $BufferSize
    (New-Object Random).NextBytes($Buffer)

    foreach ($Target in $SelectedTargets) {
        $StatusLabel.Text = "Testing: $($Target.Name) ($($Target.Path))..."
        [System.Windows.Forms.Application]::DoEvents()

        $StartTime = Get-Date
        $Status = "Success"
        $SpeedMBs = 0
        $TestFile = Join-Path $Target.Path "SpeedTest_$([guid]::NewGuid().ToString('N')).tmp"

        try {
            if (-not (Test-Path $Target.Path)) {
                throw "Path does not exist or is unreachable."
            }

            $Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
            
            # Write file using FileStream with WriteThrough to bypass OS write caching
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

            $DurationSec = $Stopwatch.Elapsed.TotalSeconds
            if ($DurationSec -gt 0) {
                $SpeedMBs = [math]::Round($TestFileSizeMB / $DurationSec, 2)
            }

            # Clean up test file
            Remove-Item -Path $TestFile -Force -ErrorAction SilentlyContinue

        } catch {
            $EndTime = Get-Date
            $Status = "Failed: $($_.Exception.Message)"
            if ($FileStream) { $FileStream.Dispose() }
            if (Test-Path $TestFile) { Remove-Item -Path $TestFile -Force -ErrorAction SilentlyContinue }
        }

        $Results += [PSCustomObject]@{
            Name        = $Target.Name
            Path        = $Target.Path
            Description = $Target.Description
            StartTime   = $StartTime.ToString("yyyy-MM-dd HH:mm:ss.fff")
            EndTime     = $EndTime.ToString("yyyy-MM-dd HH:mm:ss.fff")
            DurationSec = [math]::Round(($EndTime - $StartTime).TotalSeconds, 3)
            SpeedMBs    = "$SpeedMBs MB/s"
            Status      = $Status
        }
    }

    $JobEndTime = Get-Date
    $StatusLabel.Text = "Test completed. Generating report..."
    [System.Windows.Forms.Application]::DoEvents()

    # --- GENERATE HTML REPORT ---
    $ReportFileName = "SpeedReport_$($JobStartTime.ToString('yyyyMMdd_HHmmss')).html"
    $ReportPath = Join-Path $ScriptDir $ReportFileName

    $TableRows = ""
    foreach ($Res in $Results) {
        $RowColor = if ($Res.Status -eq "Success") { "#ffffff" } else { "#ffe6e6" }
        $TableRows += @"
        <tr style="background-color: $RowColor;">
            <td>$($Res.Name)</td>
            <td>$($Res.Path)</td>
            <td>$($Res.Description)</td>
            <td>$($Res.StartTime)</td>
            <td>$($Res.EndTime)</td>
            <td>$($Res.DurationSec) s</td>
            <td><strong>$($Res.SpeedMBs)</strong></td>
            <td>$($Res.Status)</td>
        </tr>
"@
    }

    $HtmlContent = @"
<!DOCTYPE html>
<html>
<head>
    <title>Write Speed Test Report</title>
    <style>
        body { font-family: Segoe UI, Tahoma, sans-serif; margin: 30px; color: #333; }
        h2 { color: #005a9e; }
        .summary { background: #f4f4f4; padding: 15px; border-left: 4px solid #005a9e; margin-bottom: 20px; }
        table { border-collapse: collapse; width: 100%; font-size: 14px; }
        th, td { border: 1px solid #ddd; padding: 10px; text-align: left; }
        th { background-color: #005a9e; color: white; }
    </style>
</head>
<body>
    <h2>Write Speed Test Report</h2>
    <div class="summary">
        <strong>Job Start Time:</strong> $($JobStartTime.ToString("yyyy-MM-dd HH:mm:ss"))<br>
        <strong>Job End Time:</strong> $($JobEndTime.ToString("yyyy-MM-dd HH:mm:ss"))<br>
        <strong>Test File Size:</strong> $TestFileSizeMB MB
    </div>
    <table>
        <thead>
            <tr>
                <th>Name</th>
                <th>Path</th>
                <th>Description</th>
                <th>Start Time</th>
                <th>End Time</th>
                <th>Duration</th>
                <th>Write Speed</th>
                <th>Status</th>
            </tr>
        </thead>
        <tbody>
            $TableRows
        </tbody>
    </table>
</body>
</html>
"@

    $HtmlContent | Out-File -FilePath $ReportPath -Encoding UTF8

    # Re-enable UI
    $BtnSubmit.Enabled = $true
    $BtnClear.Enabled = $true
    $Grid.Enabled = $true
    $StatusLabel.Text = "Report saved to $ReportFileName"

    # Open Report automatically
    Start-Process $ReportPath
})

# Add controls and launch
$Form.Controls.AddRange(@($Grid, $StatusLabel, $BtnSubmit, $BtnClear, $BtnExit))
[void]$Form.ShowDialog()
Use code with caution.

Key Features Included

• Accurate Disk/Network Timing: Uses System.IO.FileOptions.WriteThrough so Windows doesn't fake fast speeds by caching the file in RAM before writing to the drive or network.
• Automatic Cleanup: Deletes the temporary .tmp file immediately after each path finishes testing.
• Error Handling: If a network drive is offline or you lack write permissions, it catches the error, logs it in red on the report, and continues testing the remaining paths.
Would you like to adjust any part of this setup, such as:
• Report format (e.g., exporting to CSV or plain text instead of HTML)
• Test file size (adding an input box in the UI to change the MB size dynamically)
• Saving checkbox states back to speedPath.json when you click Submit or Clear
