#!/usr/bin/env python3
"""Local checks for Light Translate. Run from a source checkout on macOS."""

import argparse
import csv
import json
import os
from pathlib import Path
import shutil
import statistics
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent


def arguments():
    cli = argparse.ArgumentParser(description=__doc__)
    modes = cli.add_subparsers(dest="command", required=True, metavar="COMMAND")

    def mode(name, description):
        parser = modes.add_parser(name, help=description, description=description)
        parser.add_argument("output", type=Path, help="new directory for this run")
        return parser

    def positive(maximum):
        def parse(text):
            n = int(text)
            if not 1 <= n <= maximum:
                raise argparse.ArgumentTypeError(f"choose a value from 1 to {maximum}")
            return n
        return parse

    watch = mode("monitor", "Sample a running Light Translate.app without launching it")
    watch.add_argument("--seconds", type=positive(86400), default=60, help="duration in seconds (default 60)")
    mode("ocr", "Score 102 synthetic recognition cases")
    speed = mode("latency", "Measure time from a frozen crop to a Chinese result")
    speed.add_argument("--runs", type=positive(20), default=1, help="fresh processes (default 1)")
    stress = mode("stress", "Repeat cancellations and translations with leak checks")
    stress.add_argument("--size", choices=("4k", "6k"), default="4k")
    stress.add_argument("--cycles", type=positive(144), default=12, help="count per phase (default 12)")
    stress.add_argument("--input", choices=("window", "bitmap"), default="window")
    mode("interrupt", "Exercise cancellation and timeout paths with a stalled test helper")
    mode("demo", "Render the English walkthrough, stills and animated PNG")
    return cli.parse_args()


def run_child(binary, *args, capture=False, timeout=180):
    result = subprocess.run(
        [binary, *args], cwd=binary.parent, timeout=timeout,
        stdout=subprocess.PIPE if capture else None, text=True,
    )
    if result.returncode != 0:
        raise RuntimeError(f"{binary.name} failed with status {result.returncode}")
    return result.stdout


def accuracy(scratch, out):
    text = run_child(scratch / "Accuracy", capture=True, timeout=360)
    results = [list(map(int, line.split()[1:])) for line in text.splitlines() if line.startswith("CASE ")]
    if [r[:2] for r in results] != [[h, i] for h in (160, 192, 240) for i in range(34)]:
        raise RuntimeError("Missing OCR cases")
    with (out / "accuracy.csv").open("x", newline="") as data:
        writer = csv.writer(data)
        writer.writerow(["height", "case", "exact", "confirmed_english"])
        writer.writerows(results)
    return {"cases": len(results), "exact": sum(r[2] for r in results),
            "english_exact": sum(r[2] for r in results if r[1] < 12)}


def latency(scratch, out, runs):
    first, later = [], []
    with (out / "latency.csv").open("x", newline="") as data:
        writer = csv.writer(data)
        writer.writerow(["run", "case", "crop_ms", "read_ms", "translation_ms", "total_ms", "english"])
        for n in range(1, runs + 1):
            text = run_child(scratch / "Latency", capture=True)
            cases = [s.split()[1:] for s in text.splitlines() if s.startswith("SAMPLE ")]
            if [int(x[0]) for x in cases] != list(range(1, 13)):
                raise RuntimeError("Incomplete latency run")
            for row in cases:
                writer.writerow([n, *row])
                (first if row[0] == "1" else later).append(float(row[4]))
    return {"runs": runs, "translations": len(first) + len(later),
            "first_median_ms": round(statistics.median(first), 2),
            "later_median_ms": round(statistics.median(later), 2)}


def demo(scratch, out):
    run_child(scratch / "Windows")
    run_child(scratch / "Movie")
    run_child(scratch / "Preview")
    run_child(scratch / "ExportPNG")
    frames = scratch / "assets"
    shutil.copyfile(scratch / "cache/stills/demo.mp4", frames / "demo.mp4")
    run_child(scratch / "Audit", "assets/demo.mp4", "contact.png")
    if len(list(frames.glob("*.png"))) != 9:
        raise RuntimeError("Incomplete demo")
    frames.rename(out / "assets")
    (scratch / "contact.png").rename(out / "contact.png")
    return {"video_frames": 540, "seconds": 18, "preview_frames": 137, "stills": 8}


def execute(args, out):
    if args.command == "monitor":
        from metrics import monitor
        return monitor(out, args.seconds)
    with tempfile.TemporaryDirectory(prefix=".work-", dir=out) as location:
        scratch = Path(location)
        subprocess.run(["/bin/bash", HERE / "compile.sh", scratch, args.command], check=True, timeout=600)
        if args.command == "latency":
            return latency(scratch, out, args.runs)
        if args.command == "ocr":
            return accuracy(scratch, out)
        if args.command == "demo":
            return demo(scratch, out)
        from workloads import measured
        if args.command == "interrupt":
            return measured(scratch / "Interrupt", out)
        return measured(scratch / "Stress", out, [str(args.cycles), args.size, args.input], args.cycles)


def main():
    args = arguments()
    if sys.platform != "darwin":
        raise SystemExit("These tools require macOS.")
    os.umask(0o077)
    out = args.output.absolute()
    try:
        out.mkdir(parents=True, exist_ok=False)
    except FileExistsError:
        raise SystemExit("Output exists. Choose a new directory.")
    report = execute(args, out.resolve())
    result = {"command": args.command, **report}
    if args.command == "stress":
        result.update(size=args.size, input=args.input)
    formatted = json.dumps(result, indent=2, allow_nan=False)
    (out / "summary.json").write_text(formatted + "\n", encoding="utf-8")
    print(formatted)


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, subprocess.SubprocessError) as exc:
        sys.exit(f"Check failed. {exc}")
