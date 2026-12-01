#requires -Version 5.1
<#
    ServerMonitor.ps1

    Reads info.json from the same folder as this script and creates:
        <output-path>\i-<COMPUTERNAME>.json

    This script monitors the LOCAL Windows computer only.
    Service entries in info.json are exact service/display names.
#>

$ErrorActionPreference = "Stop"

# ---------------------------- Configuration ----------------------------

$ScriptDirectory = Split-Path -Parent $MyInvocation.MyCommand.Path
$ConfigPath = Join-Path $ScriptDirectory "info.json"

if (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
    throw "Configuration file not found: $ConfigPath"
}

try {
    $Config = Get-Content -LiteralPath $ConfigPath -Raw -ErrorAction Stop |
        ConvertFrom-Json -ErrorAction Stop
}
catch {
    throw "Could not read or parse info.json. $($_.Exception.Message)"
}

if (-not $Config.services) {
    throw "The 'services' property is missing or empty in info.json."
}

$ServerName = $env:COMPUTERNAME

$OutputPath = [string]$Config.'output-path'
if ([string]::IsNullOrWhiteSpace($OutputPath)) {
    $OutputPath = "C:\temp"
}

$CpuSampleSeconds = 1
if ($null -ne $Config.'cpu-sample-seconds') {
    try {
        $CpuSampleSeconds = [int]$Config.'cpu-sample-seconds'
    }
    catch {
        $CpuSampleSeconds = 1
    }
}
if ($CpuSampleSeconds -lt 1)  { $CpuSampleSeconds = 1 }
if ($CpuSampleSeconds -gt 30) { $CpuSampleSeconds = 30 }

if (-not (Test-Path -LiteralPath $OutputPath -PathType Container)) {
    New-Item -Path $OutputPath -ItemType Directory -Force | Out-Null
}

$OutputFile = Join-Path $OutputPath "i-$ServerName.json"

# ---------------------------- Helper functions ----------------------------

function Convert-ToMB {
    param([AllowNull()][double]$Bytes)

    if ($null -eq $Bytes) {
        return $null
    }

    return [math]::Round(($Bytes / 1MB), 2)
}

function Add-CollectionError {
    param(
        [string]$Section,
        [string]$Message
    )

    $script:CollectionErrors.Add([PSCustomObject]@{
        section = $Section
        message = $Message
    }) | Out-Null
}

# ---------------------------- Initialize report ----------------------------

$CollectionErrors = New-Object System.Collections.Generic.List[object]
$TotalMemoryBytes = 0.0
$LogicalProcessorCount = [Environment]::ProcessorCount

$Report = [ordered]@{
    "server-name" = $ServerName
    "date" = (Get-Date -Format "yyyy/MM/dd")
    "time" = (Get-Date -Format "HH:mm:ss")
    "connection" = "Local computer only"
    "operating-system" = $null
    "cpu" = $null
    "memory" = $null
    "services" = @()
    "storage" = @()
    "collection-errors" = @()
}

Write-Host ""
Write-Host "==============================================" -ForegroundColor Cyan
Write-Host "             SERVER MONITOR" -ForegroundColor Cyan
Write-Host "==============================================" -ForegroundColor Cyan
Write-Host "Computer : $ServerName"
Write-Host "Config   : $ConfigPath"
Write-Host "Output   : $OutputFile"
Write-Host ""

# ---------------------------- Operating system ----------------------------

$OS = $null
try {
    $OS = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop

    $LastBoot = $null
    $UptimeHours = $null
    if ($OS.LastBootUpTime) {
        $LastBoot = [datetime]$OS.LastBootUpTime
        $UptimeHours = [math]::Round(((Get-Date) - $LastBoot).TotalHours, 2)
    }

    $Report["operating-system"] = [ordered]@{
        caption = $OS.Caption
        version = $OS.Version
        "build-number" = $OS.BuildNumber
        architecture = $OS.OSArchitecture
        "last-boot-time" = if ($LastBoot) { $LastBoot.ToString("yyyy-MM-dd HH:mm:ss") } else { $null }
        "uptime-hours" = $UptimeHours
    }
}
catch {
    Add-CollectionError -Section "operating-system" -Message $_.Exception.Message
}



