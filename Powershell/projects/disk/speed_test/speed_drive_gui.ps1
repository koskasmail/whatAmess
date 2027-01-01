Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# --- CONFIGURATION ---
$ScriptDir = if ($PSScriptRoot) {
    $PSScriptRoot
} elseif ($MyInvocation.MyCommand.Path) {
    Split-Path -Parent $MyInvocation.MyCommand.Path
} else {
    $PWD.Path
}

$JsonPath = Join-Path $ScriptDir "speedPath.json"
$TestFileSizeMB = 100 # Size of test file in Megabytes
$script:LastReportPath = $null

# Helper: Save current DataGridView state back to speedPath.json
function Save-GridToJson {
    param($DataGrid, $FilePath)
    $Items = @()
    foreach ($Row in $DataGrid.Rows) {
        if (-not $Row.IsNewRow) {
            $Items += [PSCustomObject]@{
                Name    = [string]$Row.Cells["Name"].Value
                Path    = [string]$Row.Cells["Path"].Value
                Comment = [string]$Row.Cells["Comment"].Value
                Enabled = [bool]$Row.Cells["Enabled"].Value
            }
        }
    }
    if ($Items.Count -eq 0) {
        "[]" | Out-File -FilePath $FilePath -Encoding UTF8
    } else {
        ConvertTo-Json -InputObject @($Items) -Depth 3 | Out-File -FilePath $FilePath -Encoding UTF8
    }
}

