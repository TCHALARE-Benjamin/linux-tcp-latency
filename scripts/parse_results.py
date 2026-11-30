#!/usr/bin/env python3
"""Read sockperf output files in results/ and print a Markdown table."""

from pathlib import Path
import re

SCENARIOS = [
    ("Baseline (idle)", "results/baseline.txt"),
    ("CPU Contention (unpinned)", "results/contention.txt"),
    ("CPU Contention + taskset", "results/pinned.txt"),
]

PCT_RE = re.compile(r"percentile\s+([\d.]+)\s*=\s*([\d.]+)")
MAX_RE = re.compile(r"<MAX> observation\s*=\s*([\d.]+)")


def extract_stats(filepath: Path) -> dict[str, str]:
    text = filepath.read_text(encoding="utf-8", errors="replace")
    stats = {m.group(1): m.group(2) for m in PCT_RE.finditer(text)}
    max_match = MAX_RE.search(text)
    stats["MAX"] = max_match.group(1) if max_match else "n/a"
    return stats


def main() -> None:
    print("| Scenario | p50 (us) | p99 (us) | p99.9 (us) | Max (us) |")
    print("| :--- | ---: | ---: | ---: | ---: |")

    for label, path_str in SCENARIOS:
        path = Path(path_str)
        if not path.exists():
            print(f"| {label} | missing | missing | missing | missing |")
            continue
        s = extract_stats(path)
        print(
            f"| {label} | {s.get('50.000', 'n/a')} | {s.get('99.000', 'n/a')} | "
            f"{s.get('99.900', 'n/a')} | {s['MAX']} |"
        )


if __name__ == "__main__":
    main()