# # ---------------------------- CPU ----------------------------

# try {
#     $CpuLoad = $null

#     $PerfCpu = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction SilentlyContinue |
#         Select-Object -First 1
#     if ($PerfCpu -and $null -ne $PerfCpu.PercentProcessorTime) {
#         $RawCpu = [double]$PerfCpu.PercentProcessorTime
#         $ClampedCpu = [math]::Max([double]0, [math]::Min([double]100, $RawCpu))
#         $CpuLoad = [math]::Round($ClampedCpu, 2)
#     }

#     if ($null -eq $CpuLoad) {
#         $Processors = @(Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop)
#         $CpuLoads = @(
#             $Processors |
#             Where-Object { $null -ne $_.LoadPercentage } |
#             ForEach-Object { [double]$_.LoadPercentage }
#         )

#         if ($CpuLoads.Count -gt 0) {
#             $AvgCpu = [double](($CpuLoads | Measure-Object -Average).Average)
#             $ClampedAvgCpu = [math]::Max([double]0, [math]::Min([double]100, $AvgCpu))
#             $CpuLoad = [math]::Round($ClampedAvgCpu, 2)
#         }
#     }

#     if ($null -ne $CpuLoad) {
#         $Report["cpu"] = [ordered]@{
#             "total-mb"     = $null
#             "used-mb"      = $null
#             "free-mb"      = $null
#             "used-percent" = $CpuLoad
#         }
#     }
#     else {
#         Add-CollectionError -Section "cpu" -Message "Unable to retrieve current CPU usage percentage."
#     }
# }
# catch {
#     Add-CollectionError -Section "cpu" -Message $_.Exception.Message
# }

# ---------------------------- CPU ----------------------------

try {
    $CpuLoad = $null

    $PerfCpu = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($PerfCpu -and $null -ne $PerfCpu.PercentProcessorTime) {
        $RawCpu = [double]$PerfCpu.PercentProcessorTime
        $ClampedCpu = [math]::Max([double]0, [math]::Min([double]100, $RawCpu))
        $CpuLoad = [math]::Round($ClampedCpu, 2)
    }

    if ($null -eq $CpuLoad) {
        $Processors = @(Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop)
        $CpuLoads = @(
            $Processors |
            Where-Object { $null -ne $_.LoadPercentage } |
            ForEach-Object { [double]$_.LoadPercentage }
        )

        if ($CpuLoads.Count -gt 0) {
            $AvgCpu = [double](($CpuLoads | Measure-Object -Average).Average)
            $ClampedAvgCpu = [math]::Max([double]0, [math]::Min([double]100, $AvgCpu))
            $CpuLoad = [math]::Round($ClampedAvgCpu, 2)
        }
    }

    if ($null -ne $CpuLoad) {
        $Report["cpu"] = [ordered]@{
            "used-percent" = $CpuLoad
        }
    }
    else {
        Add-CollectionError -Section "cpu" -Message "Unable to retrieve current CPU usage percentage."
    }
}
catch {
    Add-CollectionError -Section "cpu" -Message $_.Exception.Message
}

# ---------------------------- Storage ----------------------------

try {
    $Disks = @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DriveType=3" -ErrorAction Stop)

    $StorageResults = foreach ($Disk in $Disks) {
        $TotalBytes = [double]$Disk.Size
        $FreeBytes  = [double]$Disk.FreeSpace
        $UsedBytes  = [math]::Max([double]0, ($TotalBytes - $FreeBytes))

        $UsedPercent = $null
        if ($TotalBytes -gt 0) {
            $UsedPercent = [math]::Round(($UsedBytes / $TotalBytes) * 100, 2)
        }

        [PSCustomObject]@{
            "total-mb"     = Convert-ToMB ([double]$TotalBytes)
            "used-mb"      = Convert-ToMB ([double]$UsedBytes)
            "free-mb"      = Convert-ToMB ([double]$FreeBytes)
            "used-percent" = $UsedPercent
        }
    }

    $Report["storage"] = @($StorageResults)
}
catch {
    Add-CollectionError -Section "storage" -Message $_.Exception.Message
}


