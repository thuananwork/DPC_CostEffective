"""Find CEPB workloads, verify their outputs, and benchmark in separate JVMs."""
import csv
from fractions import Fraction
import math
import platform
import subprocess
import sys

from run_experiments import FIELDS, ROOT, metric, run_once

RAW = ROOT / "results" / "raw"
DATASETS = (("SIGN", 365, 30), ("FIFA", 10225, 100),
            ("BMS1_spmf", 29800, 100), ("BIBLE", 18184, 50))
PHASES = ("phase1_ms", "phase2_ms", "phase3_ms")


def write_row(writer, stream, row):
    writer.writerow(row)
    stream.flush()


def exact_sd(values):
    if len(values) < 2:
        return "chưa đo"
    mean = sum(values) / len(values)
    variance = sum((value - mean) ** 2 for value in values) / (len(values) - 1)
    numerator = math.isqrt(variance.numerator)
    denominator = math.isqrt(variance.denominator)
    if numerator ** 2 == variance.numerator and denominator ** 2 == variance.denominator:
        return str(Fraction(numerator, denominator))
    return f"√({variance})"


def verify(baseline, output, log):
    command = [sys.executable, str(ROOT / "tools/scripts/compare_patterns.py"),
               str(baseline), str(output)]
    print(subprocess.list2cmdline(command), flush=True)
    result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    with log.open("xb") as stream:
        stream.write((subprocess.list2cmdline(command) + "\n").encode("utf-8"))
        stream.write(result.stdout)
    if result.returncode:
        print(result.stdout.decode("utf-8", errors="replace"), flush=True)
        raise RuntimeError(f"Comparison failed. See {log}")
    print("GIỐNG", flush=True)


def main():
    probe = subprocess.check_output(["java", "-XshowSettings:properties", "-version"],
                                    stderr=subprocess.STDOUT, text=True, errors="replace")
    home = metric(probe, r"^\s*java\.home\s*=\s*([^\r\n]+)").strip()
    version = metric(probe, r'^(.*version "[^"]+".*)$')
    java = str((ROOT / home) / "bin" / ("java.exe" if platform.system() == "Windows" else "java"))
    directory = RAW / "cepb_official_benchmark"
    directory.mkdir()
    selected = []
    with (RAW / "cepb_benchmark_scan.csv").open("x", newline="", encoding="utf-8") as scan, (
        RAW / "cepb_benchmark_measurements.csv"
    ).open("x", newline="", encoding="utf-8") as measurements, (
        RAW / "benchmark_summary.md"
    ).open("x", encoding="utf-8") as summary:
        scan_writer = csv.DictWriter(scan, fieldnames=FIELDS)
        measure_writer = csv.DictWriter(measurements, fieldnames=FIELDS)
        scan_writer.writeheader()
        measure_writer.writeheader()
        def record(line):
            print(line, file=summary, flush=True)

        def run(config, group, run_id, writer=None, stream=None):
            result = run_once(java, config, group, run_id, 300)
            row = {**{key: value for key, value in config.items() if key in FIELDS},
                   **result, "java_version": version, "hostname": platform.node()}
            if writer is not None:
                write_row(writer, stream, row)
            print(f"{config['dataset']} {config['minsup']} {run_id}: "
                  f"{row['status']} {row['time_seconds'] or 'chưa đo'} s", flush=True)
            return row

        record("# Benchmark CEPB\n")
        record("Ngưỡng bắt đầu bằng số chuỗi dương, sau đó chia hai và làm tròn xuống. "
               "Thời gian và bộ nhớ lấy từ chương trình. Tỉ lệ các giai đoạn dùng tổng "
               "thời gian đo của ba giai đoạn qua 5 lượt. Độ lệch chuẩn mẫu, phân số "
               "và căn thức được giữ chính xác.\n")
        try:
            for name, count, cost in DATASETS:
                group = directory / f"scan_{name}"
                group.mkdir()
                support = count
                run_number = 0
                while support >= 1:
                    config = {"dataset": f"data/processed/{name}_cost_binary_positive.txt",
                              "minsup": support, "maxcost": cost, "minOccupancy": -1000,
                              "use_lower_bound": True, "-Xmx": "6g"}
                    run_number += 1
                    result = run(config, group, run_number, scan_writer, scan)
                    if result["status"] == "oom":
                        raise RuntimeError(f"{name}: hết bộ nhớ tại minsup={support}")
                    if result["status"] == "timeout":
                        record(f"- {name}: dừng quét tại minsup={support}, quá 300 giây.")
                        break
                    elapsed = Fraction(result["time_seconds"])
                    if 10 <= elapsed <= 60:
                        selected.append((name, config))
                        record(f"- {name}: chọn minsup={support}, maxcost={cost}, "
                               f"baseline quét {result['time_seconds']} giây.")
                        break
                    if elapsed > 120:
                        record(f"- {name}: dừng quét tại minsup={support}, vượt 120 giây.")
                        break
                    support //= 2
                if support == 0:
                    record(f"- {name}: hết dãy minsup; chưa có cấu hình 10–60 giây.")

            record("\n| Bộ | minsup | maxcost | Kiểu | Luồng | Trung bình (s) | ĐLC mẫu (s) | Speedup vs song song 1 | Speedup vs gốc | GĐ1 | GĐ2 | GĐ3 |")
            record("|---|---:|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|")
            for name, config in selected:
                groups = []
                baseline = None
                for mode, threads in (("baseline", 1), ("parallel", 1), ("parallel", 2),
                                      ("parallel", 4), ("parallel", 8)):
                    settings = {**config, "mode": mode, "threads": threads}
                    group = directory / f"{name}_{mode}_{threads}"
                    group.mkdir()
                    warmup = run(settings, group, "warmup")
                    if warmup["status"] != "ok":
                        raise RuntimeError(f"{group.name} warmup: {warmup['status']}")
                    if mode == "baseline":
                        baseline = group / "warmup_patterns.txt"
                    else:
                        verify(baseline, group / "warmup_patterns.txt", group / "comparison.log")
                    rows = []
                    for number in range(1, 6):
                        result = run(settings, group, number, measure_writer, measurements)
                        if result["status"] != "ok":
                            raise RuntimeError(f"{group.name} run {number}: {result['status']}")
                        rows.append(result)
                    times = [Fraction(row["time_seconds"]) for row in rows]
                    mean = sum(times) / len(times)
                    ratios = ["chưa đo"] * 3
                    if all(row[phase] != "chưa đo" for row in rows for phase in PHASES):
                        totals = [sum(Fraction(row[phase]) for row in rows) for phase in PHASES]
                        ratios = [str(value / sum(totals)) for value in totals]
                    groups.append((mode, threads, mean, exact_sd(times), ratios))
                base_mean, single_mean = groups[0][2], groups[1][2]
                for mode, threads, mean, sd, ratios in groups:
                    record(f"| {name} | {config['minsup']} | {config['maxcost']} | {mode} | "
                           f"{threads} | {mean} | {sd} | {single_mean / mean} | "
                           f"{base_mean / mean} | {' | '.join(ratios)} |")
        except (RuntimeError, subprocess.SubprocessError) as error:
            record(f"\nDừng benchmark: {error}")
            raise


if __name__ == "__main__":
    main()
