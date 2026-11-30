
# ================================================================
# SERVER MONITOR - FULL VERSION
#
# PowerShell: 5.1+
# Monitoring: LOCAL COMPUTER ONLY
#
# Input:
#   info.json
#
# Output:
#   C:\temp\i-SERVERNAME.json
#
# Features:
#   1. Server information
#   2. Date and time
#   3. Windows services
#   4. Service process resource consumption
#   5. Unique process monitoring
#   6. CPU usage
#   7. RAM usage
#   8. Storage information
#   9. Error reporting
#
# No remote connection
# No WinRM
# No remote desktop
# ================================================================

$ErrorActionPreference = "Stop"

# ================================================================
# 01. CONFIGURATION
# ================================================================

$ScriptPath = Split-Path -Parent $MyInvocation.MyCommand.Path

$InputFile = Join-Path $ScriptPath "info.json"

# ================================================================
# 02. FUNCTIONS
# ================================================================

function Convert-ToMB {

    param(
        [double]$Value
    )

    return [math]::Round($Value / 1MB, 2)
}

function Write-Section {

    param(
        [string]$Title
    )

    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host " $Title" -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor Cyan
}

function Get-ResourceStatus {

    param(
        [double]$Usage
    )

    if ($Usage -ge 90) {
        return "Critical"
    }
    elseif ($Usage -ge 75) {
        return "Warning"
    }
    else {
        return "Normal"
    }
}

function Write-Usage {

    param(
        [string]$Label,
        [double]$Usage
    )

    $Color = "Green"

    if ($Usage -ge 90) {
        $Color = "Red"
    }
    elseif ($Usage -ge 75) {
        $Color = "Yellow"
    }

    Write-Host ("{0,-15} {1,8}%" -f $Label, $Usage) -ForegroundColor $Color
}

# ================================================================
# 03. READ CONFIGURATION
# ================================================================

if (!(Test-Path -LiteralPath $InputFile)) {

    Write-Host "ERROR: info.json not found!" -ForegroundColor Red
    exit 1
}

try {

    $Config = Get-Content -LiteralPath $InputFile -Raw |
        ConvertFrom-Json

    if ([string]::IsNullOrWhiteSpace($Config.'server-name')) {
        throw "server-name is missing from info.json"
    }

    # Always monitor the actual local computer
    $ServerName = $env:COMPUTERNAME

    # Output directory
    $OutputPath = $Config.'output-path'

    if ([string]::IsNullOrWhiteSpace($OutputPath)) {
        $OutputPath = "C:\temp"
    }

    # CPU sampling interval
    $SampleSeconds = 1

    if ($null -ne $Config.'cpu-sample-seconds') {
        $SampleSeconds = [int]$Config.'cpu-sample-seconds'
    }

    if ($SampleSeconds -lt 1) {
        $SampleSeconds = 1
    }

    if ($SampleSeconds -gt 30) {
        $SampleSeconds = 30
    }

    # Services
    $ServicesToCheck = @($Config.services)

    # Create output directory
    if (!(Test-Path -LiteralPath $OutputPath)) {

        New-Item -ItemType Directory `
            -Path $OutputPath `
            -Force | Out-Null
    }

}
catch {

    Write-Host "CONFIGURATION ERROR:" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red

    exit 1
}

# ================================================================
# 04. INITIALIZE
# ================================================================

$CurrentDate = Get-Date -Format "yyyy/MM/dd"
$CurrentTime = Get-Date -Format "HH:mm:ss"

$CollectionErrors = @()

$ServiceReport = @()
$ProcessReport = @()
$StorageReport = @()

$CPUReport = $null
$MemoryReport = $null

$OS = $null
$AllServices = @()

# ================================================================
# 05. HEADER
# ================================================================

Clear-Host

Write-Host ""
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "                    SERVER MONITOR                          " -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan

Write-Host "Server       : $ServerName"
Write-Host "Date         : $CurrentDate"
Write-Host "Time         : $CurrentTime"
Write-Host "Computer     : LOCAL"
Write-Host "CPU Sampling : $SampleSeconds second(s)"

