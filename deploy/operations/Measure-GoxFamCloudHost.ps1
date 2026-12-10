[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_.-]+$')][string]$Owner,
    [Parameter(Mandatory)][ValidatePattern('^[a-z0-9-]+\.ts\.net$')][string]$Tailnet,
    [switch]$TestDelivery
)

$ErrorActionPreference = 'Stop'
$eventSource = 'GoXFamCloud-P7'
$statePath = Join-Path $PSScriptRoot 'status.json'
$messageTool = Join-Path $env:SystemRoot 'System32\msg.exe'
$issues = [Collections.Generic.List[object]]::new()

function Get-StorageLevel($Used, $Size) {
    if ($Used * 100 -ge $Size * 90) { return 'Critical' }
    if ($Used * 100 -ge $Size * 80) { return 'Warning' }
}

function Add-Issue($Level, $Key, $Message) {
    $issues.Add([pscustomobject]@{ Level = $Level; Key = $Key; Message = $Message })
}

function Send-OwnerMessage([string]$Message) {
    try {
        & $messageTool $Owner /TIME:90 $Message 2>$null | Out-Null
        return ($LASTEXITCODE -eq 0)
    } catch {
        return $false
    }
}

if ($TestDelivery) {
    if ((Get-StorageLevel 79 100) -or (Get-StorageLevel 80 100) -ne 'Warning' -or
        (Get-StorageLevel 89 100) -ne 'Warning' -or (Get-StorageLevel 90 100) -ne 'Critical') {
        throw 'P7 storage threshold test failed'
    }
    $message = 'GoXFamCloud P7 host alert test. D: warnings start at 80%, critical alerts at 90%.'
    Write-EventLog -LogName Application -Source $eventSource -EventId 700 -EntryType Information -Message $message
    "P7_HOST_ALERT_TEST event_written=True owner_message=$(Send-OwnerMessage $message)"
    return
}

try {
    $volume = Get-Volume -DriveLetter D
    if ($volume.HealthStatus -ne 'Healthy' -or $volume.OperationalStatus -notcontains 'OK') {
        Add-Issue Critical volume-health "D: volume health is $($volume.HealthStatus)"
    }
    if ($volume.Size -le 0) { throw 'D: size unavailable' }
    $used = $volume.Size - $volume.SizeRemaining
    $level = Get-StorageLevel $used $volume.Size
    if ($level) { Add-Issue $level volume-capacity ('D: storage is {0:N1}% used' -f (100 * $used / $volume.Size)) }
} catch {
    Add-Issue Critical volume-offline 'D: storage is unavailable or cannot be measured'
}

try {
    $disk = Get-Partition -DriveLetter D | Get-Disk
    if ($disk.HealthStatus -ne 'Healthy' -or $disk.OperationalStatus -notcontains 'Online') {
        Add-Issue Critical disk-health "D: disk health is $($disk.HealthStatus), status $($disk.OperationalStatus)"
    }
    try {
        $counter = Get-StorageReliabilityCounter -Disk $disk
        if ($counter.ReadErrorsUncorrected -gt 0 -or $counter.WriteErrorsUncorrected -gt 0) {
            Add-Issue Critical disk-io 'D: disk reports uncorrected read or write errors'
        }
        if ($counter.Wear -ge 90) { Add-Issue Warning disk-wear 'D: disk reports at least 90% endurance used' }
    } catch {
        Add-Issue Warning disk-telemetry 'The D: driver did not provide storage reliability counters'
    }
} catch {
    Add-Issue Critical disk-unavailable 'The physical disk holding D: could not be identified'
}

try {
    $os = Get-CimInstance Win32_OperatingSystem
    $memory = Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory
    if (!$os.TotalVisibleMemorySize -or !$memory.CommitLimit) { throw 'Memory counters unavailable' }
    $available = 100 * $memory.AvailableMBytes * 1024 / $os.TotalVisibleMemorySize
    $commit = 100 * $memory.CommittedBytes / $memory.CommitLimit
    if ($available -lt 8 -or $commit -ge 95) {
        Add-Issue Critical memory ('Host RAM available {0:N1}%; commit {1:N1}%' -f $available, $commit)
    } elseif ($available -lt 15 -or $commit -ge 85) {
        Add-Issue Warning memory ('Host RAM available {0:N1}%; commit {1:N1}%' -f $available, $commit)
    }
} catch {
    Add-Issue Warning memory-telemetry 'Host memory counters could not be read'
}

try {
    $vm = Get-VM -Name 'GoXFamCloud'
    if ($vm.State -ne 'Running') {
        Add-Issue Critical vm "GoXFamCloud VM is $($vm.State)"
    } elseif ($vm.Uptime.TotalMinutes -ge 4 -and
        (Get-NetIPInterface -InterfaceAlias Tailscale -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object ConnectionState -eq Connected)) {
        $checks = @{
            immich = "https://goxfamcloud-immich.$Tailnet/api/server/ping"
            nextcloud = "https://goxfamcloud-nextcloud.$Tailnet/status.php"
        }
        foreach ($service in ($checks.Keys | Sort-Object)) {
            try {
                $body = & "$env:SystemRoot\System32\curl.exe" -fsS --connect-timeout 4 --max-time 8 $checks[$service] 2>$null
                if ($LASTEXITCODE) { throw 'Private request failed' }
                $json = $body | ConvertFrom-Json
                $healthy = if ($service -eq 'immich') { $json.res -eq 'pong' } else {
                    $json.installed -and !$json.maintenance -and !$json.needsDbUpgrade
                }
                if (!$healthy) { throw 'Unexpected health response' }
            } catch {
                Add-Issue Warning "private-$service" "The Windows private $service health check failed"
            }
        }
    }
} catch {
    Add-Issue Critical vm-query 'Native Hyper-V could not report the GoXFamCloud VM state'
}

$prior = [pscustomobject]@{ Observed = ''; Delivered = '' }
if (Test-Path -LiteralPath $statePath) { $prior = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json }
$signature = ($issues | ForEach-Object { "$($_.Level):$($_.Key)" } | Sort-Object) -join ','
$hasCritical = @($issues | Where-Object Level -eq 'Critical').Count -gt 0
$message = if ($issues.Count) {
    "GoXFamCloud host: " + (($issues | ForEach-Object { "$($_.Level) $($_.Message)" }) -join '; ')
} else {
    'GoXFamCloud host: all monitored checks recovered.'
}

if ($signature -ne $prior.Observed) {
    $entry = if ($hasCritical) { 'Error' } elseif ($issues.Count) { 'Warning' } else { 'Information' }
    Write-EventLog -LogName Application -Source $eventSource -EventId 701 -EntryType $entry -Message $message
}

$delivered = $prior.Delivered
if ($signature -ne $delivered -and (Send-OwnerMessage $message)) { $delivered = $signature }
@{ Observed = $signature; Delivered = $delivered } | ConvertTo-Json -Compress |
    Set-Content -LiteralPath $statePath -Encoding UTF8

if ($issues.Count) { $issues | ForEach-Object { "$($_.Level): $($_.Message)" } }
else { 'P7_HOST_HEALTH_PASS' }
