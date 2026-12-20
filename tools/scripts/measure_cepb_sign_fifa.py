"""Measure the fixed SIGN and FIFA CEPB workloads in separate JVMs."""
import csv
from datetime import datetime
from fractions import Fraction
import json
import platform
import subprocess
import sys

from benchmark_cepb import exact_sd, PHASES, RAW, write_row
from run_experiments import FIELDS, ROOT, metric, run_once

MISSING = "chưa đo"
DATASETS = (("SIGN", 22, 30), ("FIFA", 1278, 100))
MODES = (("baseline", 1), ("parallel", 1), ("parallel", 2), ("parallel", 4), ("parallel", 8))


def now():
    return datetime.now().astimezone().isoformat(timespec="seconds")


def compare(baseline, measured, group, commands):
    if baseline is None or measured is None:
        return MISSING
    command = [sys.executable, str(ROOT / "tools/scripts/compare_patterns.py"),
               str(baseline), str(measured)]
    rendered = subprocess.list2cmdline(command)
    print(rendered, file=commands, flush=True)
    result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    with (group / "comparison.log").open("xb") as stream:
        stream.write((rendered + "\n").encode("utf-8"))
        stream.write(result.stdout)
    output = result.stdout.decode("utf-8", errors="replace")
    print(output, flush=True)
    if result.returncode == 0:
        return "GIỐNG"
    return "KHÁC" if "KHÁC" in output.splitlines() else "lỗi so sánh"


def summarize(summary, name, support, cost, groups):
    def reference(key):
        value = groups.get(key)
        return value[2] if value and len(value[0]) == 5 and value[1] in ("mốc", "GIỐNG") else None

    baseline = reference(("baseline", 1))
    parallel_one = reference(("parallel", 1))
    for (mode, threads), (rows, verdict, mean, sd, memory, phases) in groups.items():
        def speedup(reference_mean):
            if verdict not in ("mốc", "GIỐNG") or reference_mean is None or not mean or len(rows) != 5:
                return MISSING
            return str(reference_mean / mean)

        print(f"| {name} | {support} | {cost} | {mode} | {threads} | {len(rows)}/5 | "
              f"{mean if mean is not None else MISSING} | {sd} | {speedup(parallel_one)} | "
              f"{speedup(baseline)} | {' | '.join(phases)} | {memory} | {verdict} |",
              file=summary, flush=True)


