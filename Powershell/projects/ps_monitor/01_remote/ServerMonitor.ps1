
# ============================================================
# SERVER MONITOR
# PowerShell 5.1+
#
# Input:
#   info.json
#
# Output:
#   i-SERVERNAME.json
#
# Collects:
#   1. Server information
#   2. Date and time
#   3. Windows services
#   4. CPU status
#   5. RAM status
#   6. Storage information
# ============================================================

$ErrorActionPreference = "Stop"

# ============================================================
# CONFIGURATION
# ============================================================

$ScriptPath = Split-Path -Parent $MyInvocation.MyCommand.Path

$InputFile = Join-Path $ScriptPath "info.json"

# ============================================================
# FUNCTIONS
# ============================================================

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
    Write-Host "==================================================" -ForegroundColor Cyan
    Write-Host " $Title" -ForegroundColor Cyan
    Write-Host "==================================================" -ForegroundColor Cyan
}

# ============================================================
# READ JSON CONFIGURATION
# ============================================================

if (!(Test-Path $InputFile)) {

    Write-Host "ERROR: info.json not found!" -ForegroundColor Red
    exit 1
}

try {

    $Config = Get-Content $InputFile -Raw | ConvertFrom-Json

    $ServerName = $Config.'server-name'

    if ([string]::IsNullOrWhiteSpace($ServerName)) {
        throw "server-name is missing from info.json"
    }

    $ServicesToCheck = @($Config.services)

}
catch {

    Write-Host "Configuration error:" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red

    exit 1
}

# ============================================================
# DATE AND TIME
# ============================================================

$CurrentDate = Get-Date -Format "yyyy/MM/dd"
$CurrentTime = Get-Date -Format "HH:mm:ss"

# ============================================================
# HEADER
# ============================================================

Clear-Host

Write-Host ""
Write-Host "==================================================" -ForegroundColor Cyan
Write-Host "              SERVER MONITOR REPORT               " -ForegroundColor Cyan
Write-Host "==================================================" -ForegroundColor Cyan

Write-Host (" Server : {0}" -f $ServerName) -ForegroundColor White
Write-Host (" Date   : {0}" -f $CurrentDate) -ForegroundColor White
Write-Host (" Time   : {0}" -f $CurrentTime) -ForegroundColor White

Write-Host "==================================================" -ForegroundColor Cyan

# ============================================================
# INITIALIZE VARIABLES
# ============================================================

$ConnectionOK = $false
$ErrorMessage = $null

$ServiceReport = @()
$CPUReport = $null
$MemoryReport = $null
$StorageReport = @()

# ============================================================
# CONNECT TO REMOTE SERVER
# ============================================================