Write-Host "============================================================" -ForegroundColor Cyan

# ================================================================
# 06. OPERATING SYSTEM
# ================================================================

Write-Host ""
Write-Host "Collecting operating system information..." -ForegroundColor Yellow

try {

    $OS = Get-CimInstance `
        -ClassName Win32_OperatingSystem `
        -ErrorAction Stop

    $OSInfo = [ordered]@{

        "caption"         = $OS.Caption
        "version"         = $OS.Version
        "build-number"    = $OS.BuildNumber
        "architecture"    = $OS.OSArchitecture
        "last-boot"       = if ($OS.LastBootUpTime) {
            ([datetime]$OS.LastBootUpTime).ToString("yyyy-MM-dd HH:mm:ss")
        }
        else {
            $null
        }
        "uptime-hours"    = [math]::Round(
            ((Get-Date) - [datetime]$OS.LastBootUpTime).TotalHours, 2
        )
    }

}
catch {

    $OSInfo = $null

    $CollectionErrors += "Operating system: $($_.Exception.Message)"
}

# ================================================================
# 07. MEMORY
# ================================================================

Write-Host "Collecting memory information..." -ForegroundColor Yellow

try {

    if ($null -eq $OS) {
        throw "Operating system information unavailable"
    }

    $TotalMemory = [double]$OS.TotalVisibleMemorySize * 1KB

    $FreeMemory = [double]$OS.FreePhysicalMemory * 1KB

    $UsedMemory = $TotalMemory - $FreeMemory

    $MemoryUsage = 0

    if ($TotalMemory -gt 0) {

        $MemoryUsage = [math]::Round(
            ($UsedMemory / $TotalMemory) * 100, 2
        )
    }

    $MemoryReport = [ordered]@{

        "total-mb"      = Convert-ToMB $TotalMemory
        "free-mb"       = Convert-ToMB $FreeMemory
        "used-mb"       = Convert-ToMB $UsedMemory
        "usage-percent" = $MemoryUsage
        "status"        = Get-ResourceStatus $MemoryUsage

    }

}
catch {

    $MemoryReport = $null

    $CollectionErrors += "Memory: $($_.Exception.Message)"
}

# ================================================================
# 08. CPU INFORMATION
# ================================================================

Write-Host "Collecting CPU information..." -ForegroundColor Yellow

try {

    $CPU = @(
        Get-CimInstance `
            -ClassName Win32_Processor `
            -ErrorAction Stop
    )

    $CPUUsage = (
        $CPU |
            Measure-Object -Property LoadPercentage -Average
    ).Average

    if ($null -eq $CPUUsage) {
        $CPUUsage = 0
    }

    $CPUUsage = [math]::Round([double]$CPUUsage, 2)

    $LogicalProcessors = (
        $CPU |
            Measure-Object -Property NumberOfLogicalProcessors -Sum
    ).Sum

    $CPUReport = [ordered]@{

        "processor-name" = $CPU[0].Name
        "processor-count" = $CPU.Count
        "logical-processors" = [int]$LogicalProcessors
        "usage-percent" = $CPUUsage
        "status" = Get-ResourceStatus $CPUUsage

    }

}
catch {

    $CPUReport = $null

    $CollectionErrors += "CPU: $($_.Exception.Message)"
}

# ================================================================
# 09. PROCESS CPU BASELINE
# ================================================================

Write-Host "Sampling processes..." -ForegroundColor Yellow

$ProcessBefore = @{}

try {

    $BeforeProcesses = @(Get-Process -ErrorAction SilentlyContinue)

    foreach ($Process in $BeforeProcesses) {

        try {

            $ProcessBefore[[int]$Process.Id] = [double]$Process.CPU

        }
        catch {

            $ProcessBefore[[int]$Process.Id] = $null

        }
    }

}
catch {

    $CollectionErrors += "Process baseline: $($_.Exception.Message)"
}

