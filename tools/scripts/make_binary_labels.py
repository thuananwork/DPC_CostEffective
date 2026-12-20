"""Sample binary outcomes while retaining the original event costs."""

from pathlib import Path
import random
import re

SEED = 20261216
POSITIVE_RATIO = 0.5
PROCESSED = Path(__file__).resolve().parents[2] / "data" / "processed"
FILETYPE = '@FILETYPE="Sequence database with cost and binary utility"'
UTILITY = re.compile(r"(?<= )SUtility:[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$")


def assign_labels(source):
    destination = source.with_name(source.name.replace("_cost_numeric.txt", "_cost_binary.txt"))
    with source.open(encoding="utf-8", newline="") as stream:
        lines = stream.readlines()

    rows = []
    for index, line in enumerate(lines):
        body = line.rstrip("\r\n")
        if not body or body.startswith(("#", "%", "@")):
            continue
        if UTILITY.search(body) is None:
            raise ValueError(f"{source.name}:{index + 1}: expected a numeric SUtility")
        rows.append(index)

    if not rows:
        raise ValueError(f"{source.name}: no data rows")

    # Round down when an odd sequence count makes an exact half impossible.
    positive_count = int(len(rows) * POSITIVE_RATIO)
    positive_rows = set(random.Random(SEED).sample(rows, positive_count))
    for index in rows:
        body = lines[index].rstrip("\r\n")
        ending = lines[index][len(body):]
        label = int(index in positive_rows)
        lines[index] = UTILITY.sub(f"SUtility:{label}", body) + ending

    for index, line in enumerate(lines):
        if line.startswith("@FILETYPE="):
            body = line.rstrip("\r\n")
            lines[index] = FILETYPE + line[len(body):]

    with destination.open("x", encoding="utf-8", newline="") as stream:
        stream.writelines(lines)
    print(f"{destination.name}: {positive_count} positive, {len(rows) - positive_count} negative")


def main():
    if not 0 <= POSITIVE_RATIO <= 1:
        raise ValueError("POSITIVE_RATIO must be between 0 and 1")
    sources = sorted(PROCESSED.glob("*_cost_numeric.txt"))
    if not sources:
        raise FileNotFoundError(f"No numeric cost datasets in {PROCESSED}")
    print(f"seed={SEED}; positive_ratio={POSITIVE_RATIO}; positive count rounded down")
    for source in sources:
        assign_labels(source)


if __name__ == "__main__":
    main()
