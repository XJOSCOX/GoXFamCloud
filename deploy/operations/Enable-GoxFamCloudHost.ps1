[CmdletBinding()]
param([switch]$HealthOnly)

$ErrorActionPreference = 'Stop'
$deployment = 'D:\Drive\GoXFamCloud'
$operations = Join-Path $deployment 'Management\Operations'
$runtime = Join-Path $env:ProgramData 'GoXFamCloud-V2'
$taskName = 'GoXFamCloud V2 Host Health'
$eventSource = 'GoXFamCloud-P7'
$vmName = 'GoXFamCloud'
$log = Join-Path $deployment 'Documentation\P7-host-setup.log'
$admin = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
if (!$admin.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this reviewed setup in administrator Windows PowerShell'
}

Start-Transcript -LiteralPath $log -Force | Out-Null
try {
    $vm = Get-VM -Name $vmName
    $drives = @(Get-VMHardDiskDrive -VMName $vmName)
    $prefix = "$deployment\"
    foreach ($path in @($vm.ConfigurationLocation, $vm.CheckpointFileLocation, $vm.SmartPagingFilePath) + $drives.Path) {
        if (!$path -or ![IO.Path]::GetFullPath($path).StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) {
            throw 'A VM configuration or disk path is outside the approved D: deployment'
        }
    }
    if ($vm.Generation -ne 2 -or $vm.MemoryStartup -ne 16GB -or $vm.DynamicMemoryEnabled -or
        $vm.ProcessorCount -ne 8 -or $drives.Count -ne 2) {
        throw 'The VM resource configuration differs from the approved deployment'
    }
    foreach ($slot in @{0 = 64GB; 2 = 880000000000}.GetEnumerator()) {
        $drive = @($drives | Where-Object {
            $_.ControllerType -eq 'SCSI' -and $_.ControllerNumber -eq 0 -and $_.ControllerLocation -eq $slot.Key
        })
        if ($drive.Count -ne 1) { throw 'An approved SCSI disk slot is missing' }
        $vhd = Get-VHD -Path $drive[0].Path
        if ($vhd.VhdType -ne 'Dynamic' -or $vhd.Size -ne $slot.Value -or $vhd.ParentPath) {
            throw 'An approved disk is not the expected standalone dynamic VHDX'
        }
        "P7_DISK=$($slot.Key) $($vhd.Size) $($vhd.Path)"
    }
    $adapter = @(Get-VMNetworkAdapter -VMName $vmName)
    if ($adapter.Count -ne 1 -or $adapter[0].SwitchName -ne 'Default Switch') {
        throw 'The VM is not attached to the approved Default Switch'
    }
    $volume = Get-Volume -DriveLetter D
    $bitlocker = Get-BitLockerVolume -MountPoint D:
    if ($volume.HealthStatus -ne 'Healthy' -or $bitlocker.LockStatus -ne 'Unlocked' -or
        ($bitlocker.ProtectionStatus -eq 'On' -and !$bitlocker.AutoUnlockEnabled)) {
        throw 'D: does not meet the availability requirements for unattended startup'
    }
    "P7_D_LOCK=$($bitlocker.LockStatus) protection=$($bitlocker.ProtectionStatus) free_bytes=$($volume.SizeRemaining)"
    $shutdown = Get-VMIntegrationService -VMName $vmName -Name Shutdown
    if (!$shutdown.Enabled) { Enable-VMIntegrationService -VMName $vmName -Name Shutdown }
    "P7_VM_POLICY_BEFORE start=$($vm.AutomaticStartAction) delay=$($vm.AutomaticStartDelay) stop=$($vm.AutomaticStopAction)"
    if (!$HealthOnly) {
        if ($vm.AutomaticStartAction -ne 'Start') { Set-VM -Name $vmName -AutomaticStartAction Start }
        if ($vm.AutomaticStartDelay -ne 45) { Set-VM -Name $vmName -AutomaticStartDelay 45 }
        if ($vm.AutomaticStopAction -ne 'ShutDown') { Set-VM -Name $vmName -AutomaticStopAction ShutDown }
        $vm = Get-VM -Name $vmName
        if ($vm.AutomaticStartAction -ne 'Start' -or $vm.AutomaticStartDelay -ne 45 -or
            $vm.AutomaticStopAction -ne 'ShutDown' -or !(Get-VMIntegrationService -VMName $vmName -Name Shutdown).Enabled) {
            throw 'Hyper-V startup or graceful shutdown readback differs'
        }
        "P7_VM_POLICY=start=$($vm.AutomaticStartAction) delay=$($vm.AutomaticStartDelay) stop=$($vm.AutomaticStopAction)"
    }

    $ownerIdentity = (Get-CimInstance Win32_ComputerSystem).UserName
    if (!$ownerIdentity) { throw 'No signed-in owner is available for the alert test' }
    $owner = ($ownerIdentity -split '\\')[-1]
    $tailnet = (& 'C:\Program Files\Tailscale\tailscale.exe' status --json | ConvertFrom-Json).CurrentTailnet.MagicDNSSuffix
    if ($owner -notmatch '^[a-zA-Z0-9_.-]+$' -or $tailnet -notmatch '^[a-z0-9-]+\.ts\.net$') {
        throw 'Could not validate the existing Windows owner and tailnet'
    }

    if (!(Test-Path -LiteralPath $runtime)) { New-Item -ItemType Directory -Path $runtime | Out-Null }
    if ((Get-Item -LiteralPath $runtime).Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw 'The local operations directory is a reparse point'
    }
    $runtimeAcl = [Security.AccessControl.DirectorySecurity]::new()
    $runtimeAcl.SetAccessRuleProtection($true,$false)
    foreach ($id in 'S-1-5-18','S-1-5-32-544') {
        $sid = [Security.Principal.SecurityIdentifier]::new($id)
        $runtimeAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            $sid,'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
    }
    $runtimeAcl.SetOwner([Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))
    Set-Acl -LiteralPath $runtime -AclObject $runtimeAcl
    $monitor = Join-Path $runtime 'Measure-GoxFamCloudHost.ps1'
    if ((Test-Path -LiteralPath $monitor) -and ((Get-Item -LiteralPath $monitor).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'The local operations script is a reparse point'
    }
    Copy-Item -LiteralPath (Join-Path $operations 'Measure-GoxFamCloudHost.ps1') -Destination $monitor -Force
    if (![System.Diagnostics.EventLog]::SourceExists($eventSource)) {
        New-EventLog -LogName Application -Source $eventSource
    }
    $powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $arguments = '-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "{0}" -Owner "{1}" -Tailnet "{2}"' -f $monitor,$owner,$tailnet
    $action = New-ScheduledTaskAction -Execute $powershell -Argument $arguments
    $triggers = @(
        New-ScheduledTaskTrigger -AtStartup
        New-ScheduledTaskTrigger -AtLogOn -User $ownerIdentity
        New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(5) -RepetitionInterval (New-TimeSpan -Minutes 5)
    )
    $taskSettings = @{
        MultipleInstances = 'IgnoreNew'
        StartWhenAvailable = $true
        ExecutionTimeLimit = New-TimeSpan -Minutes 2
        AllowStartIfOnBatteries = $true
        DontStopIfGoingOnBatteries = $true
    }
    $settings = New-ScheduledTaskSettingsSet @taskSettings
    $task = @{
        TaskName = $taskName
        Action = $action
        Trigger = $triggers
        Settings = $settings
        User = 'SYSTEM'
        RunLevel = 'Highest'
        Description = 'GoXFamCloud host storage, disk, memory and VM health'
        Force = $true
    }
    Register-ScheduledTask @task | Out-Null
    & $monitor -Owner $owner -Tailnet $tailnet -TestDelivery
    & $monitor -Owner $owner -Tailnet $tailnet
    Start-ScheduledTask -TaskName $taskName
    'P7_HOST_NATIVE_SETUP_PASS'
} catch {
    Write-Host "P7_STOP $($_.Exception.Message)"
    throw
} finally {
    Stop-Transcript | Out-Null
}
