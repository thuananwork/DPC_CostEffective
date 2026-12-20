"""Compare CEPB output as sets of (event sequence, support, average cost)."""
import argparse
from decimal import Decimal
from pathlib import Path
import re

PATTERN = re.compile(r"(.+?)\s+#SUP:\s*(\d+)\s+#AVGCOST:\s*([^\s]+)(?:\s+#OCCUP:\s*\S+)?$")


def load_patterns(path):
    patterns = set()
    with path.open(encoding="utf-8-sig") as stream:
        for number, line in enumerate(stream, 1):
            line = line.strip()
            if not line or line.startswith(("@", "#", "%")):
                continue
            match = PATTERN.fullmatch(line)
            if match is None:
                raise ValueError(f"{path}:{number}: invalid CEPB pattern")
            events, support, average_cost = match.groups()
            patterns.add((tuple(events.split()), int(support), Decimal(average_cost.replace(",", "."))))
    return patterns


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("left", type=Path)
    parser.add_argument("right", type=Path)
    args = parser.parse_args()
    left, right = load_patterns(args.left), load_patterns(args.right)
    left_only, right_only = left - right, right - left
    print(f"Left: {len(left)}; right: {len(right)}")
    print(f"Left only: {len(left_only)}; right only: {len(right_only)}")
    for label, patterns in (("Left only", left_only), ("Right only", right_only)):
        for events, support, cost in sorted(patterns)[:10]:
            print(f"{label}: {' '.join(events)} #SUP: {support} #AVGCOST: {cost}")
    same = not (left_only or right_only)
    print("GIỐNG" if same else "KHÁC")
    return 0 if same else 1


if __name__ == "__main__":
    raise SystemExit(main())
