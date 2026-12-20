"""Profile CEPB roots and repeat the two variable benchmark groups on Windows."""
import csv
from fractions import Fraction
import json
from pathlib import Path
import statistics
import subprocess

from benchmark_cepb import exact_sd
from run_experiments import FIELDS, ROOT, metric, run_once

RAW = ROOT / "results" / "raw"
OUTPUT = RAW / "cepb_branch_diagnostics"
MISSING = "không đọc được"
TELEMETRY = [
    "powershell.exe", "-NoProfile", "-Command",
    "$cpu = Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation "
    "-Filter \"Name='_Total'\" -ErrorAction SilentlyContinue; "
    "[pscustomobject]@{frequency_mhz=$cpu.ProcessorFrequency} | ConvertTo-Json -Compress"
]


def record(log, line):
    print(line, file=log, flush=True)


def logged(commands, args, path, timeout=300):
    rendered = subprocess.list2cmdline(args)
    record(commands, rendered)
    with path.open("xb") as log:
        log.write((rendered + "\n").encode("utf-8"))
        log.flush()
        subprocess.run(args, cwd=ROOT / "cost_effective", stdout=log,
                       stderr=subprocess.STDOUT, check=True, timeout=timeout)
    return path.read_text(encoding="utf-8", errors="replace")


def profile(java, commands, summary, dataset, support, cost):
    profile_csv = OUTPUT / f"{dataset}_branches.csv"
    patterns = OUTPUT / f"{dataset}_patterns.txt"
    console = logged(commands, [java, "-Xmx6g", "-cp", "target/classes",
                     "common.RunCEPBParallel", str(dataset_path(dataset)), str(patterns),
                     str(support), str(cost), "-1000", "1", "1", str(profile_csv)],
                     OUTPUT / f"{dataset}_profile.log")
    phase2 = Fraction(metric(console, r"phase2_ms:\s*([\d.]+)"))
    with profile_csv.open(encoding="utf-8", newline="") as stream:
        branches = sorted(csv.DictReader(stream), key=lambda row: Fraction(row["branch_ms"]), reverse=True)
    longest = Fraction(branches[0]["branch_ms"])
    total = sum(Fraction(row["branch_ms"]) for row in branches)
    record(summary, f"\n## {dataset}\n")
    record(summary, f"Giai đoạn 2: {phase2} ms. Nhánh nặng nhất: {longest} ms. Tổng nhánh: {total} ms.\n")
    record(summary, "| Sự kiện | Support | Thời gian (ms) | % giai đoạn 2 |")
    record(summary, "|---|---:|---:|---:|")
    for row in branches[:10]:
        percent = 100 * Fraction(row["branch_ms"]) / phase2
        record(summary, f"| {row['event']} | {row['support']} | {row['branch_ms']} | {percent} |")
    for threads in (2, 4, 8):
        record(summary, f"- Cận dưới {threads} luồng: {max(longest, total / threads)} ms.")
    print(f"Profile {dataset}: {len(branches)} branches", flush=True)


def dataset_path(dataset):
    return ROOT / "data" / "processed" / f"{dataset}_cost_binary_positive.txt"


def frequency(commands):
    record(commands, subprocess.list2cmdline(TELEMETRY))
    try:
        response = subprocess.check_output(TELEMETRY, text=True, timeout=15,
                                           stderr=subprocess.DEVNULL)
        mhz = json.loads(response)["frequency_mhz"]
        return mhz if isinstance(mhz, (int, float)) and mhz > 0 else MISSING
    except (subprocess.SubprocessError, OSError, ValueError, KeyError):
        return MISSING


