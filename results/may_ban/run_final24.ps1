$ErrorActionPreference = 'Stop'
$root = 'D:\DPC_Project'
$workDir = Join-Path $root 'cost_effective'
$outDir = Join-Path $root 'results\final24'
$logDir = Join-Path $outDir 'logs'
$java = 'C:\Program Files\Java\jdk-22\bin\java.exe'
$csvPath = Join-Path $outDir 'final24.csv'
$progressPath = Join-Path $outDir 'progress_final24.txt'
$heartbeatPath = Join-Path $outDir 'heartbeat_final24.txt'
$finishedPath = Join-Path $outDir 'HOAN_TAT_FINAL24.txt'
$batchLog = Join-Path $outDir 'batch.log'
$utf8 = New-Object Text.UTF8Encoding($true)
$culture = [Globalization.CultureInfo]::InvariantCulture
$runId = Get-Date -Format 'yyyyMMdd_HHmmss_fff'
$columns = @('pha','lan','bo','minsup','maxcost','che_do','so_luong','heap','wall_s','so_mau','so_ung_vien','trang_thai','gc_ms','so_gc','gc_tren_wall','ram_java_max_gb','khop_ket_qua','ghi_chu')
$records = New-Object 'Collections.Generic.List[object]'
$doneKeys = New-Object 'Collections.Generic.HashSet[string]'
$rowByKey = @{}
$references = @{}
$mainPlan = @()
$schedule = @()
$activePath = Join-Path $outDir 'active_run.json'
$script:child = $null
$script:completed = 0
$script:activeDescription = 'chuẩn bị'
$script:activeStarted = Get-Date -Format o
$script:activeClock = $null
$script:lastDescription = '-'
$script:lastFinished = '-'
$script:lastHeartbeat = [DateTime]::MinValue
$batchLock = $null