def main():
    started = now()
    probe_command = ["java", "-XshowSettings:properties", "-version"]
    probe = subprocess.check_output(probe_command, stderr=subprocess.STDOUT,
                                    text=True, errors="replace")
    home = metric(probe, r"^\s*java\.home\s*=\s*([^\r\n]+)").strip()
    version = metric(probe, r'^(.*version "[^"]+".*)$')
    java = str((ROOT / home) / "bin" / "java.exe")
    hardware_command = ["powershell.exe", "-NoProfile", "-Command",
        "$cpu = Get-CimInstance Win32_Processor; $pc = Get-CimInstance Win32_ComputerSystem; "
        "[pscustomobject]@{hostname=$pc.Name; cpu=$cpu.Name; cores=$cpu.NumberOfCores; "
        "logical=$cpu.NumberOfLogicalProcessors; ram_bytes=$pc.TotalPhysicalMemory} | ConvertTo-Json -Compress"]
    hardware = json.loads(subprocess.check_output(hardware_command, text=True))
    destination = RAW / "cepb_official_sign_fifa"
    destination.mkdir()
    csv_path = RAW / "cepb_benchmark_measurements.csv"
    with csv_path.open(encoding="utf-8", newline="") as stream:
        if list(csv.reader(stream)) != [list(FIELDS)]:
            raise RuntimeError("Expected the existing measurements CSV to contain only its header")

    with csv_path.open("a", newline="", encoding="utf-8") as measurements, (
        RAW / "benchmark_summary.md"
    ).open("a", encoding="utf-8") as summary, (
        RAW / "cepb_official_sign_fifa_commands.txt"
    ).open("x", encoding="utf-8") as commands:
        print("python -B -u tools/scripts/measure_cepb_sign_fifa.py", file=commands)
        print(subprocess.list2cmdline(probe_command), file=commands)
        print(subprocess.list2cmdline(hardware_command), file=commands, flush=True)
        print("\n## Đo chính thức SIGN và FIFA\n", file=summary)
        print(f"- Bắt đầu: {started}\n- Máy: {hardware['hostname']}\n- CPU: {hardware['cpu']}\n"
              f"- Nhân vật lý: {hardware['cores']}; luồng logic: {hardware['logical']}\n"
              f"- RAM: {hardware['ram_bytes']} byte\n- Java: {version}\n", file=summary)
        print("Mỗi nhóm có 1 lượt khởi động và 5 lượt đo, mỗi lượt một JVM. CSV lưu lượt "
              "khởi động với run=warmup. Thống kê dùng các lượt đo thành công. Độ lệch chuẩn "
              "mẫu và các tỉ lệ được ghi dạng chính xác. Tỉ lệ mỗi giai đoạn bằng trung bình "
              "của giai đoạn chia tổng trung bình ba giai đoạn. Speedup chỉ dùng nhóm đã "
              "xác minh tập mẫu và có đủ năm lượt đo thành công.\n", file=summary)
        print("| Bộ | minsup | maxcost | Kiểu | Luồng | Lượt OK | TB (s) | ĐLC mẫu (s) | "
              "Speedup vs SS1 | Speedup vs gốc | GĐ1 | GĐ2 | GĐ3 | TB đỉnh (MB) | So mẫu |",
              file=summary)
        print("|---|---:|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|",
              file=summary, flush=True)
        writer = csv.DictWriter(measurements, fieldnames=FIELDS)
        try:
            for name, support, cost in DATASETS:
                groups = {}
                baseline = None
                for mode, threads in MODES:
                    group = destination / f"{name}_{mode}_{threads}"
                    group.mkdir()
                    config = {"dataset": f"data/processed/{name}_cost_binary_positive.txt",
                              "minsup": support, "maxcost": cost, "minOccupancy": -1000,
                              "use_lower_bound": True, "-Xmx": "6g", "mode": mode,
                              "threads": threads}
                    rows = []
                    verdict = "mốc" if mode == "baseline" else MISSING
                    for run_id in ("warmup", 1, 2, 3, 4, 5):
                        result = run_once(java, config, group, run_id, 300)
                        with (group / f"{run_id}.log").open(encoding="utf-8") as log:
                            print(subprocess.list2cmdline(json.loads(log.readline())),
                                  file=commands, flush=True)
                        row = {**{key: value for key, value in config.items() if key in FIELDS},
                               **result, "java_version": version, "hostname": hardware["hostname"]}
                        row = {key: value if value != "" else MISSING for key, value in row.items()}
                        write_row(writer, measurements, row)
                        print(f"{group.name} {run_id}: {row['status']} {row['time_seconds']} s",
                              flush=True)
                        if run_id == 1:
                            output = group / "1_patterns.txt" if row["status"] == "ok" else None
                            if mode == "baseline":
                                baseline = output
                            else:
                                verdict = compare(baseline, output, group, commands)
                        if run_id != "warmup" and row["status"] == "ok":
                            rows.append(row)
                    times = [Fraction(row["time_seconds"]) for row in rows]
                    mean = sum(times) / len(times) if times else None
                    memory = [Fraction(row["peak_memory_mb"]) for row in rows
                              if row["peak_memory_mb"] != MISSING]
                    memory_mean = str(sum(memory) / len(memory)) if memory else MISSING
                    phases = [MISSING] * 3
                    if rows and all(row[phase] != MISSING for row in rows for phase in PHASES):
                        totals = [sum(Fraction(row[phase]) for row in rows) for phase in PHASES]
                        phases = [str(total / sum(totals)) for total in totals]
                    groups[(mode, threads)] = (rows, verdict, mean, exact_sd(times),
                                               memory_mean, phases)
                summarize(summary, name, support, cost, groups)
        finally:
            print(f"\nKết thúc: {now()}", file=summary, flush=True)


if __name__ == "__main__":
    main()
