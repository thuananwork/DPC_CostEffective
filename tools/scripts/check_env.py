"""Kiểm tra môi trường chạy đồ án. Chạy được trên Windows và macOS, Python 3.9 trở lên.

Cách chạy (từ thư mục DPC_Project):
    python tools/scripts/check_env.py
(macOS có thể cần dùng `python3` thay cho `python`)
"""
import os
import platform
import re
import shutil
import subprocess
import sys

MIN_PYTHON = (3, 9)
MIN_JAVA = 17
MIN_MAVEN = (3, 6, 3)


def run(cmd):
    """Chạy lệnh, trả về chữ in ra (stdout + stderr). Trả None nếu không chạy được.

    Trên Windows, `mvn` thật ra là file `mvn.cmd`, nên phải dùng đường dẫn đầy đủ
    do shutil.which tìm ra thì mới chạy được.
    """
    exe = shutil.which(cmd[0])
    if exe is None:
        return None
    try:
        out = subprocess.run([exe] + cmd[1:], capture_output=True, text=True, shell=False)
        return (out.stdout + out.stderr).strip()
    except OSError:
        return None


def java_major(text):
    m = re.search(r'version "(\d+)(?:\.(\d+))?', text or "")
    if not m:
        return None
    major = int(m.group(1))
    return int(m.group(2)) if major == 1 and m.group(2) else major


def maven_version(text):
    m = re.search(r"Maven\s+(\d+)\.(\d+)\.(\d+)", text or "")
    return tuple(int(x) for x in m.groups()) if m else None


def status(ok):
    return "ĐẠT" if ok else "KHÔNG ĐẠT"


def main():
    print("Hệ điều hành :", platform.system(), platform.release(), platform.machine())
    print("Số nhân CPU  :", os.cpu_count())

    py = sys.version_info[:3]
    print(f"Python       : {'.'.join(map(str, py))} -> {status(py >= MIN_PYTHON)} (cần >= {MIN_PYTHON[0]}.{MIN_PYTHON[1]})")

    if shutil.which("java"):
        text = run(["java", "-version"])
        major = java_major(text)
        # Một số máy in thêm dòng "Picked up JAVA_TOOL_OPTIONS..." lên đầu, nên tìm đúng dòng có phiên bản
        lines = (text or "").splitlines()
        first = next((l for l in lines if 'version "' in l), lines[0] if lines else "")
        ok = major is not None and major >= MIN_JAVA
        print(f"Java         : {first} -> {status(ok)} (cần >= {MIN_JAVA})")
    else:
        print("Java         : CHƯA CÀI (hoặc chưa có trong PATH)")

    if shutil.which("mvn"):
        text = run(["mvn", "-version"])
        ver = maven_version(text)
        ok = ver is not None and ver >= MIN_MAVEN
        print(f"Maven        : {'.'.join(map(str, ver)) if ver else '?'} -> {status(ok)} (cần >= {'.'.join(map(str, MIN_MAVEN))})")
        if ver is None:
            # Không đọc được phiên bản: in ra vài dòng đầu để biết Maven thật sự in gì
            print("               Chữ Maven in ra:", " | ".join((text or "(không chạy được)").splitlines()[:3]))
    else:
        print("Maven        : CHƯA CÀI. Có thể dùng mvnw trong thư mục cost_effective thay thế.")

    for pkg in ("pandas", "matplotlib"):
        try:
            module = __import__(pkg)
            print(f"{pkg:<13}: {module.__version__}")
        except ImportError:
            print(f"{pkg:<13}: CHƯA CÀI (pip install -r tools/requirements.txt)")


if __name__ == "__main__":
    main()
