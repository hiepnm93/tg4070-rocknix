# Canh may game (ROCKNIX) xuat hien tren USB cua PC: thiet bi PnP moi / loi, card mang USB co dia chi 169.254.170.1.
# Chay nen tu Git Bash:  powershell.exe -NoProfile -ExecutionPolicy Bypass -File watch-usb.ps1 [-Minutes 12]
# Ghi moi dong ra man hinh va vao usb-watch.log (mac dinh: cung thu muc voi script nay). Thoai ma 0 khi card mang USB len, 1 neu het gio.
param([int]$Minutes = 12, [int]$PollSeconds = 2, [string]$Log = (Join-Path $PSScriptRoot 'usb-watch.log'))
$ErrorActionPreference = 'SilentlyContinue'
$end = (Get-Date).AddMinutes($Minutes)
$start = Get-Date
$seen = @{}
$script:ncmSeen = $false
function L($m) { ('{0:HH:mm:ss} {1}' -f (Get-Date), $m) | Tee-Object -FilePath $Log -Append }

L "=== watch bat dau, het gio $($end.ToString('HH:mm:ss')) ==="
while ((Get-Date) -lt $end) {
  $devs = Get-PnpDevice -PresentOnly | Where-Object {
    $_.InstanceId -match 'VID_1D6B|VID_18D1|VID_0525' -or
    ($_.InstanceId -like 'USB\*' -and ($_.FriendlyName -match 'Unknown USB|Descriptor' -or $_.Status -eq 'Error'))
  }
  $now = @{}
  foreach ($d in $devs) { $now[$d.InstanceId] = $d }
  foreach ($id in @($now.Keys)) { if (-not $seen.ContainsKey($id)) { L "MOI : [$($now[$id].Status)] $($now[$id].Class) | $($now[$id].FriendlyName) | $id" } }
  foreach ($id in @($seen.Keys)) { if (-not $now.ContainsKey($id)) { L "MAT : $id" } }
  $seen = $now

  $ip = Get-NetIPAddress -IPAddress 169.254.170.1 -AddressFamily IPv4
  if ($ip -and -not $script:ncmSeen) {
    $script:ncmSeen = $true
    $a = Get-NetAdapter -InterfaceIndex $ip.InterfaceIndex
    L "NCM : card mang '$($a.Name)' ($($a.InterfaceDescription)) len voi dia chi 169.254.170.1"
    ping -n 3 -w 1500 -S 169.254.170.1 169.254.170.2 | ForEach-Object { L "  ping: $_" }
    L "XONG: may game da len mang USB -> co the ssh -b 169.254.170.1 root@169.254.170.2"
    Start-Sleep -Seconds 3
    exit 0
  }
  Start-Sleep -Seconds $PollSeconds
}

$ev = Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-Kernel-PnP/Configuration'; StartTime=$start} | Where-Object {
  (($_.Properties | ForEach-Object { "$($_.Value)" }) -join ' ') -match 'VID_[0-9A-F]{4}'
}
L "--- nhat ky PnP ke tu $($start.ToString('HH:mm:ss')) (thiet bi USB moi, ke ca hien roi mat) ---"
if ($ev) { $ev | Sort-Object TimeCreated | ForEach-Object { $p = $_.Properties | ForEach-Object { "$($_.Value)" }; L ('  {0:HH:mm:ss} id={1} {2} -> {3}' -f $_.TimeCreated, $_.Id, $p[0], $p[1]) } } else { L "  (khong co)" }
L "=== watch het gio, khong thay may game ==="
exit 1
