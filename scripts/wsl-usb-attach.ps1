param(
    [string]$BusId = "",
    [int]$AttachTimeoutSec = 20
)

function Resolve-UsbipdPath {
    $cmd = Get-Command usbipd -ErrorAction SilentlyContinue
    if ($cmd -and $cmd.Source) {
        return $cmd.Source
    }

    $candidates = @(
        "$env:ProgramFiles\usbipd-win\usbipd.exe",
        "${env:ProgramFiles(x86)}\usbipd-win\usbipd.exe",
        "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\usbipd-win*\usbipd.exe"
    )

    foreach ($pattern in $candidates) {
        $matches = Get-ChildItem -Path $pattern -ErrorAction SilentlyContinue
        foreach ($m in $matches) {
            if (Test-Path $m.FullName) {
                return $m.FullName
            }
        }
    }

    return $null
}

function Test-IsAdmin {
    try {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($identity)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

function Parse-UsbipdListLine {
    param([string]$Line)
    if ($Line -match '^\s*(\d+-\d+)\s+([0-9a-fA-F]{4}:[0-9a-fA-F]{4})\s+(.+?)\s{2,}(.+)\s*$') {
        return [PSCustomObject]@{
            BusId = $matches[1]
            VidPid = $matches[2]
            Device = $matches[3]
            State = $matches[4]
        }
    }
    return $null
}

function Format-UsbDeviceLabel {
    param([object]$Device)

    $parts = @("BUSID=$($Device.BusId)")
    if (-not [string]::IsNullOrWhiteSpace([string]$Device.VidPid)) {
        $parts += "VID:PID=$($Device.VidPid)"
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$Device.Device)) {
        $parts += "DEVICE=$($Device.Device)"
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$Device.State)) {
        $parts += "STATE=$($Device.State)"
    }

    return ($parts -join "  ")
}

function Test-UsbipdSupportsJson {
    param([string]$UsbipdExe)

    $helpOutput = & $UsbipdExe list --help 2>&1 | Out-String
    return ($LASTEXITCODE -eq 0 -and $helpOutput -match '--json')
}

function ConvertTo-UsbipdDevice {
    param([object]$InputObject)

    if (-not $InputObject) {
        return $null
    }

    $busId = [string]$InputObject.BusId
    if ([string]::IsNullOrWhiteSpace($busId)) {
        $busId = [string]$InputObject.busId
    }

    if ([string]::IsNullOrWhiteSpace($busId)) {
        return $null
    }

    $vidPid = [string]$InputObject.VidPid
    if ([string]::IsNullOrWhiteSpace($vidPid)) {
        $vidPid = [string]$InputObject.vidPid
    }
    if ([string]::IsNullOrWhiteSpace($vidPid)) {
        $vid = [string]$InputObject.Vid
        if ([string]::IsNullOrWhiteSpace($vid)) {
            $vid = [string]$InputObject.vid
        }
        $pid = [string]$InputObject.Pid
        if ([string]::IsNullOrWhiteSpace($pid)) {
            $pid = [string]$InputObject.pid
        }
        if (-not [string]::IsNullOrWhiteSpace($vid) -and -not [string]::IsNullOrWhiteSpace($pid)) {
            $vidPid = '{0}:{1}' -f $vid, $pid
        }
    }

    $device = [string]$InputObject.Device
    if ([string]::IsNullOrWhiteSpace($device)) {
        $device = [string]$InputObject.device
    }
    if ([string]::IsNullOrWhiteSpace($device)) {
        $device = [string]$InputObject.Description
    }
    if ([string]::IsNullOrWhiteSpace($device)) {
        $device = [string]$InputObject.description
    }

    $state = [string]$InputObject.State
    if ([string]::IsNullOrWhiteSpace($state)) {
        $state = [string]$InputObject.state
    }

    return [PSCustomObject]@{
        BusId = $busId
        VidPid = $vidPid
        Device = $device
        State = $state
    }
}

function Get-UsbipdDevicesFromJsonValue {
    param([object]$Value)

    $devices = @()
    if (-not $Value) {
        return $devices
    }

    if ($Value -is [System.Collections.IEnumerable] -and -not ($Value -is [string])) {
        foreach ($item in $Value) {
            $devices += Get-UsbipdDevicesFromJsonValue -Value $item
        }
        return $devices
    }

    $device = ConvertTo-UsbipdDevice -InputObject $Value
    if ($device) {
        $devices += $device
    }

    foreach ($propertyName in @('Devices', 'devices', 'Items', 'items')) {
        if ($null -ne $Value.PSObject.Properties[$propertyName]) {
            $devices += Get-UsbipdDevicesFromJsonValue -Value $Value.$propertyName
        }
    }

    return $devices
}

