
# ============================================================
# LOCAL SERVER MONITOR
# PowerShell 5.1+
#
# No remote connection
# No WinRM
# No remote CIM
#
# Output: i-SERVERNAME.json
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
    param([double]$Value)

    return [math]::Round($Value / 1MB, 2)
}

function Write-Section {
    param([string]$Title)

    Write-Host ""
    Write-Host "==================================================" -ForegroundColor Cyan
    Write-Host " $Title" -ForegroundColor Cyan
    Write-Host "==================================================" -ForegroundColor Cyan
}

# ============================================================
# READ CONFIGURATION
# ============================================================

# if (!(Test-Path $InputFile)) {
#     Write-Host "ERROR: info.json not found!" -ForegroundColor Red
#     exit 1
# }

# try {
#     $Config = Get-Content $InputFile -Raw | ConvertFrom-Json

#     $ConfiguredName = $Config.'server-name'

#     if ([string]::IsNullOrWhiteSpace($ConfiguredName)) {
#         throw "server-name is missing"
#     }

#     $ServicesToCheck = @($Config.services)
# }
# catch {
#     Write-Host "Configuration error: $($_.Exception.Message)" -ForegroundColor Red
#     exit 1
# }

# ============================================================
# READ CONFIGURATION
# ============================================================
try {
    $Config = Get-Content $InputFile -Raw | ConvertFrom-Json

    $ConfiguredName = $Config.'server-name'

    if ([string]::IsNullOrWhiteSpace($ConfiguredName)) {
        throw "server-name is missing from info.json"
    }

    $ServicesToCheck = @($Config.services)

    # Output directory - default C:\temp
    $OutputPath = $Config.'output-path'

    if ([string]::IsNullOrWhiteSpace($OutputPath)) {
        $OutputPath = "C:\temp"
    }

    # Create output directory if it does not exist
    if (!(Test-Path -LiteralPath $OutputPath)) {
        New-Item -ItemType Directory -Path $OutputPath -Force | Out-Null
    }
}
catch {
    Write-Host "Configuration error: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}


# Always use the actual local computer name
$ServerName = $env:COMPUTERNAME

# ============================================================
# DATE AND TIME
# ============================================================

$CurrentDate = Get-Date -Format "yyyy/MM/dd"
$CurrentTime = Get-Date -Format "HH:mm:ss"

Clear-Host

Write-Host ""
Write-Host "==================================================" -ForegroundColor Cyan
Write-Host "              LOCAL SERVER MONITOR                " -ForegroundColor Cyan
Write-Host "==================================================" -ForegroundColor Cyan

Write-Host "Server : $ServerName"
Write-Host "Date   : $CurrentDate"
Write-Host "Time   : $CurrentTime"

# ============================================================
# INITIALIZE
# ============================================================

$ConnectionOK = $true
$ErrorMessage = $null

$ServiceReport = @()
$CPUReport = $null
$MemoryReport = $null
$StorageReport = @()

# ============================================================
# SERVICES
# ============================================================

foreach ($ServiceName in $ServicesToCheck) {

    if ([string]::IsNullOrWhiteSpace($ServiceName)) {
        continue
    }

    try {
        $Service = Get-Service -Name $ServiceName -ErrorAction Stop

        $Status = $Service.Status.ToString()
        $Exists = $true
        $DisplayName = $Service.DisplayName
    }
    catch {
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

# ============================================================
# CPU
# ============================================================

try {

    $CPU = @(
        Get-CimInstance -ClassName Win32_Processor
    )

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
}
catch {
    $CPUReport = [ordered]@{
        "error" = $_.Exception.Message
    }
}

# ============================================================
# MEMORY
# ============================================================

try {

    $OS = Get-CimInstance -ClassName Win32_OperatingSystem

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
}
catch {
    $MemoryReport = [ordered]@{
        "error" = $_.Exception.Message
    }
}

# ============================================================
# STORAGE
# ============================================================

try {

    $Disks = @(
        Get-CimInstance `
            -ClassName Win32_LogicalDisk `
            -Filter "DriveType=3"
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
            "total-mb"      = Convert-ToMB $Total
            "free-mb"       = Convert-ToMB $Free
            "used-mb"       = Convert-ToMB $Used
            "usage-percent" = $DiskUsage
        }
    }
}
catch {
    $StorageReport = @(
        [ordered]@{
            "error" = $_.Exception.Message
        }
    )
}

# ============================================================
# BUILD JSON REPORT
# ============================================================

$Report = [ordered]@{
    "server-name" = $ServerName
    "date"        = $CurrentDate
    "time"        = $CurrentTime
    "connection"  = "Local"
    "error"       = $ErrorMessage
    "services"    = $ServiceReport
    "cpu"         = $CPUReport
    "memory"      = $MemoryReport
    "storage"     = $StorageReport
}

# ============================================================
# SAVE JSON
# ============================================================

# $OutputFile = Join-Path $ScriptPath "i-$ServerName.json"
$OutputFile = Join-Path $OutputPath "i-$ServerName.json"


try {

    $JSON = ConvertTo-Json -InputObject $Report -Depth 10

    Set-Content -Path $OutputFile -Value $JSON -Encoding UTF8

}
catch {

    Write-Host "ERROR saving report: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

# ============================================================
# CONSOLE REPORT
# ============================================================

Write-Section "WINDOWS SERVICES"

foreach ($Service in $ServiceReport) {

    $Color = "Red"

    if ($Service.active) {
        $Color = "Green"
    }
    elseif ($Service.exists) {
        $Color = "Yellow"
    }

    Write-Host ("{0,-25} {1,-12}" -f `
        $Service.name, $Service.status) -ForegroundColor $Color
}

Write-Section "CPU"

if ($CPUReport.Contains("usage-percent")) {
    Write-Host "Processor : $($CPUReport.'processor-name')"
    Write-Host "Processors: $($CPUReport.processors)"
    Write-Host "Usage     : $($CPUReport.'usage-percent')%"
    Write-Host "Status    : $($CPUReport.status)"
}
else {
    Write-Host $CPUReport.error -ForegroundColor Red
}

Write-Section "MEMORY"

if ($MemoryReport.Contains("total-mb")) {
    Write-Host "Total : $($MemoryReport.'total-mb') MB"
    Write-Host "Used  : $($MemoryReport.'used-mb') MB"
    Write-Host "Free  : $($MemoryReport.'free-mb') MB"
    Write-Host "Usage : $($MemoryReport.'usage-percent')%"
}
else {
    Write-Host $MemoryReport.error -ForegroundColor Red
}

Write-Section "STORAGE"

foreach ($Disk in $StorageReport) {

    if ($Disk.Contains("drive")) {

        Write-Host ""
        Write-Host "Drive : $($Disk.drive)" -ForegroundColor Yellow
        Write-Host "Total : $($Disk.'total-mb') MB"
        Write-Host "Used  : $($Disk.'used-mb') MB"
        Write-Host "Free  : $($Disk.'free-mb') MB"
        Write-Host "Usage : $($Disk.'usage-percent')%"
    }
    else {
        Write-Host $Disk.error -ForegroundColor Red
    }
}

Write-Host ""
Write-Host "==================================================" -ForegroundColor Cyan
Write-Host "              MONITORING COMPLETED                " -ForegroundColor Green
Write-Host "==================================================" -ForegroundColor Cyan

Write-Host ""
Write-Host "JSON report:" -ForegroundColor Green
Write-Host $OutputFile -ForegroundColor Yellow
Write-Host ""
