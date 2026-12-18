"""Read macOS process counters and aggregate checkpoints from owned test programs."""

import bisect
import csv
import ctypes as ct
import re
import subprocess
import time
from dataclasses import asdict, dataclass
from pathlib import Path

LIB = ct.CDLL("/usr/lib/libproc.dylib")
MIB = 1024 * 1024


# 对应 SDK 的 rusage_info_v2。时间字段是 Mach 时钟计数，内存是物理足迹。
class Usage(ct.Structure):
    _fields_ = [("uuid", ct.c_ubyte * 16)] + [
        (field, ct.c_uint64) for field in (
            "user system idle interrupt pageins wired resident footprint start exit "
            "child_user child_system child_idle child_interrupt child_pageins child_elapsed read written"
        ).split()
    ]


def seconds_per_tick():
    ratio = (ct.c_uint32 * 2)()
    if ct.CDLL("/usr/lib/libSystem.B.dylib").mach_timebase_info(ratio) != 0:
        raise RuntimeError("Cannot read the Mach time base")
    return ratio[0] / ratio[1] / 1e9


SCALE = seconds_per_tick()


def usage(pid):
    data = Usage()
    if LIB.proc_pid_rusage(pid, 2, ct.byref(data)) != 0:
        raise ProcessLookupError("Process exited or counters are unavailable")
    return data


def executable(pid):
    buf = ct.create_string_buffer(4096)
    if LIB.proc_pidpath(pid, buf, len(buf)) <= 0:
        raise ProcessLookupError("Cannot identify the target")
    return Path(buf.value.decode())


def find_app():
    result = subprocess.run(
        ["/usr/bin/pgrep", "-x", "QingTranslate"], capture_output=True, text=True, timeout=5
    )
    matches = []
    for pid in map(int, result.stdout.split()):
        try:
            if executable(pid).parts[-4:] == ("Light Translate.app", "Contents", "MacOS", "QingTranslate"):
                matches.append(pid)
        except ProcessLookupError:
            continue
    if len(matches) != 1:
        raise RuntimeError("Start exactly one copy of Light Translate.app before monitoring")
    return matches[0]


def children(pid):
    buf = (ct.c_int * 64)()
    if LIB.proc_listchildpids(pid, buf, ct.sizeof(buf)) < 0:
        raise ProcessLookupError("Cannot read child counters")
    return [p for p in buf if p > 0]


@dataclass
class Sample:
    elapsed_s: float
    main_cpu_s: float
    total_cpu_s: float
    main_mib: float
    total_mib: float
    helpers: int
    idle_wakeups: int
    read_bytes: int
    written_bytes: int


class Meter:
    def __init__(self, pid, expected):
        self.pid = pid
        self.start = usage(pid).start
        if executable(pid) != expected:
            raise RuntimeError("Target identity changed")
        self.epoch = time.monotonic()
        self.baseline = None

    def current(self):
        main = usage(self.pid)
        if main.start != self.start:
            raise ProcessLookupError("Target restarted")
        return main

    def sample(self):
        # 识别助手退出时，累计 CPU 从活动子进程移入主进程的已退出计数。
        for _ in range(4):
            first = self.current()
            pids = children(self.pid)
            try:
                live = [usage(p) for p in pids]
            except ProcessLookupError:
                continue
            main = self.current()
            if (main.child_user, main.child_system) == (first.child_user, first.child_system):
                break
        else:
            raise RuntimeError("Helper counters changed too quickly to sample")
        cpu = main.user + main.system
        total = cpu + main.child_user + main.child_system + sum(x.user + x.system for x in live)
        if self.baseline is None:
            self.baseline = cpu, total, main.idle, main.read, main.written
        base, combined, idle, rd, wr = self.baseline
        return Sample(
            time.monotonic() - self.epoch, (cpu - base) * SCALE, (total - combined) * SCALE,
            main.footprint / MIB, (main.footprint + sum(x.footprint for x in live)) / MIB,
            len(live), main.idle - idle, main.read - rd, main.written - wr,
        )