# ================================================================
# 10. CPU SAMPLING
# ================================================================

$CPUWatch = [System.Diagnostics.Stopwatch]::StartNew()

Start-Sleep -Seconds $SampleSeconds

$CPUWatch.Stop()

$ElapsedSeconds = $CPUWatch.Elapsed.TotalSeconds

if ($ElapsedSeconds -le 0) {
    $ElapsedSeconds = $SampleSeconds
}

# ================================================================
# 11. GET PROCESSES
# ================================================================

$AfterProcesses = @(
    Get-Process -ErrorAction SilentlyContinue
)

$ProcessById = @{}

$LogicalProcessors = [Environment]::ProcessorCount

foreach ($Process in $AfterProcesses) {

    try {

        $ProcessId = [int]$Process.Id

        # --------------------------------------------------------
        # CPU
        # --------------------------------------------------------

        $ProcessCPU = $null

        if ($ProcessBefore.ContainsKey($ProcessId)) {

            $CPUStart = $ProcessBefore[$ProcessId]

            if ($null -ne $CPUStart -and $null -ne $Process.CPU) {

                $CPUUsedSeconds = [double]$Process.CPU - $CPUStart

                if ($CPUUsedSeconds -lt 0) {
                    $CPUUsedSeconds = 0
                }

                # Percentage of total machine CPU capacity
                $ProcessCPU = [math]::Round(
                    ($CPUUsedSeconds / $ElapsedSeconds) /
                    $LogicalProcessors * 100, 2
                )
            }
        }

        # --------------------------------------------------------
        # MEMORY
        # --------------------------------------------------------

        $WorkingSet = [double]$Process.WorkingSet64

        $PrivateMemory = [double]$Process.PrivateMemorySize64

        $ProcessMemoryPercent = $null

        if ($TotalMemory -gt 0) {

            $ProcessMemoryPercent = [math]::Round(
                ($WorkingSet / $TotalMemory) * 100, 2
            )
        }

        # --------------------------------------------------------
        # PATH
        # --------------------------------------------------------

        $ProcessPath = $null

        try {
            $ProcessPath = $Process.Path
        }
        catch {
            $ProcessPath = $null
        }

        # --------------------------------------------------------
        # THREADS
        # --------------------------------------------------------

        $ThreadCount = $null

        try {
            $ThreadCount = $Process.Threads.Count
        }
        catch {
            $ThreadCount = $null
        }

        # --------------------------------------------------------
        # HANDLES
        # --------------------------------------------------------

        $HandleCount = $null

        try {
            $HandleCount = $Process.HandleCount
        }
        catch {
            $HandleCount = $null
        }

        # --------------------------------------------------------
        # PROCESS OBJECT
        # --------------------------------------------------------

        $ProcessInfo = [ordered]@{

            "process-id"        = $ProcessId
            "process-name"      = $Process.ProcessName
            "process-path"      = $ProcessPath

            "cpu-percent"       = $ProcessCPU

            "memory-mb"         = Convert-ToMB $WorkingSet
            "memory-percent"    = $ProcessMemoryPercent

            "private-memory-mb" = Convert-ToMB $PrivateMemory

            "threads"           = $ThreadCount
            "handles"           = $HandleCount

        }

        $ProcessById[$ProcessId] = $ProcessInfo

    }
    catch {

        $CollectionErrors += "Process $($Process.Id): $($_.Exception.Message)"
    }
}

# ================================================================
# 12. SERVICES
# ================================================================

Write-Host "Collecting Windows services..." -ForegroundColor Yellow

try {

    $AllServices = @(
        Get-CimInstance `
            -ClassName Win32_Service `
            -ErrorAction Stop
    )

}
catch {

    $CollectionErrors += "Services: $($_.Exception.Message)"

    $AllServices = @()
}

# Map process IDs to service names
$ServicesByPid = @{}