# ---------------------------- Memory ----------------------------

try {
    $TotalMemoryBytes = $null
    $FreeMemoryBytes  = $null

    $ComputerSystem = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
    if ($ComputerSystem -and $null -ne $ComputerSystem.TotalPhysicalMemory -and [double]$ComputerSystem.TotalPhysicalMemory -gt 0) {
        $TotalMemoryBytes = [double]$ComputerSystem.TotalPhysicalMemory
    }

    $PerfMemory = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Memory -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($PerfMemory -and $null -ne $PerfMemory.AvailableMBytes) {
        # AvailableMBytes is already in MB; convert to bytes so Convert-ToMB outputs exact MB
        $FreeMemoryBytes = [double]$PerfMemory.AvailableMBytes * 1MB
    }

    if ($null -eq $TotalMemoryBytes -or $null -eq $FreeMemoryBytes) {
        if (-not $OS) {
            $OS = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
        }
        if ($OS) {
            if ($null -eq $TotalMemoryBytes -and $null -ne $OS.TotalVisibleMemorySize) {
                $TotalMemoryBytes = [double]$OS.TotalVisibleMemorySize * 1KB
            }
            if ($null -eq $FreeMemoryBytes -and $null -ne $OS.FreePhysicalMemory) {
                $FreeMemoryBytes = [double]$OS.FreePhysicalMemory * 1KB
            }
        }
    }

    if ($null -eq $TotalMemoryBytes -or $TotalMemoryBytes -le 0) {
        $GcInfo = [System.GC]::GetGCMemoryInfo()
        if ($GcInfo -and $GcInfo.TotalAvailableMemoryBytes -gt 0) {
            $TotalMemoryBytes = [double]$GcInfo.TotalAvailableMemoryBytes
        }
    }

    if ($null -ne $TotalMemoryBytes -and $TotalMemoryBytes -gt 0 -and $null -ne $FreeMemoryBytes) {
        $FreeMemoryBytes = [math]::Max([double]0, [math]::Min([double]$FreeMemoryBytes, [double]$TotalMemoryBytes))
        $UsedMemoryBytes = [math]::Max([double]0, ([double]$TotalMemoryBytes - [double]$FreeMemoryBytes))
        $MemoryPercent   = [math]::Round(([double]$UsedMemoryBytes / [double]$TotalMemoryBytes) * 100, 2)

        $Report["memory"] = [ordered]@{
            "total-mb"     = Convert-ToMB (([double]$TotalMemoryBytes)  / 1000)
            "used-mb"      = Convert-ToMB (([double]$UsedMemoryBytes) / 1000)
            "free-mb"      = Convert-ToMB (([double]$FreeMemoryBytes) / 1000)
            "used-percent" = $MemoryPercent 
        }
    }
    else {
        Add-CollectionError -Section "memory" -Message "Unable to retrieve total or available physical memory."
    }
}
catch {
    Add-CollectionError -Section "memory" -Message $_.Exception.Message
}

# ---------------------------- Process sampling (for matched services) ----------------------------

$ProcessBefore = @{}
try {
    foreach ($Process in @(Get-Process -ErrorAction SilentlyContinue)) {
        try {
            if ($null -ne $Process.CPU) {
                $ProcessBefore[[int]$Process.Id] = [double]$Process.CPU
            }
        }
        catch {}
    }

    Start-Sleep -Seconds $CpuSampleSeconds
}
catch {
    Add-CollectionError -Section "process-sampling" -Message $_.Exception.Message
}

