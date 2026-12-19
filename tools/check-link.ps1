# Kiem tra phia PC: Windows co thay may game chay ROCKNIX qua USB khong, va ssh duoc khong.
# Chay tu Git Bash:  powershell.exe -NoProfile -ExecutionPolicy Bypass -File check-link.ps1 [-Since "yyyy-MM-dd HH:mm:ss"]
# -Since: thoi diem bat dau tra nhat ky PnP (mac dinh: 30 phut truoc).
param([string]$Since = (Get-Date).AddMinutes(-30).ToString('yyyy-MM-dd HH:mm:ss'))

$ErrorActionPreference = 'SilentlyContinue'
$DEV = '169.254.170.2'   # dia chi gadget NCM cua ROCKNIX (may tinh nhan 169.254.170.1)

"=== 1. thiet bi USB dang cang co the la may game (VID 1D6B = Linux gadget, 18D1 = Android/fastboot, thiet bi loi) ==="
$present = Get-PnpDevice -PresentOnly | Where-Object {
  $_.InstanceId -match 'VID_1D6B|VID_18D1|VID_0525' -or
  ($_.InstanceId -like 'USB\*' -and ($_.Status -ne 'OK' -or $_.Class -eq 'Unknown' -or $_.FriendlyName -match 'Unknown USB|Descriptor'))
}
if ($present) { $present | Format-Table Status, Class, FriendlyName, InstanceId -AutoSize | Out-String -Width 220 } else { "  (khong thay)" }

"=== 2. nhat ky PnP ke tu $Since (thiet bi USB moi xuat hen, ke ca da roi roi) ==="
$ev = Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-Kernel-PnP/Configuration'; StartTime=[datetime]$Since} | Where-Object {
  (($_.Properties | ForEach-Object { "$($_.Value)" }) -join ' ') -match 'VID_[0-9A-F]{4}'
}
if ($ev) { $ev | Sort-Object TimeCreated | ForEach-Object {
  $p = $_.Properties | ForEach-Object { "$($_.Value)" }
  '  {0:HH:mm:ss} id={1} {2} -> {3}' -f $_.TimeCreated, $_.Id, $p[0], $p[1]
} } else { "  (khong co su kien USB moi)" }

"=== 3. card mang USB (NCM / RNDIS) ==="
$ad = Get-NetAdapter | Where-Object { $_.InterfaceDescription -match 'NDIS|NCM|RNDIS|Remote NDIS|USB Ethernet|Linux|Gadget' }
if ($ad) { $ad | Format-Table Name, Status, LinkSpeed, MacAddress, InterfaceDescription -AutoSize | Out-String -Width 220
  foreach ($a in $ad) { "  IP cua '$($a.Name)': " + ((Get-NetIPAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv4 | ForEach-Object { "$($_.IPAddress)/$($_.PrefixLength)" }) -join ', ') }
} else { "  (khong co)" }

"=== 4. ping $DEV ==="
# Luu y: neu PC co them dia chi 169.254.x.x khac (Wi-Fi chua co DHCP -> APIPA, hoac Tailscale) thi Windows khong
# coi 169.254.170.2 la "on-link" qua card mang USB. Khi co card mang USB thi buoc goi tin di tu 169.254.170.1.
$src = $null
$ncm = $ad | Where-Object { (Get-NetIPAddress -InterfaceIndex $_.ifIndex -AddressFamily IPv4).IPAddress -contains '169.254.170.1' } | Select-Object -First 1
if ($ncm) { $src = '169.254.170.1'; "  card mang USB: '$($ncm.Name)' -> goi tin di tu $src" } else { "  (chua co card mang USB nao co dia chi 169.254.170.1)" }
if ($src) { ping -n 2 -w 1500 -S $src $DEV | ForEach-Object { "  $_" } } else { ping -n 2 -w 1500 $DEV | ForEach-Object { "  $_" } }
"  route Windows chon cho $DEV (neu khong buoc nguon): " + ((Find-NetRoute -RemoteIPAddress $DEV | Select-Object -First 1 | ForEach-Object { "$($_.InterfaceAlias) ($($_.NextHop))" }))

"=== 5. ssh root@$DEV ==="
if ($src) {
  & ssh -b $src -o BatchMode=yes -o ConnectTimeout=6 -o StrictHostKeyChecking=accept-new "root@$DEV" 'echo SSH-OK; uname -a; cat /proc/cmdline' 2>&1 | ForEach-Object { "  $_" }
} else {
  & ssh -o BatchMode=yes -o ConnectTimeout=6 -o StrictHostKeyChecking=accept-new "root@$DEV" 'echo SSH-OK; uname -a; cat /proc/cmdline' 2>&1 | ForEach-Object { "  $_" }
}