foreach ($ServiceInfo in $AllServices) {

    $ServicePID = [int]$ServiceInfo.ProcessId

    if ($ServicePID -gt 0) {

        if (!$ServicesByPid.ContainsKey($ServicePID)) {

            $ServicesByPid[$ServicePID] = @()
        }

        $ServicesByPid[$ServicePID] += $ServiceInfo.Name
    }
}

# Build requested service report
foreach ($ServiceName in $ServicesToCheck) {

    if ([string]::IsNullOrWhiteSpace($ServiceName)) {
        continue
    }

    $ServiceInfo = $AllServices |
        Where-Object {
            $_.Name -eq $ServiceName
        } |
        Select-Object -First 1

    if ($ServiceInfo) {

        $Exists = $true
        $Status = $ServiceInfo.State
        $DisplayName = $ServiceInfo.DisplayName

        $ProcessId = [int]$ServiceInfo.ProcessId

        $StartMode = $ServiceInfo.StartMode

        $ServiceStartName = $ServiceInfo.StartName

        $ProcessName = $null
        $ProcessPath = $null

        $ProcessCPU = $null
        $MemoryMB = $null
        $MemoryPercent = $null
        $PrivateMemoryMB = $null

        $Threads = $null
        $Handles = $null

        if ($ProcessId -gt 0 -and $ProcessById.ContainsKey($ProcessId)) {

            $ProcessInfo = $ProcessById[$ProcessId]

            $ProcessName = $ProcessInfo["process-name"]
            $ProcessPath = $ProcessInfo["process-path"]

            $ProcessCPU = $ProcessInfo["cpu-percent"]

            $MemoryMB = $ProcessInfo["memory-mb"]
            $MemoryPercent = $ProcessInfo["memory-percent"]

            $PrivateMemoryMB = $ProcessInfo["private-memory-mb"]

            $Threads = $ProcessInfo["threads"]
            $Handles = $ProcessInfo["handles"]
        }

    }
    else {

        $Exists = $false
        $Status = "NotFound"
        $DisplayName = ""

        $ProcessId = 0
        $StartMode = $null
        $ServiceStartName = $null

        $ProcessName = $null
        $ProcessPath = $null

        $ProcessCPU = $null
        $MemoryMB = $null
        $MemoryPercent = $null
        $PrivateMemoryMB = $null

        $Threads = $null
        $Handles = $null
    }

    # ------------------------------------------------------------
    # SERVICE REPORT OBJECT
    # ------------------------------------------------------------

    $ServiceReport += [ordered]@{

        "name"              = $ServiceName
        "display-name"      = $DisplayName

        "exists"            = $Exists
        "status"            = $Status
        "active"            = ($Status -eq "Running")

        "start-mode"        = $StartMode
        "start-account"     = $ServiceStartName

        "process-id"        = $ProcessId
        "process-name"      = $ProcessName
        "process-path"      = $ProcessPath

        "cpu-percent"       = $ProcessCPU

        "memory-mb"         = $MemoryMB
        "memory-percent"    = $MemoryPercent

        "private-memory-mb" = $PrivateMemoryMB

        "threads"           = $Threads
        "handles"           = $Handles

    }
}

# ================================================================
# 13. UNIQUE PROCESS REPORT
# ================================================================

Write-Host "Building unique process report..." -ForegroundColor Yellow

foreach ($ProcessId in @($ProcessById.Keys | Sort-Object)) {

    $ProcessInfo = $ProcessById[[int]$ProcessId]

    $ServiceNames = @()

    if ($ServicesByPid.ContainsKey([int]$ProcessId)) {

        $ServiceNames = @($ServicesByPid[[int]$ProcessId])
    }

    $ProcessReport += [ordered]@{

        "process-id"        = $ProcessInfo["process-id"]
        "process-name"      = $ProcessInfo["process-name"]
        "process-path"      = $ProcessInfo["process-path"]

        "service-names"     = $ServiceNames

        "cpu-percent"       = $ProcessInfo["cpu-percent"]

        "memory-mb"         = $ProcessInfo["memory-mb"]
        "memory-percent"    = $ProcessInfo["memory-percent"]

        "private-memory-mb" = $ProcessInfo["private-memory-mb"]

        "threads"           = $ProcessInfo["threads"]
        "handles"           = $ProcessInfo["handles"]

    }
}