$ProcessById = @{}
try {
    foreach ($Process in @(Get-Process -ErrorAction SilentlyContinue)) {
        $ProcessId = [int]$Process.Id
        $CpuPercent = $null

        try {
            if (($null -ne $Process.CPU) -and $ProcessBefore.ContainsKey($ProcessId)) {
                $CpuDelta = [math]::Max(0, ([double]$Process.CPU - $ProcessBefore[$ProcessId]))
                if ($CpuSampleSeconds -gt 0 -and $LogicalProcessorCount -gt 0) {
                    $CpuPercent = [math]::Round(
                        (($CpuDelta / $CpuSampleSeconds) / $LogicalProcessorCount) * 100,
                        2
                    )
                }
            }
        }
        catch {
            $CpuPercent = $null
        }

        $WorkingSet = $null
        $PrivateMemory = $null
        $ThreadCount = $null
        $HandleCount = $null
        $ProcessPath = $null

        try { $WorkingSet = [double]$Process.WorkingSet64 } catch {}
        try { $PrivateMemory = [double]$Process.PrivateMemorySize64 } catch {}
        try { $ThreadCount = $Process.Threads.Count } catch {}
        try { $HandleCount = $Process.HandleCount } catch {}
        try { $ProcessPath = $Process.Path } catch {}

        $MemoryPercent = $null
        if ($TotalMemoryBytes -gt 0 -and $null -ne $WorkingSet) {
            $MemoryPercent = [math]::Round(($WorkingSet / $TotalMemoryBytes) * 100, 4)
        }

        $ProcessById[$ProcessId] = [ordered]@{
            "process-id" = $ProcessId
            "process-name" = $Process.ProcessName
            "process-path" = $ProcessPath
            "cpu-percent" = $CpuPercent
            "memory-mb" = if ($null -ne $WorkingSet) { Convert-ToMB $WorkingSet } else { $null }
            "memory-percent" = $MemoryPercent
            "private-memory-mb" = if ($null -ne $PrivateMemory) { Convert-ToMB $PrivateMemory } else { $null }
            "threads" = $ThreadCount
            "handles" = $HandleCount
        }
    }
}
catch {
    Add-CollectionError -Section "processes" -Message $_.Exception.Message
}

# ---------------------------- Windows services ----------------------------

$AllServices = @()
try {
    $AllServices = @(Get-CimInstance -ClassName Win32_Service -ErrorAction Stop)
}
catch {
    Add-CollectionError -Section "services" -Message $_.Exception.Message
}

