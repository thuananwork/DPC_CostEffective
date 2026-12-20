"""Add synthetic costs and numeric utilities to the official SPMF datasets."""

import random
from pathlib import Path

SEED = 20261216
COST_MEAN, COST_SD = 2.5, 1.0
UTILITY_MEAN, UTILITY_SD = 50.0, 15.0
DATASETS = ("SIGN.txt", "FIFA.txt", "BMS1_spmf.txt", "BIBLE.txt")
ROOT = Path(__file__).resolve().parents[2]


def bounded_gaussian(rng, mean, sd, upper):
    return min(upper, max(0, rng.gauss(mean, sd)))


def convert(source, destination, rng):
    sequences = occurrences = 0
    distinct = set()
    staging = destination.with_suffix(".tmp")
    staging.touch(exist_ok=False)
    try:
        with source.open(encoding="utf-8-sig") as raw, staging.open(
            "w", encoding="utf-8", newline="\n"
        ) as output:
            output.write('@FILETYPE="Sequence database with cost and numeric utility"\n')
            for line_number, line in enumerate(raw, 1):
                line = line.strip()
                if not line or line.startswith(("#", "%", "@")):
                    continue
                tokens = [int(token) for token in line.split()]
                if tokens[-2:] != [-1, -2] or -2 in tokens[:-1] or min(tokens) < -2:
                    raise ValueError(f"{source.name}:{line_number}: invalid SPMF sequence")
                converted = []
                for token in tokens:
                    if token < 0:
                        converted.append(str(token))
                    else:
                        distinct.add(token)
                        occurrences += 1
                        cost = round(bounded_gaussian(rng, COST_MEAN, COST_SD, 5))
                        converted.append(f"{token}[{cost}]")
                utility = bounded_gaussian(rng, UTILITY_MEAN, UTILITY_SD, 100)
                output.write(f"{' '.join(converted)} SUtility:{utility:.6f}\n")
                sequences += 1
        if not sequences:
            raise ValueError(f"{source.name}: no sequences")
        staging.replace(destination)
    except Exception:
        staging.unlink(missing_ok=True)
        raise
    print(f"{source.name}: {sequences} sequences, {len(distinct)} event types, "
          f"{occurrences} events, mean length {occurrences / sequences:.6f}")


def main():
    print(f"seed={SEED}; cost N({COST_MEAN}, sd={COST_SD}), clipped to [0, 5] and rounded; "
          f"utility N({UTILITY_MEAN}, sd={UTILITY_SD}), clipped to [0, 100]; no binary labels")
    processed = ROOT / "data" / "processed"
    processed.mkdir(parents=True, exist_ok=True)
    rng = random.Random(SEED)
    for filename in DATASETS:
        source = ROOT / "data" / "raw" / filename
        convert(source, processed / f"{source.stem}_cost_numeric.txt", rng)


if __name__ == "__main__":
    main()