# ================================================================
# 14. STORAGE
# ================================================================

Write-Host "Collecting storage information..." -ForegroundColor Yellow

try {

    $Disks = @(
        Get-CimInstance `
            -ClassName Win32_LogicalDisk `
            -Filter "DriveType=3" `
            -ErrorAction Stop
    )

    foreach ($Disk in $Disks) {

        $Total = [double]$Disk.Size

        $Free = [double]$Disk.FreeSpace

        $Used = $Total - $Free

        $DiskUsage = 0

        if ($Total -gt 0) {

            $DiskUsage = [math]::Round(
                ($Used / $Total) * 100, 2
            )
        }

        $StorageReport += [ordered]@{

            "drive"         = $Disk.DeviceID
            "volume-name"   = $Disk.VolumeName
            "file-system"   = $Disk.FileSystem

            "total-mb"      = Convert-ToMB $Total
            "free-mb"       = Convert-ToMB $Free
            "used-mb"       = Convert-ToMB $Used

            "usage-percent" = $DiskUsage

            "status"        = Get-ResourceStatus $DiskUsage

        }
    }

}
catch {

    $CollectionErrors += "Storage: $($_.Exception.Message)"
}

# ================================================================
# 15. BUILD FINAL JSON REPORT
# ================================================================

$Report = [ordered]@{

    "server-name" = $ServerName

    "date" = $CurrentDate

    "time" = $CurrentTime

    "connection" = "Local"

    "operating-system" = $OSInfo

    "cpu" = $CPUReport

    "memory" = $MemoryReport

    "services" = $ServiceReport

    "processes" = $ProcessReport

    "storage" = $StorageReport

    "collection-errors" = @($CollectionErrors)

}

# ================================================================
# 16. SAVE JSON REPORT
# ================================================================

$OutputFile = Join-Path $OutputPath "i-$ServerName.json"

try {

    $JSON = ConvertTo-Json `
        -InputObject $Report `
        -Depth 10

    Set-Content `
        -LiteralPath $OutputFile `
        -Value $JSON `
        -Encoding UTF8

    Write-Host ""
    Write-Host "JSON report created successfully!" -ForegroundColor Green

}
catch {

    Write-Host "ERROR SAVING JSON:" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red

    exit 1
}

# ================================================================
# 17. CONSOLE REPORT - HEADER
# ================================================================

Write-Section "SERVER INFORMATION"

Write-Host "Server : $ServerName"

Write-Host "Date   : $CurrentDate"

Write-Host "Time   : $CurrentTime"

if ($OSInfo) {

    Write-Host "OS     : $($OSInfo.caption)"

    Write-Host "Version: $($OSInfo.version)"

    Write-Host "Uptime : $($OSInfo.'uptime-hours') hours"
}

# ================================================================
# 18. CONSOLE REPORT - CPU
# ================================================================

Write-Section "CPU STATUS"

if ($CPUReport) {

    Write-Host "Processor : $($CPUReport.'processor-name')"

    Write-Host "Logical CPUs: $($CPUReport.'logical-processors')"

    Write-Usage "CPU Usage" $CPUReport.'usage-percent'

    Write-Host "Status    : $($CPUReport.status)"
}

# ================================================================
# 19. CONSOLE REPORT - MEMORY
# ================================================================

Write-Section "MEMORY STATUS"

if ($MemoryReport) {

    Write-Host "Total : $($MemoryReport.'total-mb') MB"

    Write-Host "Used  : $($MemoryReport.'used-mb') MB"

    Write-Host "Free  : $($MemoryReport.'free-mb') MB"

    Write-Usage "Memory Usage" $MemoryReport.'usage-percent'

    Write-Host "Status: $($MemoryReport.status)"
}

# ================================================================
# 20. CONSOLE REPORT - SERVICES
# ================================================================

Write-Section "WINDOWS SERVICES"

foreach ($Service in $ServiceReport) {

    $Color = "Red"

    if ($Service.active) {
        $Color = "Green"
    }
    elseif ($Service.exists) {
        $Color = "Yellow"
    }

    Write-Host ""

    Write-Host ("SERVICE: {0}" -f $Service.name) -ForegroundColor Cyan

    Write-Host ("  Status    : {0}" -f $Service.status) -ForegroundColor $Color

    Write-Host ("  PID       : {0}" -f $Service.'process-id')

    Write-Host ("  Process   : {0}" -f $Service.'process-name')

    if ($null -ne $Service.'cpu-percent') {
        Write-Host ("  CPU       : {0}%" -f $Service.'cpu-percent')
    }

    if ($null -ne $Service.'memory-mb') {
        Write-Host ("  Memory    : {0} MB" -f $Service.'memory-mb')
        Write-Host ("  RAM       : {0}%" -f $Service.'memory-percent')
        Write-Host ("  Private   : {0} MB" -f $Service.'private-memory-mb')
    }

    Write-Host ("  Threads   : {0}" -f $Service.threads)

    Write-Host ("  Handles   : {0}" -f $Service.handles)

    Write-Host ("  Start Mode: {0}" -f $Service.'start-mode')
}

# ================================================================
# 21. CONSOLE REPORT - TOP PROCESSES
# ================================================================

Write-Section "TOP 10 PROCESSES BY MEMORY"

$TopProcesses = @(
    $ProcessReport |
        Sort-Object { $_["memory-mb"] } -Descending |
        Select-Object -First 10
)

Write-Host ("{0,-8} {1,-22} {2,12} {3,12}" -f `
    "PID", "PROCESS", "MEMORY MB", "CPU %") -ForegroundColor Cyan

foreach ($Process in $TopProcesses) {

    Write-Host ("{0,-8} {1,-22} {2,12} {3,12}" -f `
        $Process["process-id"],
        $Process["process-name"],
        $Process["memory-mb"],
        $Process["cpu-percent"])
}

