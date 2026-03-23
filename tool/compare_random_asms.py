#!/usr/bin/env python3
from __future__ import annotations

import argparse
import difflib
import os
from tqdm import tqdm
from pathlib import Path
import re
import subprocess
import sys
from typing import Iterable, List, Tuple


MARS_END_MARKER = "Processing terminated"
MARS_STEP_LIMIT_MARKER = "program terminated when maximum step limit"
WARNING_PREFIX = "WARNING:"

# Our DataMemory currently prints (two variants seen historically):
#   @000030a4: *00000000  = 416f48bd
#   @0x000030a4: *0x00000000  = 0x416f48bd
# MARS logs use:
#   @000030a4: *00000000 <= 416f48bd
_STORE_LINE_RE = re.compile(
    r"^@(?:0x)?([0-9a-fA-F]{8}):\s*\*(?:0x)?([0-9a-fA-F]{8})\s*=\s*(?:0x)?([0-9a-fA-F]{8})$"
)


def _norm_line(line: str) -> str:
    # Normalize CRLF + trailing spaces
    return line.rstrip("\r\n").rstrip()


def _canon_ours_line(line: str) -> str:
    line = _norm_line(line)
    m = _STORE_LINE_RE.match(line)
    if m:
        pc, addr, data = m.group(1), m.group(2), m.group(3)
        return f"@{pc.lower()}: *{addr.lower()} <= {data.lower()}"
    return line.lower()


def _canon_mars_line(line: str) -> str:
    s = _norm_line(line).lower()
    if not s:
        return s

    # MARS runtime exception formatting varies:
    # - single line: "Error in ... line N: Runtime exception at 0x........: arithmetic overflow"
    # - split across two lines where the first is just "Error in ... line N"
    #   and the second begins with "N: Runtime exception at ..."
    if "runtime exception at" in s:
        idx = s.find("runtime exception at")
        return s[idx:]

    if s.startswith("error in "):
        # Drop the header line if it doesn't contain the actual runtime exception.
        return ""

    # Handle the split-line variant where the second line starts with "68: runtime exception ..."
    s = re.sub(r"^[0-9]+:\s*(runtime exception at)", r"\1", s)
    return s


def read_mars_prefix(mars_path: Path) -> List[str]:
    lines: List[str] = []
    found_marker = False
    with mars_path.open("r", encoding="utf-8", errors="replace") as f:
        for raw in f:
            s = _canon_mars_line(raw)
            if not s:
                continue
            if MARS_END_MARKER.lower() in s:
                found_marker = True
                break
            if MARS_STEP_LIMIT_MARKER in s:
                found_marker = True
                break
            lines.append(s)

    if not found_marker:
        # Keep behavior predictable even if marker is missing.
        # Caller can still diff using the full file.
        pass
    return lines


def run_ours(simv: Path, imem_file: Path) -> List[str]:
    proc = subprocess.run(
        ["vvp", str(simv), f"+imem={imem_file}"],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
    )

    # We compare stdout+stderr merged, since WARNING lines often go to stdout in Icarus.
    raw_lines = proc.stdout.splitlines()
    if raw_lines and raw_lines[0].startswith(WARNING_PREFIX):
        raw_lines = raw_lines[1:]

    out: List[str] = []
    for l in raw_lines:
        if "$finish called at" in l:
            continue
        s = _canon_ours_line(l)
        if not s:
            continue
        out.append(s)
    return out


def unified_diff(a: List[str], b: List[str], fromfile: str, tofile: str) -> str:
    return "".join(
        difflib.unified_diff(
            a,
            b,
            fromfile=fromfile,
            tofile=tofile,
            lineterm="\n",
        )
    )


def main() -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Run random-asms code_0..code_99 on our simulator and compare with mars_{id}.out. "
            "Comparison rules: ignore our first WARNING line if present; truncate our output to the "
            "number of lines before MARS 'Processing terminated'."
        )
    )
    parser.add_argument("start", type=int, nargs="?", default=0)
    parser.add_argument("end", type=int, nargs="?", default=99)
    parser.add_argument(
        "--root",
        type=Path,
        default=Path(__file__).resolve().parents[1],
        help="Lab root directory (default: repo root of this script)",
    )
    args = parser.parse_args()

    root: Path = args.root
    simv = root / "bin" / "simv"
    asm_dir = root / "test" / "data" / "mips-asm-test" / "random-asms"
    log_dir = root / "log" / "random-asms-compare"
    log_dir.mkdir(parents=True, exist_ok=True)

    if not simv.exists():
        print(f"Error: simulator binary not found: {simv}", file=sys.stderr)
        print("Hint: run ./tool/run_sim.sh once to build simv.", file=sys.stderr)
        return 2

    passed = 0
    failed = 0
    missing = 0

    for i in tqdm(range(args.start, args.end + 1)):
        asm = asm_dir / f"code_{i}.txt"
        mars = asm_dir / f"mars_{i}.out"

        if not asm.exists() or not mars.exists():
            tqdm.write(
                f"[{i}] MISSING ({'asm' if not asm.exists() else ''}{' and ' if (not asm.exists() and not mars.exists()) else ''}{'mars' if not mars.exists() else ''})"
            )
            missing += 1
            continue

        mars_prefix = read_mars_prefix(mars)
        ours_all = run_ours(simv, asm)
        ours_prefix = ours_all[: len(mars_prefix)]

        if mars_prefix == ours_prefix:
            passed += 1
            # tqdm.write(f"[{i}] PASS")
            # cleanup old diff if it exists
            diff_file = log_dir / f"diff_{i}.patch"
            if diff_file.exists():
                diff_file.unlink()
            continue

        failed += 1
        diff_text = unified_diff(
            mars_prefix,
            ours_prefix,
            fromfile=str(mars),
            tofile=f"ours(code_{i}.txt)",
        )
        diff_file = log_dir / f"diff_{i}.patch"
        diff_file.write_text(diff_text, encoding="utf-8")
        tqdm.write(f"[{i}] FAIL (see {diff_file})")

    print("=" * 40)
    print(f"Done. PASS={passed} FAIL={failed} MISSING={missing}")
    print(f"Diffs are in: {log_dir}")
    return 0 if failed == 0 and missing == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
