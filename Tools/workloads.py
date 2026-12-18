"""Orchestrate isolated capture, cancellation and helper lifecycle checks."""

import json
import subprocess
import threading
import time

from metrics import Meter, leak_check, save_rows, summary


def handles(pid):
    result = subprocess.run(
        ["/usr/sbin/lsof", "-nP", "-a", "-p", str(pid), "-Fft"],
        capture_output=True, text=True, timeout=6,
    )
    if result.returncode:
        return None
    lines = result.stdout.splitlines()
    return {"descriptors": sum(t.startswith("f") and t[1:].isdigit() for t in lines),
            "ip_sockets": sum(t in ("tIPv4", "tIPv6") for t in lines)}


def inspect_phase(meter, fields):
    item = {"phase": fields[1], "elapsed_s": time.monotonic() - meter.epoch}
    if len(fields) > 2:
        if len(fields) != 10:
            raise RuntimeError("Invalid stress checkpoint")
        values = list(map(int, fields[2:]))
        item.update(zip(("captures", "confirmed", "translations", "cancelled", "interrupted",
                         "held_source", "held_frame", "held_crop"), values))
    item.update(leak_check(meter))
    sample = meter.sample()
    item.update(handles=handles(meter.pid), helpers=sample.helpers, combined_mib=sample.total_mib)
    return item


def validate(name, cycles, checks, counts):
    if name == "Stress":
        limits = sorted({v for v in (6, 24, 72, cycles) if v <= cycles})
        phases = (["base"] + [f"cancel{i}" for i in limits] + ["cancelIdle"]
                  + [f"translate{i}" for i in limits] + ["translateIdle", "cancelInFlight", "final"])
        expected = [cycles, cycles, cycles, 24]
    else:
        phases = ["base", "24", "48", "72", "96", "final"]
        expected = [96, 80, 16, 576]
    if counts != expected or [c["phase"] for c in checks] != phases:
        raise RuntimeError("Incomplete workload or missing checkpoint")
    if any(c["leak_blocks"] or c["leaked_bytes"] for c in checks):
        raise RuntimeError("Leak signal detected. Review checkpoints.jsonl")
    for check in checks:
        if any(check.get(k) for k in ("held_source", "held_frame", "held_crop")):
            raise RuntimeError("A test image was retained")
        active = name == "Stress" and check["phase"].startswith("translate") and check["phase"][9:].isdigit()
        if check["helpers"] and not active:
            raise RuntimeError("A helper survived a quiet checkpoint")


def measured(binary, out, args=(), cycles=0):
    rows, checks, errors = [], [], []
    stopped = threading.Event()
    proc = subprocess.Popen([str(binary), *args], cwd=binary.parent, stdin=subprocess.PIPE,
                            stdout=subprocess.PIPE, text=True, bufsize=1)
    # 采样线程不接触屏幕。检查点暂停工作负载，但采样持续进行。
    def poll():
        while not stopped.is_set():
            try:
                rows.append(meter.sample())
            except ProcessLookupError:
                return
            except Exception as exc:
                errors.append(exc)
                return
            stopped.wait(0.05)

    watcher = threading.Thread(target=poll)
    watchdog = threading.Timer(600, proc.kill)
    counts = None
    try:
        meter = Meter(proc.pid, binary)
        watcher.start()
        watchdog.start()
        with (out / "checkpoints.jsonl").open("x") as log:
            for line in proc.stdout:
                fields = line.split()
                if not fields:
                    continue
                if fields[0] == "MARK":
                    item = inspect_phase(meter, fields)
                    checks.append(item)
                    print(json.dumps(item), file=log, flush=True)
                    print(item["phase"], "leaks", item["leak_blocks"], "helpers", item["helpers"],
                          "MiB", round(item["combined_mib"], 2), flush=True)
                    proc.stdin.write("go\n")
                    proc.stdin.flush()
                elif fields[0] in ("FINISHED", "DONE"):
                    counts = list(map(int, fields[1:]))
                else:
                    print(line.strip(), flush=True)
        if proc.wait(timeout=10):
            raise RuntimeError(f"{binary.name} stopped with status {proc.returncode}")
    finally:
        watchdog.cancel()
        stopped.set()
        if watcher.ident is not None:
            watcher.join()
        if proc.poll() is None:
            proc.kill()
        proc.wait()
        proc.stdin.close()
        proc.stdout.close()
        save_rows(out, rows)

    if errors:
        raise errors[0]
    validate(binary.name, cycles, checks, counts)
    result = {"checks": len(checks), "leak_blocks": 0, "all": summary(rows)}
    if binary.name == "Stress":
        result.update(translations=counts[1], cancelled=counts[2], interrupted=counts[3])
        marks = {c["phase"]: c["elapsed_s"] for c in checks}
        for key, start in (("cancel", "base"), ("translate", "cancelIdle")):
            batch = [r for r in rows if marks[start] <= r.elapsed_s <= marks[key + str(cycles)]]
            result[key] = summary(batch)
    else:
        result.update(requests=counts[0], cancelled=counts[1], timeouts=counts[2], queued=counts[3])
    return result