# ================================================================
# 22. CONSOLE REPORT - STORAGE
# ================================================================

Write-Section "STORAGE STATUS"

foreach ($Disk in $StorageReport) {

    Write-Host ""

    Write-Host "Drive : $($Disk.drive)" -ForegroundColor Yellow

    Write-Host "Volume: $($Disk.'volume-name')"

    Write-Host "Total : $($Disk.'total-mb') MB"

    Write-Host "Used  : $($Disk.'used-mb') MB"

    Write-Host "Free  : $($Disk.'free-mb') MB"

    Write-Usage "Disk Usage" $Disk.'usage-percent'

    Write-Host "Status: $($Disk.status)"
}

# ================================================================
# 23. COLLECTION ERRORS
# ================================================================

Write-Section "COLLECTION ERRORS"

if ($CollectionErrors.Count -eq 0) {

    Write-Host "No collection errors." -ForegroundColor Green

}
else {

    foreach ($ErrorItem in $CollectionErrors) {

        Write-Host $ErrorItem -ForegroundColor Red

    }
}

# ================================================================
# 24. FINISH
# ================================================================

Write-Host ""

Write-Host "============================================================" -ForegroundColor Cyan

Write-Host "                  MONITORING COMPLETED                      " -ForegroundColor Green

Write-Host "============================================================" -ForegroundColor Cyan

Write-Host ""

Write-Host "Server       : $ServerName"

Write-Host "Services     : $($ServiceReport.Count)"

Write-Host "Processes    : $($ProcessReport.Count)"

Write-Host "Storage      : $($StorageReport.Count) drives"

Write-Host "Errors       : $($CollectionErrors.Count)"

Write-Host ""

Write-Host "OUTPUT FILE:" -ForegroundColor Green

Write-Host $OutputFile -ForegroundColor Yellow

Write-Host ""

# ================================================================
# END
# ================================================================