def summary(rows):
    if len(rows) < 2:
        raise RuntimeError("Not enough samples")
    times = [r.elapsed_s for r in rows]
    duration = times[-1] - times[0]
    dt = [b - a for a, b in zip(times, times[1:])]
    cpu = [r.total_cpu_s for r in rows]
    if min(dt) <= 0 or any(b < a for a, b in zip(cpu, cpu[1:])):
        raise RuntimeError("Non-monotonic counters")
    # 按实际时间加权，避免检查点和系统休眠造成平均值偏差。
    memory = [r.total_mib for r in rows]
    mean = sum((a + b) * d / 2 for a, b, d in zip(memory, memory[1:], dt)) / duration
    def interpolate(t):
        j = bisect.bisect_left(times, t)
        if j == 0:
            return cpu[0]
        if j == len(times):
            return cpu[-1]
        frac = (t - times[j - 1]) / dt[j - 1]
        return cpu[j - 1] + frac * (cpu[j] - cpu[j - 1])

    # 同时取左右两个方向的窗口端点，否则最后一个采样间隔可能被遗漏。
    peaks = [100 * (interpolate(t + 1) - cpu[i])
             for i, t in enumerate(times) if t + 1 <= times[-1]]
    peaks.extend(100 * (cpu[i] - interpolate(t - 1))
                 for i, t in enumerate(times) if t - 1 >= times[0])
    return {
        "samples": len(rows), "seconds": round(duration, 3), "max_sample_gap_s": round(max(dt), 3),
        "cpu_mean_pct": round((cpu[-1] - cpu[0]) * 100 / duration, 4),
        "cpu_peak_1s_pct": round(max(peaks), 4) if peaks and max(dt) <= 1.25 else None,
        "memory_mean_mib": round(mean, 3), "memory_peak_mib": round(max(memory), 3),
        "main_peak_mib": round(max(r.main_mib for r in rows), 3),
        "last_mib": round(memory[-1], 3), "max_helpers": max(r.helpers for r in rows),
    }


def save_rows(folder, rows):
    with (folder / "samples.csv").open("x", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=Sample.__annotations__)
        writer.writeheader()
        writer.writerows(asdict(r) for r in rows)


def monitor(folder, seconds):
    pid = find_app()
    meter = Meter(pid, executable(pid))
    rows = [meter.sample()]
    try:
        for n in range(1, seconds + 1):
            time.sleep(max(0, meter.epoch + n - time.monotonic()))
            rows.append(meter.sample())
            if rows[-1].elapsed_s >= seconds:
                break
    finally:
        save_rows(folder, rows)
    return summary(rows)


def leak_check(meter):
    """Only called for a child started by the test harness."""
    meter.current()
    scan = subprocess.run(
        ["/usr/bin/leaks", "--quiet", "--noContent", "--nostacks", "--list", str(meter.pid)],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=25,
    )
    result = re.search(rb"(\d+) leaks? for (\d+) total leaked bytes", scan.stdout)
    if not result or scan.returncode not in (0, 1):
        raise RuntimeError("leaks did not return a usable result")
    heap = subprocess.run(
        ["/usr/bin/heap", "--quiet", "--noContent", str(meter.pid)],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=25,
    )
    meter.current()
    if heap.returncode or b"nodes malloced" not in heap.stdout:
        raise RuntimeError("heap did not return a usable result")
    counts = {"CGImage": 0, "CALayer": 0, "IOSurface": 0, "CGDataProvider": 0}
    for line in heap.stdout.decode(errors="replace").splitlines():
        fields = line.split()
        if len(fields) > 4 and fields[0].isdigit() and fields[3] in counts:
            counts[fields[3]] += int(fields[0])
    return {"leak_blocks": int(result[1]), "leaked_bytes": int(result[2]), "heap": counts}
