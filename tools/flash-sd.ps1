<#
.SYNOPSIS
    Ghi image (.img) ra mot dia (the SD / USB). MAC DINH CHI XEM (dry-run), khong ghi gi.

.DESCRIPTION
    - Khong co -DiskNumber          : chi liet ke cac dia.
    - Co -DiskNumber                : kiem tra dia do co du dieu kien ghi khong (van chua ghi).
    - Them -Execute -ConfirmDiskNumber <so giong> : ghi that, roi doc lai va doi chieu SHA-256.

    Chan: dia he thong / dia boot, dia khong phai USB/SD/MMC, dia nho hon image, dia > 2TB.

.EXAMPLE
    .\flash-sd.ps1 -ImagePath D:\downloads\ROCKNIX-SM6450.aarch64-20261202.img

.EXAMPLE
    .\flash-sd.ps1 -ImagePath D:\...\ROCKNIX-SM6450.aarch64-20261202.img -DiskNumber 3

.EXAMPLE
    .\flash-sd.ps1 -ImagePath D:\...\ROCKNIX-SM6450.aarch64-20261202.img -DiskNumber 3 -Execute -ConfirmDiskNumber 3
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$ImagePath,
    [int]$DiskNumber = -1,
    [int]$ConfirmDiskNumber = -1,
    [switch]$Execute
)

$ErrorActionPreference = 'Stop'
$ImagePath = (Resolve-Path -LiteralPath $ImagePath).Path
$imgLen = (Get-Item -LiteralPath $ImagePath).Length
$ChunkMiB = 4

function Show-Disks {
    Get-Disk | Sort-Object Number | ForEach-Object {
        [pscustomobject]@{
            Disk   = $_.Number
            Model  = $_.FriendlyName
            Bus    = "$($_.BusType)"
            SizeGB = [math]::Round($_.Size / 1GB, 1)
            Boot   = $_.IsBoot
            System = $_.IsSystem
            Parts  = $_.NumberOfPartitions
            Style  = "$($_.PartitionStyle)"
            Sector = $_.LogicalSectorSize
        }
    } | Format-Table -AutoSize | Out-String -Width 220 | Write-Host
}

Write-Host "Image : $ImagePath"
Write-Host ("Size  : {0} bytes ({1:N2} GB)" -f $imgLen, ($imgLen / 1GB))
Write-Host ""
Write-Host "Cac dia tren may:"
Show-Disks

if ($DiskNumber -lt 0) {
    Write-Host "Chua chon dia (dry-run). Xem bang tren roi chay lai voi -DiskNumber <so>."
    exit 0
}

# ---- KIEM TRA (chay giong nhau ca dry-run va execute, truoc khi mo dia) ----
$d = Get-Disk -Number $DiskNumber
$fail = @()
if ("$($d.BusType)" -notin @('USB', 'SD', 'MMC')) { $fail += "BusType = $($d.BusType) (chi cho phep USB/SD/MMC)" }
if ($d.IsBoot) { $fail += "day la dia BOOT" }
if ($d.IsSystem) { $fail += "day la dia HE THONG (chua Windows)" }
if ($d.Size -lt $imgLen) { $fail += "dia ($([math]::Round($d.Size / 1GB, 1)) GB) nho hon image" }
if ($d.Size -gt 2TB) { $fail += "dia > 2TB, khong giong the SD" }
if ($Execute -and $ConfirmDiskNumber -ne $DiskNumber) { $fail += "-ConfirmDiskNumber ($ConfirmDiskNumber) khong khop -DiskNumber ($DiskNumber)" }

Write-Host "Dia dich: #$DiskNumber | $($d.FriendlyName) | $([math]::Round($d.Size / 1GB, 1)) GB | Bus $($d.BusType) | sector $($d.LogicalSectorSize)"
Get-Partition -DiskNumber $DiskNumber -ErrorAction SilentlyContinue |
    Format-Table PartitionNumber, DriveLetter, @{n = 'SizeMB'; e = { [math]::Round($_.Size / 1MB, 1) } }, Type -AutoSize | Out-String -Width 200 | Write-Host

if ($fail.Count -gt 0) {
    Write-Host ""
    Write-Host "TU CHOI - dia #$DiskNumber khong du dieu kien:" -ForegroundColor Red
    $fail | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
    exit 1
}

if (-not $Execute) {
    Write-Host ""
    Write-Host "Dia #$DiskNumber DU dieu kien ghi (dry-run, chua ghi gi)." -ForegroundColor Yellow
    Write-Host "De ghi that: them -Execute -ConfirmDiskNumber $DiskNumber  (se XOA HET du lieu tren dia #$DiskNumber)"
    exit 0
}