def main():
    OUTPUT.mkdir()
    csv_path = RAW / "cepb_benchmark_measurements.csv"
    with csv_path.open(encoding="utf-8", newline="") as stream:
        original = list(csv.DictReader(stream))
    probe_args = ["java", "-XshowSettings:properties", "-version"]
    probe = subprocess.check_output(probe_args, stderr=subprocess.STDOUT, text=True)
    home = metric(probe, r"^\s*java\.home\s*=\s*([^\r\n]+)").strip()
    java = str(Path(home) / "bin" / "java.exe")
    with (OUTPUT / "commands.txt").open("x", encoding="utf-8") as commands, (
        OUTPUT / "summary.md"
    ).open("x", encoding="utf-8") as summary, csv_path.open(
        "a", encoding="utf-8", newline=""
    ) as measurements, (OUTPUT / "cpu_telemetry.csv").open(
        "x", encoding="utf-8", newline=""
    ) as telemetry:
        record(commands, ".\\mvnw.cmd -q compile")
        record(commands, "python -B -u tools/scripts/diagnose_cepb.py")
        record(commands, subprocess.list2cmdline(probe_args))
        record(summary, "# Chẩn đoán CEPB")
        record(summary, "Thời gian và tỉ lệ được ghi dưới dạng chính xác. Tỉ lệ từng nhánh dùng tổng thời gian giai đoạn 2.")
        profile(java, commands, summary, "SIGN", 22, 30)
        profile(java, commands, summary, "FIFA", 1278, 100)
        memory = logged(commands, [java, "-Xmx6g", "-cp", "target/classes",
                                    "common.MemoryLoggerDiagnostic"], OUTPUT / "memory_logger.log")
        record(summary, "\n## MemoryLogger\n")
        for line in memory.splitlines()[1:]:
            phase, calls, nanos = line.split(",")
            record(summary, f"- {phase}, {calls} lần: {int(nanos)} ns.")
        def old_times(mode, threads):
            return [Fraction(row["time_seconds"]) for row in original
                    if row["dataset"] == "data/processed/SIGN_cost_binary_positive.txt"
                    and row["mode"] == mode and row["threads"] == str(threads)
                    and row["run"].isdigit() and row["status"] == "ok"]
        gap = statistics.mean(old_times("baseline", 1)) - statistics.mean(old_times("parallel", 1))
        record(summary, f"- Chênh lệch trung bình SIGN bản gốc và song song 1 luồng: {gap} giây.")
        record(summary, "\n## Đo bổ sung\n")
        record(summary, "Xung là tần số bộ xử lý tổng hợp lấy trước/sau lượt từ Win32_PerfFormattedData. Nhiệt độ CPU không đọc được bằng nguồn này.\n")
        record(summary, "| Bộ | Luồng | OK | TB (s) | Trung vị (s) | ĐLC mẫu (s) | Min (s) | Max (s) |")
        record(summary, "|---|---:|---:|---:|---:|---:|---:|---:|")
        csv_writer = csv.DictWriter(measurements, fieldnames=FIELDS)
        telemetry_writer = csv.writer(telemetry)
        telemetry_writer.writerow(("dataset", "threads", "run", "frequency_before_mhz",
                                   "frequency_after_mhz", "cpu_temperature"))
        for dataset, threads, support, cost in (("FIFA", 1, 1278, 100), ("SIGN", 2, 22, 30)):
            relative = dataset_path(dataset).relative_to(ROOT).as_posix()
            previous = [row for row in original if row["dataset"] == relative and
                        row["mode"] == "parallel" and row["threads"] == str(threads) and row["run"].isdigit()]
            assert [int(row["run"]) for row in previous] == list(range(1, 6))
            times = [Fraction(row["time_seconds"]) for row in previous if row["status"] == "ok"]
            group = OUTPUT / f"{dataset}_parallel_{threads}"
            group.mkdir()
            config = {"dataset": relative, "minsup": support, "maxcost": cost,
                      "minOccupancy": -1000, "-Xmx": "6g", "use_lower_bound": True,
                      "mode": "parallel", "threads": threads}
            for run_id in ("warmup", *range(6, 16)):
                before = frequency(commands)
                result = run_once(java, config, group, run_id, 300)
                with (group / f"{run_id}.log").open(encoding="utf-8") as log:
                    record(commands, subprocess.list2cmdline(json.loads(log.readline())))
                after = frequency(commands)
                telemetry_writer.writerow((dataset, threads, run_id, before, after, MISSING))
                telemetry.flush()
                if run_id != "warmup":
                    row = {**{key: value for key, value in config.items() if key in FIELDS}, **result,
                           "java_version": previous[0]["java_version"], "hostname": previous[0]["hostname"]}
                    csv_writer.writerow({key: value if value != "" else "chưa đo" for key, value in row.items()})
                    measurements.flush()
                    if result["status"] == "ok":
                        times.append(Fraction(result["time_seconds"]))
                print(f"{dataset} {run_id}: {result['status']} {result['time_seconds']} s", flush=True)
            record(summary, f"| {dataset} | {threads} | {len(times)}/15 | {statistics.mean(times)} | "
                   f"{statistics.median(times)} | {exact_sd(times)} | {min(times)} | {max(times)} |")


if __name__ == "__main__":
    main()