try {

    Write-Host ""
    Write-Host "Connecting to server $ServerName ..." -ForegroundColor Yellow

    # --------------------------------------------------------
    # CPU
    # --------------------------------------------------------

    $CPU = @(
        Get-CimInstance `
            -ClassName Win32_Processor `
            -ComputerName $ServerName
    )

    # --------------------------------------------------------
    # OPERATING SYSTEM / MEMORY
    # --------------------------------------------------------

    $OS = Get-CimInstance `
        -ClassName Win32_OperatingSystem `
        -ComputerName $ServerName

    # --------------------------------------------------------
    # STORAGE
    # --------------------------------------------------------

    $Disks = @(
        Get-CimInstance `
            -ClassName Win32_LogicalDisk `
            -ComputerName $ServerName `
            -Filter "DriveType=3"
    )

    # --------------------------------------------------------
    # SERVICES
    # --------------------------------------------------------

    $RemoteServices = @(
        Get-CimInstance `
            -ClassName Win32_Service `
            -ComputerName $ServerName
    )

    $ConnectionOK = $true

    Write-Host "Connected successfully!" -ForegroundColor Green

}
catch {

    $ErrorMessage = $_.Exception.Message

    Write-Host "Connection failed!" -ForegroundColor Red
    Write-Host $ErrorMessage -ForegroundColor Red

}

# ============================================================
# COLLECT SERVER INFORMATION
# ============================================================

if ($ConnectionOK) {

    # ========================================================
    # SERVICES
    # ========================================================

    foreach ($ServiceName in $ServicesToCheck) {

        if ([string]::IsNullOrWhiteSpace($ServiceName)) {
            continue
        }

        $Service = $RemoteServices |
            Where-Object {
                $_.Name -eq $ServiceName
            } |
            Select-Object -First 1

        if ($Service) {

            $Status = $Service.State
            $Exists = $true
            $DisplayName = $Service.DisplayName

        }
        else {

            $Status = "NotFound"
            $Exists = $false
            $DisplayName = ""

        }

        $ServiceReport += [ordered]@{

            "name"         = $ServiceName
            "display-name" = $DisplayName
            "exists"       = $Exists
            "status"       = $Status
            "active"       = ($Status -eq "Running")

        }

    }

    # ========================================================
    # CPU
    # ========================================================

    $CPUUsage = ($CPU |
        Measure-Object -Property LoadPercentage -Average).Average

    if ($null -eq $CPUUsage) {
        $CPUUsage = 0
    }

    $CPUUsage = [math]::Round([double]$CPUUsage, 2)

    $CPUStatus = "Normal"

    if ($CPUUsage -ge 90) {
        $CPUStatus = "Critical"
    }
    elseif ($CPUUsage -ge 70) {
        $CPUStatus = "Warning"
    }

    $CPUReport = [ordered]@{

        "processor-name" = $CPU[0].Name
        "processors"     = $CPU.Count
        "usage-percent"  = $CPUUsage
        "status"         = $CPUStatus

    }

    # ========================================================
    # MEMORY
    # ========================================================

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

    }

    # ========================================================
    # STORAGE
    # ========================================================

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
            "total-mb"      = Convert-ToMB $Total
            "free-mb"       = Convert-ToMB $Free
            "used-mb"       = Convert-ToMB $Used
            "usage-percent" = $DiskUsage

        }

    }

}

# ============================================================
# BUILD FINAL JSON REPORT
# PROPERTY ORDER IS INTENTIONAL
# ============================================================

$Report = [ordered]@{

    "server-name" = $ServerName

    "date"        = $CurrentDate

    "time"        = $CurrentTime

    "connection"  = if ($ConnectionOK) {
        "Connected"
    }
    else {
        "Failed"
    }

    "error"       = $ErrorMessage

    "services"    = $ServiceReport

    "cpu"         = $CPUReport

    "memory"      = $MemoryReport

    "storage"     = $StorageReport

}

# ============================================================
# SAVE JSON FILE
# ============================================================

$OutputFile = Join-Path $ScriptPath "i-$ServerName.json"

try {

    $JSON = ConvertTo-Json -InputObject $Report -Depth 10

    Set-Content `
        -Path $OutputFile `
        -Value $JSON `
        -Encoding UTF8

}
catch {

    Write-Host "ERROR saving JSON report!" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red

    exit 1

}

# ============================================================
# CONSOLE REPORT
# ============================================================

Write-Section "SERVER STATUS"

if ($ConnectionOK) {

    Write-Host "Connection : CONNECTED" -ForegroundColor Green

}
else {

    Write-Host "Connection : FAILED" -ForegroundColor Red

}

# ============================================================
# SERVICES REPORT
# ============================================================

Write-Section "WINDOWS SERVICES"

if ($ConnectionOK) {

    foreach ($Service in $ServiceReport) {

        $Color = "Red"

        if ($Service.active) {
            $Color = "Green"
        }
        elseif ($Service.exists) {
            $Color = "Yellow"
        }

        $ServiceText = "{0,-25} {1,-12}" -f `
            $Service.name, $Service.status

        Write-Host $ServiceText -ForegroundColor $Color

    }

}
else {

    Write-Host "Services unavailable" -ForegroundColor Red

}

# ============================================================
# CPU REPORT
# ============================================================

Write-Section "CPU STATUS"

if ($ConnectionOK) {

    Write-Host "Processor : $($CPUReport.'processor-name')"

    Write-Host "CPUs      : $($CPUReport.processors)"

    Write-Host "Usage     : $($CPUReport.'usage-percent')%"

    $CPUColor = "Green"

    if ($CPUReport.status -eq "Warning") {
        $CPUColor = "Yellow"
    }
    elseif ($CPUReport.status -eq "Critical") {
        $CPUColor = "Red"
    }

    Write-Host "Status    : $($CPUReport.status)" -ForegroundColor $CPUColor

}
else {

    Write-Host "CPU unavailable" -ForegroundColor Red

}

# ============================================================
# MEMORY REPORT
# ============================================================

Write-Section "MEMORY / RAM"

if ($ConnectionOK) {

    Write-Host "Total : $($MemoryReport.'total-mb') MB"

    Write-Host "Used  : $($MemoryReport.'used-mb') MB"

    Write-Host "Free  : $($MemoryReport.'free-mb') MB"

    Write-Host "Usage : $($MemoryReport.'usage-percent')%"

}
else {

    Write-Host "Memory unavailable" -ForegroundColor Red

}

# ============================================================
# STORAGE REPORT
# ============================================================

Write-Section "STORAGE"

if ($ConnectionOK) {

    foreach ($Disk in $StorageReport) {

        Write-Host ""

        Write-Host "Drive : $($Disk.drive)" -ForegroundColor Yellow

        Write-Host "Volume: $($Disk.'volume-name')"

        Write-Host "Total : $($Disk.'total-mb') MB"

        Write-Host "Used  : $($Disk.'used-mb') MB"

        Write-Host "Free  : $($Disk.'free-mb') MB"

        $DiskColor = "Green"

        if ($Disk.'usage-percent' -ge 90) {
            $DiskColor = "Red"
        }
        elseif ($Disk.'usage-percent' -ge 75) {
            $DiskColor = "Yellow"
        }

        Write-Host "Usage : $($Disk.'usage-percent')%" `
            -ForegroundColor $DiskColor

    }

}
else {

    Write-Host "Storage unavailable" -ForegroundColor Red

}

# ============================================================
# FINISH
# ============================================================

Write-Host ""

Write-Host "==================================================" -ForegroundColor Cyan

Write-Host "             MONITORING COMPLETED                 " -ForegroundColor Cyan

Write-Host "==================================================" -ForegroundColor Cyan

Write-Host ""

Write-Host "Report saved:" -ForegroundColor Green

Write-Host $OutputFile -ForegroundColor Yellow

Write-Host ""