function Get-UsbipdDevices {
    param([string]$UsbipdExe)

    if (Test-UsbipdSupportsJson -UsbipdExe $UsbipdExe) {
        $jsonOutput = & $UsbipdExe list --json 2>&1
        $jsonExitCode = $LASTEXITCODE
        if ($jsonExitCode -eq 0) {
            try {
                $jsonData = $jsonOutput | ConvertFrom-Json -ErrorAction Stop
                $jsonDevices = @(Get-UsbipdDevicesFromJsonValue -Value $jsonData)
                if ($jsonDevices.Count -gt 0 -or (($jsonData -is [System.Collections.IEnumerable]) -and ($jsonData.Count -eq 0))) {
                    return [PSCustomObject]@{
                        Devices = $jsonDevices
                        Source = "json"
                    }
                }

                Write-Warning "usbipd list --json returned JSON, but no recognizable device entries were found. Falling back to text parsing."
            } catch {
                Write-Warning ("Failed to parse 'usbipd list --json' output: {0}. Falling back to text parsing." -f $_.Exception.Message)
            }
        }
    }

    $listOutput = & $UsbipdExe list
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Failed to read usbipd device list."
        exit $LASTEXITCODE
    }

    $devices = @()
    foreach ($line in ($listOutput -split "`r?`n")) {
        $item = Parse-UsbipdListLine -Line $line
        if ($item) {
            $devices += $item
        }
    }

    return [PSCustomObject]@{
        Devices = $devices
        Source = "text"
    }
}

$usbipdExe = Resolve-UsbipdPath
if (-not $usbipdExe) {
    Write-Error "usbipd.exe not found (PATH or standard install paths)."
    exit 1
}

$deviceList = Get-UsbipdDevices -UsbipdExe $usbipdExe
$devices = @($deviceList.Devices)

if ([string]::IsNullOrWhiteSpace($BusId)) {
    if ($devices.Count -eq 0) {
        Write-Error "No USB devices found in 'usbipd list' ($($deviceList.Source))."
        exit 2
    }

    Write-Host ""
    Write-Host "Select USB device to attach."
    Write-Host "Pick the row whose DEVICE text matches your phone vendor/model."
    for ($i = 0; $i -lt $devices.Count; $i++) {
        $d = $devices[$i]
        Write-Host ("[{0}] {1}" -f ($i + 1), (Format-UsbDeviceLabel -Device $d))
    }
    Write-Host ""

    while ([string]::IsNullOrWhiteSpace($BusId)) {
        $choice = Read-Host "Enter number (1-$($devices.Count))"
        $n = 0
        if ([int]::TryParse($choice, [ref]$n) -and $n -ge 1 -and $n -le $devices.Count) {
            $BusId = $devices[$n - 1].BusId
        } else {
            Write-Host "Invalid choice, try again."
        }
    }
}

if ([string]::IsNullOrWhiteSpace($BusId)) {
    Write-Error "No BUSID selected. Use interactive selection or provide -BusId explicitly (see 'usbipd list')."
    exit 2
}

Write-Host "Using BUSID: $BusId"

$selected = $devices | Where-Object { $_.BusId -eq $BusId } | Select-Object -First 1
$state = if ($selected) { $selected.State } else { "" }
$needsBind = ($state -match 'Not shared')

if ($needsBind) {
    if (Test-IsAdmin) {
        & $usbipdExe bind --busid $BusId | Out-Host
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "usbipd bind failed. Attach may fail until device is shared."
        }
    } else {
        Write-Warning "Device is 'Not shared', and bind requires Administrator rights."
        Write-Warning "Run once in elevated PowerShell: usbipd bind --busid $BusId"
    }
}

$attachArgs = @('attach', '--wsl', '--busid', $BusId)
Write-Host "Running: usbipd $($attachArgs -join ' ')"
$proc = Start-Process -FilePath $usbipdExe -ArgumentList $attachArgs -NoNewWindow -PassThru
$finished = $proc.WaitForExit($AttachTimeoutSec * 1000)

if (-not $finished) {
    try { $proc.Kill() } catch {}
    Write-Error "usbipd attach timed out after $AttachTimeoutSec seconds."
    Write-Host ""
    Write-Host "Possible cause: Windows Firewall blocks TCP 3240 for WSL vEthernet."
    Write-Host "Run in elevated PowerShell:"
    Write-Host "  New-NetFirewallRule -DisplayName 'usbipd-win 3240 inbound' -Direction Inbound -Action Allow -Protocol TCP -LocalPort 3240"
    Write-Host "  New-NetFirewallRule -DisplayName 'usbipd-win 3240 outbound' -Direction Outbound -Action Allow -Protocol TCP -RemotePort 3240"
    Write-Host "  wsl --shutdown"
    exit 124
}

if ($proc.ExitCode -ne 0 -and $needsBind -and -not (Test-IsAdmin)) {
    Write-Warning "Attach failed. Most likely cause: device is not shared yet."
    Write-Warning "Run once as Administrator: usbipd bind --busid $BusId"
}
exit $proc.ExitCode
