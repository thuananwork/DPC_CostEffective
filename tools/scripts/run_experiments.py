"""Run baseline and parallel CEPB experiments from a project-relative JSON configuration."""
import argparse
import csv
from datetime import datetime
import json
from pathlib import Path
import platform
import re
import subprocess

ROOT = Path(__file__).resolve().parents[2]
FIELDS = ("datetime", "dataset", "minsup", "maxcost", "minOccupancy", "-Xmx",
          "run", "time_seconds", "patterns", "peak_memory_mb", "status",
          "java_version", "hostname", "candidates", "projections", "lower_bound",
          "phase1_ms", "phase2_ms", "phase3_ms", "threads", "mode")


def metric(console, pattern):
    match = re.search(pattern, console, re.MULTILINE)
    return match[1] if match else ""


def run_once(java, config, directory, run, timeout):
    output = directory / f"{run}_patterns.txt"
    mode = config.get("mode", "baseline")
    threads = config.get("threads", 1)
    if mode not in ("baseline", "parallel") or type(threads) is not int or threads < 1:
        raise ValueError("Expected baseline/parallel mode and a positive integer thread count")
    if mode == "baseline" and threads != 1:
        raise ValueError("Baseline uses one thread")
    entry = "common.RunCEPBParallel" if mode == "parallel" else "common.RunCEPB"
    command = [java, f"-Xmx{config['-Xmx']}", "-cp", "target/classes",
               entry, str(ROOT / config["dataset"]), str(output),
               str(config["minsup"]), str(config["maxcost"]), str(config["minOccupancy"])]
    if mode == "parallel":
        command.append(str(threads))
    command.append("1" if config["use_lower_bound"] else "0")
    print(json.dumps(command, ensure_ascii=False), flush=True)
    started = datetime.now().astimezone().isoformat(timespec="seconds")
    timed_out = False
    with (directory / f"{run}.log").open("xb") as log:
        log.write((json.dumps(command, ensure_ascii=False) + "\n").encode("utf-8"))
        log.flush()
        with subprocess.Popen(command, cwd=ROOT / "cost_effective", stdout=log,
                              stderr=subprocess.STDOUT) as process:
            try:
                process.wait(timeout=timeout)
            except subprocess.TimeoutExpired:
                timed_out = True
                process.kill()
                process.wait()
        log.write(f"\n[exit={process.returncode}; timeout={timed_out}]\n".encode())
    console = (directory / f"{run}.log").read_text(encoding="utf-8", errors="replace")
    time_ms = metric(console, r"^\s*Total time\s*:\s*(\d+)\s*ms")
    patterns = metric(console, r"^\s*Pattern count\s*:\s*(\d+)")
    memory = metric(console, r"^\s*Max memory \(mb\)\s*:\s*([\d.]+)")
    if timed_out:
        status = "timeout"
    elif re.search(r"OutOfMemoryError|insufficient memory|Could not reserve enough space", console, re.I):
        status = "oom"
    elif process.returncode == 0 and time_ms and patterns and output.is_file():
        status = "ok"
    else:
        raise RuntimeError(f"CEPB failed or required statistics are missing. See {directory / f'{run}.log'}")
    phases = {f"phase{i}_ms": metric(console, rf"phase{i}_ms:\s*([\d.]+)") or "chưa đo"
              for i in range(1, 4)}
    return {**phases, "mode": mode, "threads": threads, "datetime": started, "run": run, "status": status,
            "time_seconds": f"{int(time_ms) / 1000:.3f}" if time_ms else "",
            "patterns": patterns, "peak_memory_mb": memory,
            "candidates": metric(console, r"^\s*Candidates:\s*(\d+|n/a)"),
            "projections": metric(console, r"^\s*Projections:\s*(\d+|n/a)"),
            "lower_bound": int(config["use_lower_bound"])}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("config", type=Path)
    args = parser.parse_args()
    configs = json.loads((ROOT / args.config).read_text(encoding="utf-8-sig"))
    if not (ROOT / "cost_effective" / "target" / "classes" / "common" / "RunCEPB.class").is_file():
        raise FileNotFoundError("Compile cost_effective before running experiments")
    # Find the real JVM so a Windows Java launcher shim cannot outlive a timeout.
    probe = subprocess.run(["java", "-XshowSettings:properties", "-version"],
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           text=True, errors="replace", check=True, timeout=30).stdout
    home = metric(probe, r"^\s*java\.home\s*=\s*([^\r\n]+)")
    version = metric(probe, r'^(.*version "[^"]+".*)$')
    executable = "java.exe" if platform.system() == "Windows" else "java"
    java = str(Path(home.strip()) / "bin" / executable) if home else "java"
    for config in configs:
        dataset = (ROOT / config["dataset"]).resolve()
        if not dataset.is_relative_to(ROOT / "data" / "processed") or not dataset.is_file():
            raise ValueError(f"Expected a dataset in data/processed: {config['dataset']}")
        name = config.get("name", dataset.stem)
        if not re.fullmatch(r"[A-Za-z0-9_-]+", name):
            raise ValueError(f"Invalid experiment name: {name}")
        repetitions = config.get("repetitions", 5)
        timeout = config.get("timeout_seconds", 600)
        if type(repetitions) is not int or repetitions < 1 or timeout <= 0:
            raise ValueError("Expected positive repetitions and timeout_seconds")
        lower_bound = config.get("use_lower_bound", True)
        if type(lower_bound) is not bool:
            raise ValueError("use_lower_bound must be a JSON boolean")
        settings = {"dataset": config["dataset"], "minsup": config["minsup"],
                    "maxcost": config["maxcost"], "minOccupancy": config.get("minOccupancy", 0),
                    "-Xmx": config.get("-Xmx", "6g"), "use_lower_bound": lower_bound,
                    "mode": config.get("mode", "baseline"), "threads": config.get("threads", 1)}
        raw = ROOT / "results" / "raw"
        raw.mkdir(parents=True, exist_ok=True)
        stem = f"{datetime.now():%Y%m%d}_{name}"
        with (raw / f"{stem}.csv").open("x", encoding="utf-8", newline="") as csv_file:
            directory = raw / stem
            directory.mkdir()
            writer = csv.DictWriter(csv_file, fieldnames=FIELDS)
            writer.writeheader()
            warmup = run_once(java, settings, directory, "warmup", timeout)
            print(f"Warmup: {warmup['status']}", flush=True)
            if warmup["status"] != "ok":
                raise RuntimeError(f"Warmup stopped: {warmup['status']}. See {directory / 'warmup.log'}")
            for run in range(1, repetitions + 1):
                result = run_once(java, settings, directory, run, timeout)
                writer.writerow({**{key: value for key, value in settings.items() if key in FIELDS},
                                 **result, "dataset": dataset.stem,
                                 "java_version": version, "hostname": platform.node()})
                csv_file.flush()
                if result["status"] != "ok":
                    raise RuntimeError(f"Run stopped: {result['status']}. See {directory / f'{run}.log'}")
        print(raw / f"{stem}.csv", flush=True)


if __name__ == "__main__":
    main()

