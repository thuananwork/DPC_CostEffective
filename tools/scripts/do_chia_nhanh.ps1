# Do tung nhanh va ban chia nho nhanh nang. Chay trong thu muc cost_effective.
param([string]$Out = "..\results\raw\chia_nhanh")
$ErrorActionPreference = "Stop"
New-Item -ItemType Directory -Force $Out | Out-Null
$csv = Join-Path $Out "chia_nhanh.csv"
$prog = Join-Path $Out "progress.txt"
$D = "..\data\processed"
$sets = @(
  @{ bo="FIFA";  f="$D\FIFA_cost_binary_positive.txt";      s=560; c=18; cand=87124490 },
  @{ bo="BMS1";  f="$D\BMS1_spmf_cost_binary_positive.txt"; s=20;  c=28; cand=978005096 },
  @{ bo="BIBLE"; f="$D\BIBLE_cost_binary_positive.txt";     s=18;  c=40; cand=629294249 }
)
if (-not (Test-Path $csv)) { "pha,lan,bo,minsup,maxcost,ban,so_luong,wall_s,total_ms,so_mau,ung_vien,so_viec,trang_thai" | Set-Content -Encoding ASCII $csv }
$script:done = 0
$script:total = 11 + 3 + 9

function Pick([string]$text, [string]$pattern) {
  $m = [regex]::Match($text, $pattern)
  if ($m.Success) { return $m.Groups[1].Value } else { return "" }
}

function RunOne([string]$pha, [int]$lan, $x, [string]$ban, [int]$n) {
  $key = "{0},{1},{2},{3},{4},{5},{6}," -f $pha, $lan, $x.bo, $x.s, $x.c, $ban, $n
  $old = @(Get-Content $csv | Where-Object { $_.StartsWith($key) -and $_.EndsWith(",OK") })
  if ($old.Count -gt 0) { $script:done++; return ($old[-1] -split ",") }
  # doi RAM trong it nhat 24 GB, toi da 1 phut
  for ($i = 0; $i -lt 6; $i++) {
    $free = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB
    if ($free -ge 24) { break }
    Start-Sleep -Seconds 10
  }
  $name = "{0}_{1}_{2}_{3}_{4}" -f $pha, $lan, $x.bo, $ban, $n
  $log = Join-Path $Out "$name.log"
  $err = Join-Path $Out "$name.err"
  $a = @("-Xmx24g", "-cp", "target/classes")
  if ($ban -eq "SPLIT") {
    $a += @("common.RunCEPBStealing", $x.f, "-", $x.s, $x.c, "-1000", $n, "1")
  } else {
    $a += @("common.RunCEPBParallel", $x.f, "-", $x.s, $x.c, "-1000", $n, "1")
    if ($pha -eq "B") { $a += (Join-Path $Out ("nhanh_" + $x.bo + ".csv")) }
  }
  $t = [System.Diagnostics.Stopwatch]::StartNew()
  $p = Start-Process -FilePath "java" -ArgumentList $a -NoNewWindow -PassThru -RedirectStandardOutput $log -RedirectStandardError $err
  $null = $p.Handle
  $status = "OK"
  if (-not $p.WaitForExit(2400000)) { $p.Kill(); $p.WaitForExit(); $status = "TIMEOUT" }
  $t.Stop()
  $txt = [string](Get-Content $log -Raw)
  $etxt = [string](Get-Content $err -Raw)
  $cand = Pick $txt "Candidates: (\d+)"
  if ($status -eq "OK") {
    if ($etxt -match "OutOfMemoryError") { $status = "OOM" }
    elseif ($p.ExitCode -ne 0) { $status = "ERROR" }
    elseif ($cand -ne [string]$x.cand) { $status = "MISMATCH" }
  }
  $wall = $t.Elapsed.TotalSeconds.ToString("F3", [Globalization.CultureInfo]::InvariantCulture)
  $line = $key + (@($wall, (Pick $txt "Total time : (\d+)"), (Pick $txt "Pattern count : (\d+)"), $cand, (Pick $txt "Tasks: (\d+)"), $status) -join ",")
  Add-Content -Encoding ASCII $csv $line
  $script:done++
  "{0}|{1}|{2}|{3}" -f $script:done, $script:total, (Get-Date -Format s), $line | Add-Content -Encoding ASCII $prog
  Write-Host ("[{0}/{1}] {2}" -f $script:done, $script:total, $line)
  Start-Sleep -Seconds 5
  return ($line -split ",")
}

"START|" + (Get-Date -Format s) | Set-Content -Encoding ASCII $prog
# Pha R: do lai 11 luot FIFA bi nhieu trong dot final24
$fifa = $sets[0]
foreach ($n in 2, 4, 6, 8, 10, 12, 16) { $null = RunOne "R" 1 $fifa "PAR" $n }
foreach ($n in 8, 10, 12, 16) { $null = RunOne "R" 2 $fifa "PAR" $n }
# Pha B: thoi gian tung nhanh, 1 luong
foreach ($x in $sets) { $null = RunOne "B" 1 $x "PAR" 1 }
# Pha T: do thu 8 luong ban cu va ban moi, them ban moi 4 luong
$tang = 0
$loi = 0
foreach ($x in $sets) {
  $cu = RunOne "T" 1 $x "PAR" 8
  $moi = RunOne "T" 1 $x "SPLIT" 8
  $moi4 = RunOne "T" 1 $x "SPLIT" 4
  if ($moi[-1] -ne "OK" -or $moi4[-1] -ne "OK" -or $cu[-1] -ne "OK") { $loi++; continue }
  if ([double]::Parse($cu[7], [Globalization.CultureInfo]::InvariantCulture) / [double]::Parse($moi[7], [Globalization.CultureInfo]::InvariantCulture) -ge 1.15) { $tang++ }
}
if ($loi -gt 0 -or $tang -eq 0) {
  "STOP|loi=$loi|bo_nhanh_hon=$tang" | Add-Content -Encoding ASCII $prog
  Write-Host "DUNG: loi=$loi, so bo nhanh hon tu 15% tro len = $tang"
  exit 0
}
# Pha D: do chinh thuc, 3 vong, xen ke; moi vong co mot luot ban cu 8 luong de doi chieu
$script:total += 3 * 3 * 8
foreach ($r in 1..3) {
  foreach ($x in $sets) {
    $null = RunOne "D" $r $x "PAR" 8
    foreach ($n in 2, 4, 6, 8, 10, 12, 16) { $null = RunOne "D" $r $x "SPLIT" $n }
  }
}
"DONE|" + (Get-Date -Format s) | Add-Content -Encoding ASCII $prog
Write-Host "XONG"