# Helper: Popup Dialog for Add / Edit
function Show-EntryDialog {
    param(
        [string]$Title,
        [bool]$Enabled = $true,
        [string]$Name = "",
        [string]$Path = "",
        [string]$Comment = ""
    )

    $Dlg = New-Object System.Windows.Forms.Form
    $Dlg.Text = $Title
    $Dlg.Size = New-Object System.Drawing.Size(440, 260)
    $Dlg.StartPosition = "CenterParent"
    $Dlg.FormBorderStyle = "FixedDialog"
    $Dlg.MaximizeBox = $false
    $Dlg.MinimizeBox = $false

    # Enable Checkbox
    $ChkEnabled = New-Object System.Windows.Forms.CheckBox
    $ChkEnabled.Text = "Enable this path for testing"
    $ChkEnabled.Checked = $Enabled
    $ChkEnabled.Location = New-Object System.Drawing.Point(100, 15)
    $ChkEnabled.Size = New-Object System.Drawing.Size(250, 22)

    # Name
    $LblName = New-Object System.Windows.Forms.Label
    $LblName.Text = "Name:"
    $LblName.Location = New-Object System.Drawing.Point(20, 50)
    $LblName.Size = New-Object System.Drawing.Size(75, 20)

    $TxtName = New-Object System.Windows.Forms.TextBox
    $TxtName.Text = $Name
    $TxtName.Location = New-Object System.Drawing.Point(100, 47)
    $TxtName.Size = New-Object System.Drawing.Size(300, 22)

    # Path + Browse Button
    $LblPath = New-Object System.Windows.Forms.Label
    $LblPath.Text = "Path:"
    $LblPath.Location = New-Object System.Drawing.Point(20, 85)
    $LblPath.Size = New-Object System.Drawing.Size(75, 20)

    $TxtPath = New-Object System.Windows.Forms.TextBox
    $TxtPath.Text = $Path
    $TxtPath.Location = New-Object System.Drawing.Point(100, 82)
    $TxtPath.Size = New-Object System.Drawing.Size(240, 22)

    $BtnBrowse = New-Object System.Windows.Forms.Button
    $BtnBrowse.Text = "..."
    $BtnBrowse.Location = New-Object System.Drawing.Point(345, 81)
    $BtnBrowse.Size = New-Object System.Drawing.Size(55, 24)
    $BtnBrowse.Add_Click({
        $FolderDlg = New-Object System.Windows.Forms.FolderBrowserDialog
        if ($TxtPath.Text -and (Test-Path $TxtPath.Text)) {
            $FolderDlg.SelectedPath = $TxtPath.Text
        }
        if ($FolderDlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $TxtPath.Text = $FolderDlg.SelectedPath
        }
    })

    # Comment
    $LblComment = New-Object System.Windows.Forms.Label
    $LblComment.Text = "Comment:"
    $LblComment.Location = New-Object System.Drawing.Point(20, 120)
    $LblComment.Size = New-Object System.Drawing.Size(75, 20)

    $TxtComment = New-Object System.Windows.Forms.TextBox
    $TxtComment.Text = $Comment
    $TxtComment.Location = New-Object System.Drawing.Point(100, 117)
    $TxtComment.Size = New-Object System.Drawing.Size(300, 22)

    # Dialog Buttons: Save, Clear, Exit
    $BtnDlgSave = New-Object System.Windows.Forms.Button
    $BtnDlgSave.Text = "Save"
    $BtnDlgSave.Location = New-Object System.Drawing.Point(100, 165)
    $BtnDlgSave.Size = New-Object System.Drawing.Size(90, 30)

    $BtnDlgClear = New-Object System.Windows.Forms.Button
    $BtnDlgClear.Text = "Clear"
    $BtnDlgClear.Location = New-Object System.Drawing.Point(205, 165)
    $BtnDlgClear.Size = New-Object System.Drawing.Size(90, 30)

    $BtnDlgExit = New-Object System.Windows.Forms.Button
    $BtnDlgExit.Text = "Exit"
    $BtnDlgExit.Location = New-Object System.Drawing.Point(310, 165)
    $BtnDlgExit.Size = New-Object System.Drawing.Size(90, 30)

    $script:DialogOutput = $null

    $BtnDlgSave.Add_Click({
        if ([string]::IsNullOrWhiteSpace($TxtName.Text) -or [string]::IsNullOrWhiteSpace($TxtPath.Text)) {
            [System.Windows.Forms.MessageBox]::Show("Name and Path are required.", "Validation", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
            return
        }
        $script:DialogOutput = [PSCustomObject]@{
            Enabled = $ChkEnabled.Checked
            Name    = $TxtName.Text.Trim()
            Path    = $TxtPath.Text.Trim()
            Comment = $TxtComment.Text.Trim()
        }
        $Dlg.DialogResult = [System.Windows.Forms.DialogResult]::OK
        $Dlg.Close()
    })

    $BtnDlgClear.Add_Click({
        $ChkEnabled.Checked = $false
        $TxtName.Text = ""
        $TxtPath.Text = ""
        $TxtComment.Text = ""
    })

    $BtnDlgExit.Add_Click({
        $Dlg.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
        $Dlg.Close()
    })

    $Dlg.Controls.AddRange(@($ChkEnabled, $LblName, $TxtName, $LblPath, $TxtPath, $BtnBrowse, $LblComment, $TxtComment, $BtnDlgSave, $BtnDlgClear, $BtnDlgExit))
    [void]$Dlg.ShowDialog()
    return $script:DialogOutput
}

# Load JSON Data (or initialize empty array if missing)
$PathData = @()
if (Test-Path $JsonPath) {
    try {
        $RawJson = Get-Content -Path $JsonPath -Raw
        if (-not [string]::IsNullOrWhiteSpace($RawJson)) {
            $PathData = @($RawJson | ConvertFrom-Json)
        }
    } catch {
        [System.Windows.Forms.MessageBox]::Show("Failed to parse speedPath.json:`n$_", "JSON Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        exit
    }
}

# --- MAIN GUI SETUP ---
$Form = New-Object System.Windows.Forms.Form
$Form.Text = "Disk & Network Write Speed Tester"
$Form.Size = New-Object System.Drawing.Size(740, 490)
$Form.StartPosition = "CenterScreen"
$Form.FormBorderStyle = "FixedDialog"
$Form.MaximizeBox = $false

# Top Management Buttons: Add, Edit, Delete, Clear
$BtnAdd = New-Object System.Windows.Forms.Button
$BtnAdd.Text = "Add"
$BtnAdd.Location = New-Object System.Drawing.Point(15, 15)
$BtnAdd.Size = New-Object System.Drawing.Size(90, 28)

$BtnEdit = New-Object System.Windows.Forms.Button
$BtnEdit.Text = "Edit"
$BtnEdit.Location = New-Object System.Drawing.Point(115, 15)
$BtnEdit.Size = New-Object System.Drawing.Size(90, 28)

$BtnDelete = New-Object System.Windows.Forms.Button
$BtnDelete.Text = "Delete"
$BtnDelete.Location = New-Object System.Drawing.Point(215, 15)
$BtnDelete.Size = New-Object System.Drawing.Size(90, 28)

$BtnClear = New-Object System.Windows.Forms.Button
$BtnClear.Text = "Clear Checks"
$BtnClear.Location = New-Object System.Drawing.Point(605, 15)
$BtnClear.Size = New-Object System.Drawing.Size(105, 28)

# DataGridView Setup
$Grid = New-Object System.Windows.Forms.DataGridView
$Grid.Location = New-Object System.Drawing.Point(15, 52)
$Grid.Size = New-Object System.Drawing.Size(695, 320)
$Grid.AllowUserToAddRows = $false
$Grid.AllowUserToDeleteRows = $false
$Grid.RowHeadersVisible = $false
$Grid.SelectionMode = "FullRowSelect"
$Grid.MultiSelect = $false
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

$ColComment = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$ColComment.HeaderText = "Comment"
$ColComment.Name = "Comment"
$ColComment.ReadOnly = $true
$ColComment.FillWeight = 30

$Grid.Columns.AddRange(@($ColCheck, $ColName, $ColPath, $ColComment))

# Populate Grid from JSON (supports both 'Comment' and legacy 'Description')
foreach ($Item in $PathData) {
    $IsChecked = [bool]$Item.Enabled
    $CommentText = if ($null -ne $Item.Comment) { $Item.Comment } else { $Item.Description }
    [void]$Grid.Rows.Add($IsChecked, $Item.Name, $Item.Path, $CommentText)
}

# Save checkbox toggles immediately to JSON when clicked
$Grid.Add_CurrentCellDirtyStateChanged({
    if ($Grid.IsCurrentCellDirty) {
        $Grid.CommitEdit([System.Windows.Forms.DataGridViewDataErrorContexts]::Commit)
        Save-GridToJson -DataGrid $Grid -FilePath $JsonPath
    }
})

# Status Label
$StatusLabel = New-Object System.Windows.Forms.Label
$StatusLabel.Location = New-Object System.Drawing.Point(15, 382)
$StatusLabel.Size = New-Object System.Drawing.Size(695, 20)
$StatusLabel.Text = "Ready. Test file size: $TestFileSizeMB MB."

# Bottom Action Buttons: Submit -> Output -> Exit
$BtnSubmit = New-Object System.Windows.Forms.Button
$BtnSubmit.Text = "Submit"
$BtnSubmit.Location = New-Object System.Drawing.Point(15, 410)
$BtnSubmit.Size = New-Object System.Drawing.Size(110, 32)

$BtnOutput = New-Object System.Windows.Forms.Button
$BtnOutput.Text = "Output"
$BtnOutput.Location = New-Object System.Drawing.Point(135, 410)
$BtnOutput.Size = New-Object System.Drawing.Size(110, 32)
$BtnOutput.Enabled = $false

$BtnExit = New-Object System.Windows.Forms.Button
$BtnExit.Text = "Exit"
$BtnExit.Location = New-Object System.Drawing.Point(600, 410)
$BtnExit.Size = New-Object System.Drawing.Size(110, 32)

# --- BUTTON EVENTS ---

# Add: Open dialog and append new row to table & JSON
$BtnAdd.Add_Click({
    $Entry = Show-EntryDialog -Title "Add New Path"
    if ($null -ne $Entry) {
        [void]$Grid.Rows.Add($Entry.Enabled, $Entry.Name, $Entry.Path, $Entry.Comment)
        Save-GridToJson -DataGrid $Grid -FilePath $JsonPath
        $StatusLabel.Text = "Added '$($Entry.Name)' and saved to speedPath.json."
    }
})

# Edit: Open dialog pre-filled with selected row and update table & JSON
$BtnEdit.Add_Click({
    if ($Grid.SelectedRows.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("Please select a row in the table to edit.", "No Row Selected", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        return
    }
    $Row = $Grid.SelectedRows[0]
    $Entry = Show-EntryDialog `
        -Title "Edit Path" `
        -Enabled ([bool]$Row.Cells["Enabled"].Value) `
        -Name ([string]$Row.Cells["Name"].Value) `
        -Path ([string]$Row.Cells["Path"].Value) `
        -Comment ([string]$Row.Cells["Comment"].Value)

    if ($null -ne $Entry) {
        $Row.Cells["Enabled"].Value = $Entry.Enabled
        $Row.Cells["Name"].Value = $Entry.Name
        $Row.Cells["Path"].Value = $Entry.Path
        $Row.Cells["Comment"].Value = $Entry.Comment
        Save-GridToJson -DataGrid $Grid -FilePath $JsonPath
        $StatusLabel.Text = "Updated '$($Entry.Name)' and saved to speedPath.json."
    }
})

# Delete: Remove selected row from table & JSON
$BtnDelete.Add_Click({
    if ($Grid.SelectedRows.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("Please select a row in the table to delete.", "No Row Selected", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        return
    }
    $Row = $Grid.SelectedRows[0]
    $TargetName = $Row.Cells["Name"].Value
    $Confirm = [System.Windows.Forms.MessageBox]::Show("Delete '$TargetName' from the list?", "Confirm Delete", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
    if ($Confirm -eq [System.Windows.Forms.DialogResult]::Yes) {
        $Grid.Rows.Remove($Row)
        Save-GridToJson -DataGrid $Grid -FilePath $JsonPath
        $StatusLabel.Text = "Deleted '$TargetName' and saved to speedPath.json."
    }
})

# Clear: Uncheck all checkboxes and update JSON
$BtnClear.Add_Click({
    foreach ($Row in $Grid.Rows) {
        $Row.Cells["Enabled"].Value = $false
    }
    $Grid.RefreshEdit()
    Save-GridToJson -DataGrid $Grid -FilePath $JsonPath
    $StatusLabel.Text = "All checkboxes cleared."
})

# Output: Open/Display the generated JSON report
$BtnOutput.Add_Click({
    if ($script:LastReportPath -and (Test-Path $script:LastReportPath)) {
        Start-Process "notepad.exe" -ArgumentList "`"$($script:LastReportPath)`""
    } else {
        [System.Windows.Forms.MessageBox]::Show("No report available yet. Run a test with Submit first.", "No Report", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
    }
})

# Exit: Save state and close application
$BtnExit.Add_Click({
    $Grid.EndEdit()
    Save-GridToJson -DataGrid $Grid -FilePath $JsonPath
    $Form.Close()
})

# Submit: Run Speed Test & Generate JSON Report
$BtnSubmit.Add_Click({
    $Grid.EndEdit()
    Save-GridToJson -DataGrid $Grid -FilePath $JsonPath

    # Gather selected rows
    $SelectedTargets = @()
    foreach ($Row in $Grid.Rows) {
        if ($Row.Cells["Enabled"].Value -eq $true) {
            $SelectedTargets += [PSCustomObject]@{
                Name    = $Row.Cells["Name"].Value
                Path    = $Row.Cells["Path"].Value
                Comment = $Row.Cells["Comment"].Value
            }
        }
    }

    if ($SelectedTargets.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("Please enable at least one path to test.", "No Selection", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
        return
    }

    # Disable UI during test
    $BtnSubmit.Enabled = $false
    $BtnOutput.Enabled = $false
    $BtnAdd.Enabled = $false
    $BtnEdit.Enabled = $false
    $BtnDelete.Enabled = $false
    $BtnClear.Enabled = $false
    $Grid.Enabled = $false

    $JobStartTime = Get-Date
    $Results = @()

    # Prepare 1MB buffer chunk in memory
    $BufferSize = 1MB
    $Buffer = New-Object byte[] $BufferSize
    (New-Object Random).NextBytes($Buffer)

    foreach ($Target in $SelectedTargets) {
        $StatusLabel.Text = "Testing: $($Target.Name) ($($Target.Path))..."
        [System.Windows.Forms.Application]::DoEvents()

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
            $FileStream = $null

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
            Comment         = $Target.Comment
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
    $ReportFileName = "DiskspeedTest_$($JobStartTime.ToString('yyyyMMddTHHmmss')).json"
    $script:LastReportPath = Join-Path $ScriptDir $ReportFileName

    $ReportObject | ConvertTo-Json -Depth 4 | Out-File -FilePath $script:LastReportPath -Encoding UTF8

    # Re-enable UI
    $BtnSubmit.Enabled = $true
    $BtnOutput.Enabled = $true
    $BtnAdd.Enabled = $true
    $BtnEdit.Enabled = $true
    $BtnDelete.Enabled = $true
    $BtnClear.Enabled = $true
    $Grid.Enabled = $true
    $StatusLabel.Text = "Done! JSON report saved: $ReportFileName (Click 'Output' to view)"
})

# Add controls and launch
$Form.Controls.AddRange(@($BtnAdd, $BtnEdit, $BtnDelete, $BtnClear, $Grid, $StatusLabel, $BtnSubmit, $BtnOutput, $BtnExit))
[void]$Form.ShowDialog()