function Get-ErrorText($record) {
    '{0} | dòng {1} | {2}' -f $record.Exception.Message,$record.InvocationInfo.ScriptLineNumber,$record.ScriptStackTrace
}
function Write-Batch([string]$text) {
    try { [IO.File]::AppendAllText($batchLog,(Get-Date -Format o) + ' ' + $text + [Environment]::NewLine,$utf8) } catch {}
}
function Write-Progress {
    param([switch]$Final)
    try {
        $percent = (100.0 * $script:completed / 228).ToString('0.##',$culture)
        $first = 'Đã xong {0}/228 ({1}%) - lượt cuối: {2} - {3}' -f $script:completed,$percent,$script:lastDescription,$script:lastFinished
        if ($Final) { $first = 'Đã xong 228/228 (100%)' }
        $second = 'Đang chạy: {0} - bắt đầu lúc {1}' -f $script:activeDescription,$script:activeStarted
        [IO.File]::WriteAllText($progressPath,$first + [Environment]::NewLine + $second + [Environment]::NewLine,$utf8)
    } catch { Write-Batch ('PROGRESS_ERROR ' + (Get-ErrorText $_)) }
}
function Write-Heartbeat {
    param([switch]$Force)
    try {
        $now = [DateTime]::UtcNow
        if (-not $Force -and ($now - $script:lastHeartbeat).TotalSeconds -lt 30) { return }
        $seconds = '0'
        if ($null -ne $script:activeClock) { $seconds = $script:activeClock.Elapsed.TotalSeconds.ToString('0.0',$culture) }
        $text = '{0} | đang chạy {1} | đã chạy {2} s | đã xong {3}/228' -f (Get-Date -Format o),$script:activeDescription,$seconds,$script:completed
        [IO.File]::WriteAllText($heartbeatPath,$text + [Environment]::NewLine,$utf8)
        $script:lastHeartbeat = $now
    } catch { Write-Batch ('HEARTBEAT_ERROR ' + (Get-ErrorText $_)) }
}
function Get-RunPlan {
    $datasets=@(
        [pscustomobject]@{bo='FIFA';minsup=560;costs=@(8,10,12,14,18);top=18;file='..\data\processed\FIFA_cost_binary_positive.txt'}
        [pscustomobject]@{bo='BMS1';minsup=20;costs=@(22,24,26,27,28);top=28;file='..\data\processed\BMS1_spmf_cost_binary_positive.txt'}
        [pscustomobject]@{bo='BIBLE';minsup=18;costs=@(12,15,18,24,40);top=40;file='..\data\processed\BIBLE_cost_binary_positive.txt'}
    )
    $position=0
    foreach ($d in $datasets) {
        foreach ($rep in @(1,2,3)) {
            foreach ($cost in $d.costs) {
                $modes=if ($rep -le 2) { @('SEQ_ORIG','SEQ','PAR2','PAR4') } else { @('SEQ','PAR2','PAR4') }
                foreach ($mode in $modes) {
                    $n=if ($mode -like 'PAR*') { [int]$mode.Substring(3) } else { 1 }
                    $position++
                    [pscustomobject]@{pha='A';lan=$rep;bo=$d.bo;minsup=$d.minsup;maxcost=$cost;che_do=$mode;so_luong=$n;file=$d.file;main_index=$position;after_main=$null}
                }
            }
        }
        foreach ($rep in @(1,2,3)) {
            foreach ($n in @(2,4,6,8,10,12,16)) {
                $position++
                [pscustomobject]@{pha='C';lan=$rep;bo=$d.bo;minsup=$d.minsup;maxcost=$d.top;che_do=('PAR'+$n);so_luong=$n;file=$d.file;main_index=$position;after_main=$null}
            }
        }
    }
}
function New-Sentinel([int]$number,[int]$after) {
    [pscustomobject]@{pha='S';lan=$number;bo='SIGN';minsup=9;maxcost=30;che_do='PAR4';so_luong=4;file='..\data\processed\SIGN_cost_binary_positive.txt';main_index=$null;after_main=$after}
}
function Get-Schedule($jobs) {
    $number=1
    New-Sentinel $number 0
    foreach ($job in $jobs) {
        $job
        if ($job.main_index % 10 -eq 0) { $number++; New-Sentinel $number $job.main_index }
    }
}
function Get-RunKey($row) {
    '{0}|{1}|{2}|{3}|{4}|{5}|{6}' -f $row.pha,$row.lan,$row.bo,$row.minsup,$row.maxcost,$row.che_do,$row.so_luong
}
function Get-ReferenceKey($row) {
    '{0}|{1}|{2}' -f $row.bo,$row.minsup,$row.maxcost
}
function Format-Run($job) {
    'pha {0}, lần {1}, {2}, minsup {3}, maxcost {4}, {5}, {6} luồng, heap 24g' -f $job.pha,$job.lan,$job.bo,$job.minsup,$job.maxcost,$job.che_do,$job.so_luong
}
function Get-JavaArguments($job,[string]$tag) {
    $base=@('-Xmx24g',('-Xlog:gc:file=../results/final24/logs/' + $tag + '.gc.log'),'-cp','target/classes')
    if ($job.che_do -eq 'SEQ') {
        $base[3]='"..\tools\diag_memorylogger\classes;target/classes"'
        $base + @('common.RunCEPBMemory',$job.file,[string]$job.minsup,[string]$job.maxcost,'-1000','1')
    } elseif ($job.che_do -eq 'SEQ_ORIG') {
        $base + @('common.RunCEPBMemory',$job.file,[string]$job.minsup,[string]$job.maxcost,'-1000','1')
    } elseif ($job.che_do -match '^PAR[1-9][0-9]*$' -and [int]$job.che_do.Substring(3) -eq $job.so_luong) {
        $base + @('common.RunCEPBParallel',$job.file,'-',[string]$job.minsup,[string]$job.maxcost,'-1000',[string]$job.so_luong,'1')
    } else { throw ('Unsupported mode/thread count: ' + $job.che_do + '/' + $job.so_luong) }
}
function New-Telemetry {
    [pscustomobject]@{
        maxWsBytes=$null;wsSamples=0;pageBeforeMb=$null;pageMaxMb=$null;pageLastMb=$null
        pageCountBefore=$null;pageActiveBefore=$null;pageLastActive=$null;pageSamples=0
    }
}
function Sample-Pagefile($state,[switch]$Before) {
    try {
        $pages = @(Get-CimInstance -ClassName Win32_PageFileUsage -OperationTimeoutSec 2 -ErrorAction Stop)
        $usedMb = 0.0
        foreach ($page in $pages) { $usedMb += [double]$page.CurrentUsage }
        $activeCount = @($pages | Where-Object { $_.CurrentUsage -gt 0 }).Count
        if ($Before) {
            $state.pageBeforeMb=$usedMb; $state.pageCountBefore=$pages.Count; $state.pageActiveBefore=$activeCount
        }
        $state.pageLastMb=$usedMb; $state.pageLastActive=$activeCount; $state.pageSamples++
        if ($null -eq $state.pageMaxMb -or $usedMb -gt $state.pageMaxMb) { $state.pageMaxMb=$usedMb }
    } catch { Write-Batch ('PAGEFILE_UNAVAILABLE ' + (Get-ErrorText $_)) }
}
function Read-FreeRam {
    try {
        Add-Type -AssemblyName Microsoft.VisualBasic
        return [double](New-Object Microsoft.VisualBasic.Devices.ComputerInfo).AvailablePhysicalMemory
    } catch { Write-Batch ('RAM_UNAVAILABLE ' + (Get-ErrorText $_)); return $null }
}
function Get-ForeignProcesses {
    try {
        Get-Process -ErrorAction Stop | Where-Object { $_.ProcessName -match '^(LeagueClient.*|League of Legends.*|Vanguard.*|vgc|vgtray|VALORANT.*|Zalo.*|chrome|msedge|Code)$' } | Select-Object -ExpandProperty ProcessName -Unique
    } catch { Write-Batch ('PROCESS_LIST_ERROR ' + (Get-ErrorText $_)) }
}
function Get-BusyProcesses {
    try {
        $before=@{}
        $clock=[Diagnostics.Stopwatch]::StartNew()
        foreach ($p in @(Get-Process -ErrorAction Stop)) {
            try { if ($p.SessionId -gt 0 -and $null -ne $p.CPU) { $before[$p.Id]=@{cpu=[double]$p.CPU;start=$p.StartTime.Ticks} } } catch {}
        }
        Start-Sleep -Seconds 1
        $elapsed=$clock.Elapsed.TotalSeconds
        foreach ($p in @(Get-Process -ErrorAction Stop)) {
            try {
                if ($p.SessionId -le 0 -or -not $before.ContainsKey($p.Id)) { continue }
                $old=$before[$p.Id]
                if ($p.StartTime.Ticks -ne $old.start) { continue }
                $percent=100.0*([double]$p.CPU-$old.cpu)/$elapsed/[Environment]::ProcessorCount
                if ($percent -gt 5) { '{0}(PID={1},CPU={2}%)' -f $p.ProcessName,$p.Id,$percent.ToString('0.0',$culture) }
            } catch {}
        }
    } catch { Write-Batch ('CPU_SAMPLE_ERROR ' + (Get-ErrorText $_)); 'NA' }
}
function Get-PreRunNotes($state,[bool]$Main) {
    $notes = New-Object 'Collections.Generic.List[string]'
    $freeBytes=Read-FreeRam
    if ($Main) {
        $seen=New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        $wait=[Diagnostics.Stopwatch]::StartNew()
        $baseDescription=$script:activeDescription
        try {
            while ($true) {
                $foreign=@(Get-ForeignProcesses)
                foreach ($name in $foreign) { [void]$seen.Add([string]$name) }
                $ramLow=($null -ne $freeBytes -and $freeBytes -lt 26GB)
                if ((-not $ramLow -and $foreign.Count -eq 0) -or $wait.Elapsed.TotalSeconds -ge 300) { break }
                $script:activeDescription=$baseDescription+' | chờ RAM/tiến trình, tối đa 5 phút'
                Write-Progress
                Write-Heartbeat
                try { Start-Sleep -Milliseconds ([int][Math]::Max(1,[Math]::Min(2000,300000-$wait.ElapsedMilliseconds))) } catch {}
                $freeBytes=Read-FreeRam
            }
            if ($wait.Elapsed.TotalSeconds -ge 1) { $notes.Add('cho_truoc_luot_s='+$wait.Elapsed.TotalSeconds.ToString('0.0',$culture)) }
            if ($ramLow) { $notes.Add('RAM THAP') }
            if ($seen.Count) { $notes.Add('TIEN TRINH LA: '+(($seen | Sort-Object) -join ', ')) }
            if ($foreign.Count) { $notes.Add('van_chay_sau_5_phut: '+($foreign -join ', ')) }
        } catch { $notes.Add('pre_run_wait=NA'); Write-Batch ('WAIT_ERROR '+(Get-ErrorText $_)) }
        finally { $script:activeDescription=$baseDescription }
        try {
            $busy=@(Get-BusyProcesses)
            if ($busy.Count) { $notes.Add('CPU>5%: '+($busy -join ', ')) } else { $notes.Add('CPU>5%: khong co') }
        } catch { $notes.Add('CPU_process=NA'); Write-Batch (Get-ErrorText $_) }
        $freeBytes=Read-FreeRam
        if ($null -ne $freeBytes -and $freeBytes -lt 26GB -and -not $notes.Contains('RAM THAP')) { $notes.Add('RAM THAP') }
    }
    if ($null -ne $freeBytes) { $notes.Add('RAM_trong_GB='+([double]$freeBytes/1GB).ToString('0.000',$culture)) }
    else { $notes.Add('RAM_trong_GB=NA') }
    Sample-Pagefile $state -Before
    return ($notes -join '; ')
}
function Sample-Telemetry($state,[string]$samplePath) {
    $wsGb = $null
    try {
        if ($null -ne $script:child -and -not $script:child.HasExited) {
            $script:child.Refresh()
            $bytes = [long]$script:child.WorkingSet64
            $state.wsSamples++
            if ($null -eq $state.maxWsBytes -or $bytes -gt $state.maxWsBytes) { $state.maxWsBytes=$bytes }
            $wsGb=([double]$bytes / 1GB).ToString('0.000000',$culture)
        }
    } catch { Write-Batch ('JAVA_RAM_SAMPLE_ERROR ' + (Get-ErrorText $_)) }
    Sample-Pagefile $state
    try {
        [pscustomobject][ordered]@{
            gio=(Get-Date -Format o);elapsed_s=$script:activeClock.Elapsed.TotalSeconds.ToString('0.000',$culture)
            java_ws_gb=$wsGb;pagefile_used_mb=$state.pageLastMb;pagefile_active_count=$state.pageLastActive
        } | Export-Csv -LiteralPath $samplePath -NoTypeInformation -Append -Encoding UTF8
    } catch { Write-Batch ('SAMPLE_LOG_ERROR ' + (Get-ErrorText $_)) }
}
function Add-TelemetryNotes($row,$state) {
    if ($null -ne $state.maxWsBytes) { $row.ram_java_max_gb=([double]$state.maxWsBytes / 1GB).ToString('0.000000',$culture) }
    $row.ghi_chu += '; java_ws_samples=' + $state.wsSamples + '; java_ws_sample_interval_s=15'
    if ($state.pageSamples -gt 0) {
        $row.ghi_chu += '; pagefile_count_before=' + $state.pageCountBefore + '; pagefile_active_before=' + $state.pageActiveBefore
        $row.ghi_chu += '; pagefile_used_before_MB=' + $state.pageBeforeMb + '; pagefile_used_max_MB=' + $state.pageMaxMb
        $row.ghi_chu += '; pagefile_used_last_MB=' + $state.pageLastMb + '; pagefile_active_last=' + $state.pageLastActive + '; pagefile_samples=' + $state.pageSamples
    } else { $row.ghi_chu += '; pagefile=NA' }
}
function New-ResultRow($job) {
    [pscustomobject][ordered]@{
        pha=$job.pha;lan=$job.lan;bo=$job.bo;minsup=$job.minsup;maxcost=$job.maxcost;che_do=$job.che_do;so_luong=$job.so_luong;heap='24g';wall_s=$null
        so_mau=$null;so_ung_vien=$null;trang_thai=$null;gc_ms=$null;so_gc=$null
        gc_tren_wall=$null;ram_java_max_gb=$null;khop_ket_qua='KHONG KHOP';ghi_chu=''
    }
}
function Complete-ResultRow($row,[double]$wall,[string]$stdout,[string]$stderr,[string]$gcText,$exitCode,[bool]$timedOut,[string]$runError) {
    $row.wall_s=$wall.ToString('0.000000',$culture)
    try {
        if ($stdout -match 'Pattern count\s*:\s*(\d+)') { $row.so_mau=[long]$Matches[1] }
        if ($stdout -match 'Candidates\s*:\s*(\d+)') { $row.so_ung_vien=[long]$Matches[1] }
    } catch { Write-Batch ('STATISTICS_ERROR ' + (Get-ErrorText $_)) }
    try {
        if (-not [string]::IsNullOrWhiteSpace($gcText)) {
            $gcMs=0.0
            foreach ($match in [regex]::Matches($gcText,'(?m)^.*\bPause\b.*?\s([0-9.]+)ms\s*$')) { $gcMs += [double]::Parse($match.Groups[1].Value,$culture) }
            $row.gc_ms=$gcMs.ToString('0.000',$culture)
            $row.so_gc=@([regex]::Matches($gcText,'GC\((\d+)\)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique).Count
            if ($wall -gt 0) { $row.gc_tren_wall=($gcMs / ($wall * 1000)).ToString('0.000000000',$culture) }
        } else { $row.ghi_chu += '; GC log unavailable or empty' }
    } catch { Write-Batch ('GC_PARSE_ERROR ' + (Get-ErrorText $_)) }
    if ($timedOut) { $row.trang_thai='TIMEOUT'; $row.ghi_chu += '; Cap 2400 s' }
    elseif (($stdout + $stderr) -match 'OutOfMemoryError|Could not reserve enough space|Native memory allocation.*failed|insufficient memory for the Java Runtime') {
        $row.trang_thai='OOM'; $row.ghi_chu += '; Java memory allocation failure'
    } elseif ($runError) { $row.trang_thai='LOI_SCRIPT'; $row.ghi_chu+='; '+$runError }
    elseif ($null -eq $exitCode -or $exitCode -ne 0) { $row.trang_thai='LOI_JAVA'; $row.ghi_chu+='; Java exit code='+$exitCode }
    elseif ($null -eq $row.so_mau -or $null -eq $row.so_ung_vien) { $row.trang_thai='LOI_THONG_KE'; $row.ghi_chu+='; Missing pattern/candidate statistics' }
    else { $row.trang_thai='OK' }
}
function Set-Comparison($row) {
    $row.khop_ket_qua='KHONG KHOP'
    if ($row.pha -eq 'S') {
        $ref=[pscustomobject]@{trang_thai='OK';so_mau=9054635L;so_ung_vien=453037112L}
    } else {
        $key=Get-ReferenceKey $row
        if (-not $references.ContainsKey($key)) { $references[$key]=$row }
        $ref=$references[$key]
    }
    if ($row.trang_thai -eq 'OK' -and $ref.trang_thai -eq 'OK' -and $null -ne $row.so_mau -and $null -ne $row.so_ung_vien -and
        -not [string]::IsNullOrWhiteSpace([string]$ref.so_mau) -and -not [string]::IsNullOrWhiteSpace([string]$ref.so_ung_vien)) {
        if ([long]$row.so_mau -eq [long]$ref.so_mau -and [long]$row.so_ung_vien -eq [long]$ref.so_ung_vien) { $row.khop_ket_qua='khop' }
    }
}
function Stop-OwnedJava {
    if ($null -eq $script:child -or $script:child.HasExited) { return }
    # The detached runner alone owns this handle. Never kill by image name.
    $ownedId=$script:child.Id
    try {
        $text=& "$env:SystemRoot\System32\taskkill.exe" /PID $ownedId /T /F 2>&1 | Out-String
        Write-Batch ('TASKKILL PID={0} exit={1} {2}' -f $ownedId,$LASTEXITCODE,$text.Trim())
    } catch { Write-Batch ('TASKKILL_ERROR ' + (Get-ErrorText $_)) }
    if (-not $script:child.WaitForExit(10000)) { throw "Owned Java PID=$ownedId still alive; refusing overlapping JVMs" }
}
function Invoke-Measurement($job,$state,[string]$notes) {
    $row=New-ResultRow $job
    $row.ghi_chu=$notes
    $tag='final24_{0}_r{1}_{2}_s{3}_c{4}_{5}_{6}' -f $job.pha,$job.lan,$job.bo,$job.minsup,$job.maxcost,$job.che_do,$runId
    $stdoutPath=Join-Path $logDir ($tag + '.stdout.log')
    $stderrPath=Join-Path $logDir ($tag + '.stderr.log')
    $gcPath=Join-Path $logDir ($tag + '.gc.log')
    $samplePath=Join-Path $logDir ($tag + '.samples.csv')
    $row.ghi_chu += '; logs/' + $tag + '.*'
    $javaArgs=@(Get-JavaArguments $job $tag)
    $exitCode=$null; $timedOut=$false; $runError=''; $wall=0.0
    try {
        try { [IO.File]::WriteAllText((Join-Path $logDir ($tag + '.command.txt')),(Get-Date -Format o) + [Environment]::NewLine + '"' + $java + '" ' + ($javaArgs -join ' ') + [Environment]::NewLine,$utf8) } catch { Write-Batch ('COMMAND_LOG_ERROR ' + (Get-ErrorText $_)) }
        $script:activeStarted=Get-Date -Format o
        Write-Progress
        $script:activeClock=[Diagnostics.Stopwatch]::StartNew()
        $script:child=Start-Process -FilePath $java -ArgumentList $javaArgs -WorkingDirectory $workDir -WindowStyle Hidden -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath -PassThru
        [void]$script:child.Handle
        Save-ActiveRun $job $tag
        Write-Batch ('BEGIN PID=' + $script:child.Id + ' ' + $tag)
        Write-Heartbeat -Force
        Sample-Telemetry $state $samplePath
        $nextSampleMs=15000L
        while (-not $script:child.HasExited) {
            $remainingMs=2400000 - $script:activeClock.ElapsedMilliseconds
            if ($remainingMs -le 0) { $timedOut=$true; break }
            if ($script:child.WaitForExit([int][Math]::Min(1000,$remainingMs))) { break }
            Write-Heartbeat
            if ($script:activeClock.ElapsedMilliseconds -ge $nextSampleMs -and $script:activeClock.ElapsedMilliseconds -lt 2400000) {
                Sample-Telemetry $state $samplePath
                $nextSampleMs=([long][Math]::Floor($script:activeClock.ElapsedMilliseconds / 15000.0) + 1) * 15000L
            }
        }
        if ($timedOut) { Stop-OwnedJava }
        $exitCode=$script:child.ExitCode
    } catch { $runError=Get-ErrorText $_; Write-Batch ('RUN_ERROR ' + $tag + ' ' + $runError) }
    finally {
        Stop-OwnedJava
        if ($null -ne $script:activeClock) { $script:activeClock.Stop(); $wall=$script:activeClock.Elapsed.TotalSeconds }
        if ($null -ne $script:child) {
            try { $script:child.Dispose() } catch { Write-Batch ('DISPOSE_ERROR ' + (Get-ErrorText $_)) }
            $script:child=$null
        }
    }
    Sample-Pagefile $state
    $stdout=''; $stderr=''; $gcText=''
    try { $stdout=[IO.File]::ReadAllText($stdoutPath) } catch { Write-Batch ('STDOUT_READ_ERROR ' + (Get-ErrorText $_)) }
    try { $stderr=[IO.File]::ReadAllText($stderrPath) } catch { Write-Batch ('STDERR_READ_ERROR ' + (Get-ErrorText $_)) }
    try { $gcText=[IO.File]::ReadAllText($gcPath) } catch { Write-Batch ('GC_READ_ERROR ' + (Get-ErrorText $_)) }
    Complete-ResultRow $row $wall $stdout $stderr $gcText $exitCode $timedOut $runError
    try { Set-Comparison $row } catch { Write-Batch ('COMPARISON_ERROR ' + (Get-ErrorText $_)) }
    try { Add-TelemetryNotes $row $state } catch { Write-Batch ('TELEMETRY_NOTES_ERROR ' + (Get-ErrorText $_)) }
    try { Write-Batch ('END ' + $tag + ' ' + ($row | ConvertTo-Json -Compress)) } catch {}
    return $row
}
function Save-CsvRecords {
    $temp=$csvPath + '.write.tmp'
    for ($attempt=0; $attempt -lt 3; $attempt++) {
        try {
            $records.ToArray() | Select-Object $columns | Export-Csv -LiteralPath $temp -NoTypeInformation -Encoding UTF8
            [IO.File]::Replace($temp,$csvPath,[NullString]::Value)
            return
        } catch {
            if ($attempt -eq 2) { throw }
            try { Start-Sleep -Milliseconds 250 } catch {}
        }
    }
}
function Save-ActiveRun($job,[string]$tag) {
    try {
        $info=[ordered]@{pid=$script:child.Id;start_utc_ticks=[string]$script:child.StartTime.ToUniversalTime().Ticks;java=$java;key=(Get-RunKey $job);tag=$tag;started_at=(Get-Date -Format o)}
        [IO.File]::WriteAllText(($activePath+'.tmp'),($info | ConvertTo-Json -Compress),$utf8)
        Move-Item -LiteralPath ($activePath+'.tmp') -Destination $activePath -Force
    } catch { Write-Batch ('ACTIVE_STATE_WRITE_ERROR '+(Get-ErrorText $_)) }
}
function Clear-ActiveRun {
    try { if (Test-Path -LiteralPath $activePath) { Remove-Item -LiteralPath $activePath -ErrorAction Stop } } catch { Write-Batch ('ACTIVE_STATE_CLEAR_ERROR '+(Get-ErrorText $_)) }
}
function Recover-PreviousJava {
    if (-not (Test-Path -LiteralPath $activePath)) { return }
    $info=[IO.File]::ReadAllText($activePath) | ConvertFrom-Json
    try { $candidate=Get-Process -Id ([int]$info.pid) -ErrorAction Stop }
    catch [Microsoft.PowerShell.Commands.ProcessCommandException] { Clear-ActiveRun; return }
    [void]$candidate.Handle
    try {
        if ($candidate.ProcessName -eq 'java' -and $candidate.Path -eq $java -and
            [string]$candidate.StartTime.ToUniversalTime().Ticks -eq [string]$info.start_utc_ticks -and $info.java -eq $java) {
            Write-Batch ('RECOVER_OWNED_JVM PID='+$candidate.Id+' key='+$info.key+'; missing CSV row will be rerun')
            $script:child=$candidate
            Stop-OwnedJava
        } else { Write-Batch ('STALE_ACTIVE_PID '+$info.pid+'; identity differs; process left untouched') }
    } finally { try { $candidate.Dispose() } catch {}; $script:child=$null }
    Clear-ActiveRun
}
function Import-ExistingRecords {
    $header=($columns | ForEach-Object { '"'+$_+'"' }) -join ','
    if (-not (Test-Path -LiteralPath $csvPath)) {
        [IO.File]::WriteAllText($csvPath,$header+[Environment]::NewLine,$utf8)
        return
    }
    if ((Get-Content -LiteralPath $csvPath -TotalCount 1 -Encoding UTF8) -cne $header) { throw 'Existing CSV header differs from final24 schema' }
    $allowed=@{}
    foreach ($job in $schedule) { $allowed[(Get-RunKey $job)]=$job }
    $existing=@(Import-Csv -LiteralPath $csvPath)
    foreach ($row in $existing) {
        $key=Get-RunKey $row
        if (-not $allowed.ContainsKey($key) -or $doneKeys.Contains($key)) { throw ('Unknown or duplicate CSV run key: '+$key) }
        if ($row.heap -ne '24g' -or $row.trang_thai -notin @('OK','OOM','TIMEOUT','LOI_SCRIPT','LOI_JAVA','LOI_THONG_KE')) { throw ('Invalid existing result: '+$key) }
        $wall=[double]::Parse([string]$row.wall_s,$culture)
        if ($wall -lt 0 -or [double]::IsNaN($wall) -or [double]::IsInfinity($wall)) { throw ('Invalid existing wall_s: '+$key) }
        $records.Add($row); $rowByKey[$key]=$row; [void]$doneKeys.Add($key)
        if ($row.pha -ne 'S') {
            $referenceKey=Get-ReferenceKey $row
            if (-not $references.ContainsKey($referenceKey)) { $references[$referenceKey]=$row }
        }
    }
    if ($existing.Count) {
        try { [IO.File]::Copy($csvPath,(Join-Path $logDir ('final24.before_resume_'+$runId+'.csv')),$false) }
        catch { Write-Batch ('RESUME_BACKUP_ERROR '+(Get-ErrorText $_)) }
        $script:lastDescription=Format-Run $existing[-1]
        try { $script:lastFinished=(Get-Item -LiteralPath $csvPath).LastWriteTime.ToString('o') }
        catch { $script:lastFinished='-'; Write-Batch (Get-ErrorText $_) }
    }
    $script:completed=@($records | Where-Object pha -ne 'S').Count
}
function Set-SentinelNotes($row) {
    $seconds=[double]::Parse([string]$row.wall_s,$culture)
    if ($row.trang_thai -ne 'OK' -or $seconds -lt 24.7 -or $seconds -gt 33.4) { $row.ghi_chu='NGHI NHIEU' }
    else { $row.ghi_chu='lech '+(100.0*($seconds-29.0)/29.0).ToString('0.00',$culture)+'% so voi 29 giay; '+$row.ghi_chu }
}
function Repair-SentinelFlags {
    foreach ($sentinel in @($schedule | Where-Object pha -eq 'S')) {
        $key=Get-RunKey $sentinel
        if (-not $rowByKey.ContainsKey($key) -or $rowByKey[$key].ghi_chu -ne 'NGHI NHIEU' -or $sentinel.after_main -eq 0) { continue }
        # Use main positions, not the last ten CSV rows (which include sentinels).
        for ($index=[Math]::Max(0,$sentinel.after_main-10); $index -lt $sentinel.after_main; $index++) {
            $mainKey=Get-RunKey $mainPlan[$index]
            if ($rowByKey.ContainsKey($mainKey)) {
                $main=$rowByKey[$mainKey]
                if ($main.ghi_chu -notmatch '(^|; )NGHI NHIEU(;|$)') {
                    $main.ghi_chu=(@($main.ghi_chu,'NGHI NHIEU') | Where-Object { $_ }) -join '; '
                }
            }
        }
    }
}
function Invoke-ScheduledRun($job) {
    $key=Get-RunKey $job
    $script:activeDescription=Format-Run $job
    $script:activeStarted=Get-Date -Format o
    $script:activeClock=[Diagnostics.Stopwatch]::StartNew()
    Write-Progress
    Write-Heartbeat -Force
    $state=New-Telemetry
    $notes=''
    try { $notes=Get-PreRunNotes $state ($job.pha -ne 'S') }
    catch { $notes='pre_run=NA'; Write-Batch ('PRE_RUN_ERROR '+(Get-ErrorText $_)) }
    try { $row=Invoke-Measurement $job $state $notes }
    catch {
        # Continue after run errors, but never overlap a JVM we could not stop.
        $message=Get-ErrorText $_
        Stop-OwnedJava
        $row=New-ResultRow $job
        $row.trang_thai='LOI_SCRIPT'
        $wall=if ($null -ne $script:activeClock) { $script:activeClock.Elapsed.TotalSeconds } else { 0.0 }
        $row.wall_s=$wall.ToString('0.000000',$culture)
        $row.ghi_chu=$notes+'; '+$message
        try { Add-TelemetryNotes $row $state } catch {}
        Write-Batch ('SCHEDULED_RUN_ERROR '+$key+' '+$message)
    }
    try { Set-Comparison $row } catch { Write-Batch ('COMPARISON_ERROR '+(Get-ErrorText $_)) }
    if ($job.pha -eq 'S') { Set-SentinelNotes $row }
    $records.Add($row); $rowByKey[$key]=$row; [void]$doneKeys.Add($key)
    Repair-SentinelFlags
    Save-CsvRecords
    Clear-ActiveRun
    if ($job.pha -ne 'S') { $script:completed++ }
    $script:lastDescription=Format-Run $job
    $script:lastFinished=Get-Date -Format o
    $script:activeDescription='chuẩn bị lượt tiếp theo'
    $script:activeStarted='-'
    $script:activeClock=$null
    Write-Progress
    Write-Heartbeat -Force
}
function Invoke-FinalPlan {
    foreach ($job in $schedule) {
        if (-not $doneKeys.Contains((Get-RunKey $job))) { Invoke-ScheduledRun $job }
    }
}

try {
    [void][IO.Directory]::CreateDirectory($logDir)
    $batchLock=[IO.File]::Open((Join-Path $outDir 'run.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    $mainPlan=@(Get-RunPlan)
    $schedule=@(Get-Schedule $mainPlan)
    if ($mainPlan.Count -ne 228 -or $schedule.Count -ne 251) { throw 'Expected 228 main runs and 23 sentinels' }
    $uniqueKeys=@($schedule | ForEach-Object { Get-RunKey $_ } | Sort-Object -Unique)
    if ($uniqueKeys.Count -ne 251) { throw 'Duplicate scheduled keys' }
    foreach ($required in @($java,(Join-Path $workDir 'target\classes\common\RunCEPBMemory.class'),(Join-Path $workDir 'target\classes\common\RunCEPBParallel.class'),(Join-Path $root 'tools\diag_memorylogger\classes\ca\pfv\spmf\tools\MemoryLogger.class'))) {
        if (-not (Test-Path -LiteralPath $required)) { throw "Missing required file: $required" }
    }
    foreach ($job in $schedule) { if (-not (Test-Path -LiteralPath (Join-Path $workDir $job.file))) { throw ('Missing dataset: ' + $job.file) } }
    Import-ExistingRecords
    Recover-PreviousJava
    Repair-SentinelFlags
    if ($records.Count) { Save-CsvRecords }
    if ($script:completed -lt 228 -and (Test-Path -LiteralPath $finishedPath)) { try { Remove-Item -LiteralPath $finishedPath -ErrorAction Stop } catch { Write-Batch (Get-ErrorText $_) } }
    try { [IO.File]::WriteAllText((Join-Path $outDir 'launched_at.txt'),(Get-Date -Format o) + ' | script PID=' + $PID + [Environment]::NewLine,$utf8) } catch { Write-Batch (Get-ErrorText $_) }
    Write-Batch ('START/RESUME main_done='+$script:completed+'/228; saved_rows='+$records.Count+'/251')
    Invoke-FinalPlan
    if ($script:completed -ne 228 -or $doneKeys.Count -ne 251) { throw "Incomplete run count: $script:completed/228; rows=$($doneKeys.Count)/251" }
    $script:activeDescription='không còn lượt'
    $script:activeStarted='-'
    Write-Progress -Final
    try { [IO.File]::WriteAllText($heartbeatPath,(Get-Date -Format o) + ' | Đã xong 228/228 (100%)' + [Environment]::NewLine,$utf8) } catch { Write-Batch (Get-ErrorText $_) }
    [IO.File]::WriteAllText($finishedPath,'Đã xong 228/228 (100%)' + [Environment]::NewLine + (Get-Date -Format o) + [Environment]::NewLine,$utf8)
    Write-Batch 'COMPLETE 228/228'
} catch {
    $fatal='LOI: ' + (Get-ErrorText $_)
    Write-Batch $fatal
    try { [void][IO.Directory]::CreateDirectory($outDir) } catch {}
    try { [IO.File]::WriteAllText($progressPath,$fatal + [Environment]::NewLine,$utf8) } catch {}
    try { [IO.File]::WriteAllText($heartbeatPath,(Get-Date -Format o) + ' | ' + $fatal + [Environment]::NewLine,$utf8) } catch {}
    try { [IO.File]::WriteAllText((Join-Path $outDir 'LOI.txt'),$fatal + [Environment]::NewLine,$utf8) } catch {}
    exit 1
} finally {
    try { Stop-OwnedJava } catch { Write-Batch ('CLEANUP_ERROR ' + (Get-ErrorText $_)) }
    try { if ($null -ne $script:child) { $script:child.Dispose() } } catch {}
    try { if ($null -ne $batchLock) { $batchLock.Dispose() } } catch {}
}
