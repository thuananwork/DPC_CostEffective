# Vong 1: ASC so AMSC (Bible, FIFA, BMS1) + doi minsup (Bible). Vong 2, 3 lap lai. Chay: xem huong dan trong chat.
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$work = Join-Path $root 'cost_effective'
$java = 'C:\Program Files\Java\jdk-22\bin\java.exe'
if (-not (Test-Path $java)) { $java = (Get-Command java).Source }
$data = '..\data\processed\BIBLE_cost_binary_positive.txt'
$mem  = '..\tools\diag_memorylogger\classes'
$asc  = '..\tools\asc\classes'
foreach ($p in @($data, "$mem\ca\pfv\spmf\tools\MemoryLogger.class", "$asc\ca\pfv\spmf\algorithms\sequentialpatterns\cost\AlgoCEPM.class",
                 'target\classes\common\RunCEPBMemory.class', 'target\classes\common\RunCEPBStealing.class')) {
    if (-not (Test-Path (Join-Path $work $p))) { throw "Thieu file: $p" }
}
$out = Join-Path $root 'results\asc'
New-Item -ItemType Directory -Force $out | Out-Null
$csv = Join-Path $out ('asc_minsup_' + (Get-Date -Format 'HHmmss') + '.csv')
$total = 114
$script:failed = @{}
$script:n = 0

function Run-One($phase, $rep, $mode, $minsup, $maxcost, $bo = 'BIBLE') {
    $script:n++
    $file = switch ($bo) { 'BIBLE' { $data } 'FIFA' { '..\data\processed\FIFA_cost_binary_positive.txt' } 'BMS1' { '..\data\processed\BMS1_spmf_cost_binary_positive.txt' } }
    $key = "$bo|$mode|$minsup|$maxcost"
    if ($script:failed[$key]) { Write-Host "Bo qua (lan truoc khong xong): $key"; return }
    $desc = "$($script:n)/$total | $bo | $phase lan $rep | $mode | minsup $minsup | maxcost $maxcost"
    Set-Content (Join-Path $out 'progress.txt') "Dang chay $desc | bat dau $(Get-Date -Format HH:mm:ss)"
    Write-Host "Dang chay $desc"
    if ($mode -eq 'AMSC')     { $a = @('-Xmx24g','-cp',"$mem;target/classes",'common.RunCEPBMemory',$file,"$minsup","$maxcost",'-1000','1') }
    elseif ($mode -eq 'ASC')  { $a = @('-Xmx24g','-cp',"$asc;$mem;target/classes",'common.RunCEPBMemory',$file,"$minsup","$maxcost",'-1000','1') }
    else                      { $a = @('-Xmx24g','-cp','target/classes','common.RunCEPBStealing',$file,'-',"$minsup","$maxcost",'-1000','16','1') }
    $so = Join-Path $out 'last.stdout.txt'; $se = Join-Path $out 'last.stderr.txt'
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process -FilePath $java -ArgumentList $a -WorkingDirectory $work -NoNewWindow -PassThru -RedirectStandardOutput $so -RedirectStandardError $se
    $null = $p.Handle
    $done = $p.WaitForExit(1200000)
    if (-not $done) { Stop-Process -Id $p.Id -Force; $p.WaitForExit() }
    $sw.Stop()
    $text = Get-Content $so -Raw
    $pat = if ($text -match 'Pattern count\s*:\s*(\d+)') { $Matches[1] } else { '' }
    $can = if ($text -match 'Candidates\s*:\s*(\d+)') { $Matches[1] } else { '' }
    $status = if (-not $done) { 'TIMEOUT' } elseif ($p.ExitCode -ne 0 -or $pat -eq '') { 'LOI' } else { 'OK' }
    $sec = [Math]::Round($sw.Elapsed.TotalSeconds, 2)
    if ($status -ne 'OK') { $script:failed[$key] = $true }
    [pscustomobject]@{bo=$bo; phep=$phase; lan=$rep; che_do=$mode; minsup=$minsup; maxcost=$maxcost; giay=$sec; so_mau=$pat; so_ung_vien=$can; trang_thai=$status} |
        Export-Csv $csv -NoTypeInformation -Append
    Write-Host "   -> $status, $sec giay, $pat mau"
}

foreach ($rep in 1..3) {
    foreach ($c in 12,15,18,24,40) { Run-One 'ASC_vs_AMSC' $rep 'AMSC' 18 $c; Run-One 'ASC_vs_AMSC' $rep 'ASC' 18 $c }
    foreach ($m in 22,27,36,54)    { Run-One 'DOI_MINSUP' $rep 'AMSC' $m 40;  Run-One 'DOI_MINSUP' $rep 'CHIA_NHO_16' $m 40 }
    foreach ($c in 8,10,12,14,18)  { Run-One 'ASC_vs_AMSC' $rep 'AMSC' 560 $c 'FIFA'; Run-One 'ASC_vs_AMSC' $rep 'ASC' 560 $c 'FIFA' }
    foreach ($c in 22,24,26,27,28) { Run-One 'ASC_vs_AMSC' $rep 'AMSC' 20 $c 'BMS1';  Run-One 'ASC_vs_AMSC' $rep 'ASC' 20 $c 'BMS1' }
}
Set-Content (Join-Path $out 'progress.txt') "HOAN TAT $total/$total luc $(Get-Date -Format HH:mm:ss). File: $csv"
Write-Host "HOAN TAT. File ket qua: $csv"