$ServiceResults = New-Object System.Collections.Generic.List[object]
$SearchTerms = @($Config.services | ForEach-Object { ([string]$_).Trim() } |
    Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

foreach ($SearchWord in $SearchTerms) {
    $Matches = @(
        $AllServices | Where-Object {
            $_.Name -ieq $SearchWord -or
            $_.DisplayName -ieq $SearchWord
        }
    )

    if ($Matches.Count -eq 0) {
        Write-Host "*$SearchWord* service not exist" -ForegroundColor Yellow
        continue
    }

    foreach ($Service in $Matches) {
        $ProcessId = 0
        try { $ProcessId = [int]$Service.ProcessId } catch {}

        $ProcessInfo = $null
        if ($ProcessId -gt 0 -and $ProcessById.ContainsKey($ProcessId)) {
            $ProcessInfo = $ProcessById[$ProcessId]
        }

        $ServiceResults.Add([PSCustomObject]@{
            "search-word" = $SearchWord
            "name" = $Service.Name
            "display-name" = $Service.DisplayName
            "exists" = $true
            "status" = $Service.State
            "active" = ($Service.State -eq "Running")
            "start-mode" = $Service.StartMode
            "start-account" = $Service.StartName
            "process-id" = if ($ProcessId -gt 0) { $ProcessId } else { $null }
            "process-name" = if ($ProcessInfo) { $ProcessInfo["process-name"] } else { $null }
            "process-path" = if ($ProcessInfo) { $ProcessInfo["process-path"] } else { $null }
            "cpu-percent" = if ($ProcessInfo) { $ProcessInfo["cpu-percent"] } else { $null }
            "memory-mb" = if ($ProcessInfo) { $ProcessInfo["memory-mb"] } else { $null }
            "memory-percent" = if ($ProcessInfo) { $ProcessInfo["memory-percent"] } else { $null }
            "private-memory-mb" = if ($ProcessInfo) { $ProcessInfo["private-memory-mb"] } else { $null }
            "threads" = if ($ProcessInfo) { $ProcessInfo["threads"] } else { $null }
            "handles" = if ($ProcessInfo) { $ProcessInfo["handles"] } else { $null }
        }) | Out-Null
    }
}

$GroupedServices = @(
    $ServiceResults | Group-Object -Property name
)

$FinalServices = foreach ($Group in $GroupedServices) {
    $First = $Group.Group[0]
    $MatchedWords = @($Group.Group | ForEach-Object { $_.'search-word' } |
        Sort-Object -Unique)

    $First | Add-Member -NotePropertyName "matched-search-words" -NotePropertyValue $MatchedWords -Force
    $First.PSObject.Properties.Remove("search-word")
    $First
}

$Report["services"] = @($FinalServices | Sort-Object -Property name)

# ---------------------------- Storage ----------------------------

try {
    $Disks = @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DriveType=3" -ErrorAction Stop)

    $StorageResults = foreach ($Disk in $Disks) {
        $TotalBytes = [double]$Disk.Size
        $FreeBytes = [double]$Disk.FreeSpace
        $UsedBytes = [math]::Max([double]0, ($TotalBytes - $FreeBytes))

        $UsedPercent = $null
        if ($TotalBytes -gt 0) {
            $UsedPercent = [math]::Round(($UsedBytes / $TotalBytes) * 100, 2)
        }

        [PSCustomObject]@{
            drive = $Disk.DeviceID
            "volume-name" = $Disk.VolumeName
            "file-system" = $Disk.FileSystem
            "total-mb" = Convert-ToMB $TotalBytes
            "used-mb" = Convert-ToMB $UsedBytes
            "free-mb" = Convert-ToMB $FreeBytes
            "used-percent" = $UsedPercent
        }
    }

    $Report["storage"] = @($StorageResults)
}
catch {
    Add-CollectionError -Section "storage" -Message $_.Exception.Message
}

# ---------------------------- Finalize and save ----------------------------

$Report["collection-errors"] = $CollectionErrors.ToArray()

try {
    $Json = $Report | ConvertTo-Json -Depth 12
    Set-Content -LiteralPath $OutputFile -Value $Json -Encoding UTF8 -Force
}
catch {
    throw "Could not write report file '$OutputFile'. $($_.Exception.Message)"
}

# ---------------------------- Console summary ----------------------------

Write-Host "Operating system:" -ForegroundColor Cyan
if ($Report["operating-system"]) {
    Write-Host "  $($Report["operating-system"].caption)"
} else {
    Write-Host "  Not available" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "CPU:" -ForegroundColor Cyan
if ($Report["cpu"]) {
    Write-Host "  Used : $($Report["cpu"].'used-percent')%"
} else {
    Write-Host "  Not available" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "Memory:" -ForegroundColor Cyan
if ($Report["memory"]) {
    Write-Host "  Total: $($Report["memory"].'total-mb') MB"
    Write-Host "  Used : $($Report["memory"].'used-mb') MB ($($Report["memory"].'used-percent')%)"
    Write-Host "  Free : $($Report["memory"].'free-mb') MB"
} else {
    Write-Host "  Not available" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "Matched services: $($Report["services"].Count)" -ForegroundColor Cyan
foreach ($Service in $Report["services"]) {
    $StatusColor = if ($Service.active) { "Green" } else { "Yellow" }
    Write-Host ("  {0} - {1} (PID: {2})" -f $Service.name, $Service.status, $Service.'process-id') -ForegroundColor $StatusColor
}

Write-Host ""
Write-Host "Storage:" -ForegroundColor Cyan
foreach ($Disk in $Report["storage"]) {
    Write-Host ("  {0}  Used: {1}%  Free: {2} MB" -f
        $Disk.drive, $Disk.'used-percent', $Disk.'free-mb')
}

if ($CollectionErrors.Count -gt 0) {
    Write-Host ""
    Write-Host "Collection errors: $($CollectionErrors.Count)" -ForegroundColor Yellow
    foreach ($ErrorItem in $CollectionErrors) {
        Write-Host ("  [{0}] {1}" -f $ErrorItem.section, $ErrorItem.message) -ForegroundColor Yellow
    }
}

Write-Host ""
Write-Host "Report saved successfully:" -ForegroundColor Green
Write-Host "  $OutputFile" -ForegroundColor Green
Write-Host ""