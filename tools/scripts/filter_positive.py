"""Keep SUtility:1 rows and copy SPMF metadata byte for byte."""
from hashlib import sha256
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
EXPECTED = {"SIGN": 365, "FIFA": 10225, "BMS1_spmf": 29800, "BIBLE": 18184}


def main():
    print("| Dataset | Before | After | SHA-256 |")
    print("|---|---:|---:|---|")
    for name, expected in EXPECTED.items():
        source = ROOT / "data" / "processed" / f"{name}_cost_binary.txt"
        destination = source.with_name(f"{source.stem}_positive.txt")
        before = after = 0
        kept = []
        for line in source.read_bytes().splitlines(keepends=True):
            body = line.strip()
            if not body or body.startswith((b"@", b"#", b"%")):
                kept.append(line)
                continue
            label = body.split()[-1]
            if label not in (b"SUtility:0", b"SUtility:1"):
                raise ValueError(f"{source.name}: invalid binary utility {label!r}")
            before += 1
            if label == b"SUtility:1":
                after += 1
                kept.append(line)
        if after != expected:
            raise ValueError(f"{source.name}: expected {expected} positives, found {after}")
        contents = b"".join(kept)
        if destination.exists():
            if destination.read_bytes() != contents:
                raise FileExistsError(f"{destination} differs from the expected output")
        else:
            with destination.open("xb") as output:
                output.write(contents)
        print(f"| {name} | {before} | {after} | {sha256(contents).hexdigest()} |")


if __name__ == "__main__":
    main()