# ---- GHI THAT ----
Add-Type -TypeDefinition @"
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Threading;
using Microsoft.Win32.SafeHandles;
public static class VolLock {
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern SafeFileHandle CreateFile(string name, uint access, uint share, IntPtr sa, uint disp, uint flags, IntPtr tmpl);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool DeviceIoControl(SafeFileHandle h, uint code, IntPtr inBuf, int inSize, IntPtr outBuf, int outSize, out int ret, IntPtr ov);
    const uint GENERIC_READ = 0x80000000, GENERIC_WRITE = 0x40000000, OPEN_EXISTING = 3;
    const uint FSCTL_LOCK_VOLUME = 0x00090018, FSCTL_DISMOUNT_VOLUME = 0x00090020;
    public static SafeFileHandle Lock(char letter) {
        SafeFileHandle h = CreateFile(@"\\.\" + letter + ":", GENERIC_READ | GENERIC_WRITE, 0x3, IntPtr.Zero, OPEN_EXISTING, 0, IntPtr.Zero);
        if (h.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error(), "Mo volume " + letter + ": that bai");
        int ret;
        bool ok = false;
        for (int i = 0; i < 10 && !ok; i++) {
            ok = DeviceIoControl(h, FSCTL_LOCK_VOLUME, IntPtr.Zero, 0, IntPtr.Zero, 0, out ret, IntPtr.Zero);
            if (!ok) Thread.Sleep(500);
        }
        if (!ok) throw new Win32Exception(Marshal.GetLastWin32Error(), "Khoa volume " + letter + ": that bai (co cua so Explorer / chuong trinh nao dang mo the khong?)");
        if (!DeviceIoControl(h, FSCTL_DISMOUNT_VOLUME, IntPtr.Zero, 0, IntPtr.Zero, 0, out ret, IntPtr.Zero))
            throw new Win32Exception(Marshal.GetLastWin32Error(), "Dismount volume " + letter + ": that bai");
        return h;
    }
}
"@

$locks = @()
$dst = $null
try {
    $letters = @(Get-Partition -DiskNumber $DiskNumber -ErrorAction SilentlyContinue | Where-Object { "$($_.DriveLetter)" -match '^[A-Z]$' } | ForEach-Object { [char]$_.DriveLetter })
    foreach ($l in $letters) {
        $locks += [VolLock]::Lock($l)
        Write-Host "Da khoa + dismount volume ${l}:"
    }

    $sector = $d.LogicalSectorSize
    $imgHash = (Get-FileHash -LiteralPath $ImagePath -Algorithm SHA256).Hash.ToLower()
    Write-Host "SHA-256 image : $imgHash"
    Write-Host ""
    Write-Host "DANG GHI - xoa dia #$DiskNumber ($($d.FriendlyName)) ..." -ForegroundColor Yellow

    $drive = "\\.\PhysicalDrive$DiskNumber"
    $buf = New-Object byte[] ($ChunkMiB * 1MB)
    $src = [System.IO.File]::OpenRead($ImagePath)
    $dst = [System.IO.FileStream]::new($drive, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::ReadWrite)
    $total = [long]0
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        while (($n = $src.Read($buf, 0, $buf.Length)) -gt 0) {
            $w = [int]([math]::Ceiling($n / $sector) * $sector)   # ghi theo boi so sector, phan du = 0
            if ($w -gt $n) { [Array]::Clear($buf, $n, $w - $n) }
            $dst.Write($buf, 0, $w)
            $total += $n
            if (($total % 256MB) -lt $buf.Length) {
                Write-Host ("  {0,7:N0} / {1:N0} MB  ({2:N1} MB/s)" -f ($total / 1MB), ($imgLen / 1MB), (($total / 1MB) / [math]::Max($sw.Elapsed.TotalSeconds, 0.1)))
            }
        }
        $dst.Flush($true)
    } finally {
        $src.Dispose()
    }

    Write-Host ("Ghi xong {0:N0} MB trong {1:N0}s. Doc lai de kiem tra ..." -f ($total / 1MB), $sw.Elapsed.TotalSeconds)

    # ---- DOC LAI + DOI CHIEU SHA-256 ----
    $sha = [Security.Cryptography.SHA256]::Create()
    $dst.Position = 0
    $left = [long]$imgLen
    $rbuf = New-Object byte[] ($ChunkMiB * 1MB)
    while ($left -gt 0) {
        $want = [int][math]::Min($left, $rbuf.Length)
        $req = [int]([math]::Ceiling($want / $sector) * $sector)   # doc theo boi so sector
        $got = $dst.Read($rbuf, 0, $req)
        if ($got -lt $want) { throw "Doc lai thieu: mong $want byte, duoc $got" }
        $null = $sha.TransformBlock($rbuf, 0, $want, $null, 0)
        $left -= $want
    }
    $null = $sha.TransformFinalBlock((New-Object byte[] 0), 0, 0)
    $readHash = ([BitConverter]::ToString($sha.Hash) -replace '-', '').ToLower()

    Write-Host "SHA-256 doc lai: $readHash"
    if ($readHash -eq $imgHash) {
        Write-Host "KET QUA: KHOP - the da duoc ghi dung." -ForegroundColor Green
    } else {
        Write-Host "KET QUA: KHONG KHOP - the co the loi, hay ghi lai." -ForegroundColor Red
    }
} finally {
    if ($dst) { $dst.Dispose() }
    foreach ($h in $locks) { $h.Dispose() }
    Update-Disk -Number $DiskNumber -ErrorAction SilentlyContinue
    Write-Host ""
    Write-Host "Phan vung sau khi ghi:"
    Get-Partition -DiskNumber $DiskNumber -ErrorAction SilentlyContinue |
        Format-Table PartitionNumber, DriveLetter, @{n = 'SizeMB'; e = { [math]::Round($_.Size / 1MB, 1) } }, Type -AutoSize | Out-String -Width 200 | Write-Host
}
