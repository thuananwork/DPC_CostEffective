"""Write the first 100 positive SIGN sequences with their original metadata."""
from itertools import islice
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
processed = ROOT / "data" / "processed"
source = processed / "SIGN_cost_binary_positive.txt"
target = processed / "test" / "SIGN_positive_first100.txt"

with source.open("rb") as stream:
    header = stream.readline()
    rows = list(islice(stream, 100))
if not header.startswith(b"@FILETYPE=") or len(rows) != 100 or any(
    row.split()[-1:] != [b"SUtility:1"] for row in rows
):
    raise ValueError("Expected a header followed by 100 positive SIGN sequences")
target.parent.mkdir(exist_ok=True)
contents = header + b"".join(rows)
if target.exists():
    if target.read_bytes() != contents:
        raise FileExistsError(target)
else:
    with target.open("xb") as output:
        output.write(contents)
print(target.relative_to(ROOT))
