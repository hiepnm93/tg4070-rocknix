<#
.SYNOPSIS
    Sua de adb / fastboot (backend libusb) thay duoc thiet bi Android tren Windows.

.DESCRIPTION
    Windows tu bind interface ADB / fastboot vao WinUSB (winusb.inf) nhung khong tao gia tri
    DeviceInterfaceGUIDs -> libusb khong mo duoc interface -> "adb devices" / "fastboot devices" trong.
    Script them DeviceInterfaceGUIDs (multi-string) vao key "Device Parameters" cua thiet bi,
    roi disable/enable lai de Windows nap lai.

    Can chay PowerShell voi quyen Administrator.

.EXAMPLE
    .\fix-adb-driver.ps1
    Tu tim moi thiet bi dang cam cua Google/Android (USB\VID_18D1*) thieu GUID va sua.

.EXAMPLE
    .\fix-adb-driver.ps1 -InstanceId 'USB\VID_18D1&PID_4EE2&MI_01\6&114F31A0&0&0001'

.EXAMPLE
    .\fix-adb-driver.ps1 -Undo
    Xoa gia tri DeviceInterfaceGUIDs da them (hoan lai trang thai truoc khi sua).
#>
[CmdletBinding()]
param(
    [string]$InstanceId = '',
    [switch]$Undo
)

$ErrorActionPreference = 'Stop'
$guid = '{F72FE0D4-CBCB-407D-8814-9ED673D0DD6B}'   # GUID giao dien ADB chuan cua Android
$base = 'HKLM:\SYSTEM\CurrentControlSet\Enum'

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { Write-Host 'Can quyen Administrator de sua HKLM\SYSTEM\...\Enum.' -ForegroundColor Red; exit 1 }

if ($InstanceId) {
    $devs = @(Get-PnpDevice -InstanceId $InstanceId)
} else {
    $devs = @(Get-PnpDevice -PresentOnly | Where-Object { $_.InstanceId -like 'USB\VID_18D1&PID_*' })
}

$restarted = @{}
foreach ($d in $devs) {
    $key = Join-Path $base $d.InstanceId
    $svc = (Get-ItemProperty -Path $key -ErrorAction SilentlyContinue).Service
    $params = Join-Path $key 'Device Parameters'
    $cur = (Get-ItemProperty -Path $params -ErrorAction SilentlyContinue).DeviceInterfaceGUIDs
    $tag = "$($d.Class) | $($d.FriendlyName) | $($d.InstanceId)"
    if ($svc -ne 'WINUSB') { Write-Host "BO QUA (Service=$svc, khong phai WinUSB): $tag"; continue }
    if ($Undo) {
        if ($cur) { Remove-ItemProperty -Path $params -Name 'DeviceInterfaceGUIDs' -Force; Write-Host "DA XOA GUID: $tag" }
        else { Write-Host "Khong co GUID de xoa: $tag" }
        continue
    }
    if ($cur) { Write-Host "DA CO GUID ($cur): $tag"; continue }
    New-ItemProperty -Path $params -Name 'DeviceInterfaceGUIDs' -PropertyType MultiString -Value $guid -Force | Out-Null
    Write-Host "DA THEM GUID: $tag" -ForegroundColor Green
    # may cha cua thiet bi composite = instance id bo phan &MI_xx... (giu nguyen so serial)
    $parent = ($d.InstanceId -split '&MI_')[0]
    $restarted[$parent] = $true
}

foreach ($p in $restarted.Keys) {
    Write-Host "Khoi dong lai thiet bi: $p"
    Disable-PnpDevice -InstanceId $p -Confirm:$false -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    Enable-PnpDevice -InstanceId $p -Confirm:$false -ErrorAction SilentlyContinue
}
if ($restarted.Count -eq 0) { Write-Host 'Khong thay doi gi.' }
