# Light Translate tools

Measure CPU and memory, reproduce a capture issue, or rebuild the [18-second demo](../assets/demo.mp4?raw=1). These commands leave the installed app and its settings alone. They never install a build or change system permissions.

## Quick start

Use a source checkout on an Apple Silicon Mac with Python 3.9 or later, Apple Command Line Tools or Xcode, and the macOS 26.4 SDK or later. The tools use the Python standard library and Apple frameworks. Run each command from the repository root with a **new output directory**. The examples use the ignored `build/` directory.

```sh
python3 -B Tools/test_tools.py
python3 -B Tools/run.py --help
python3 -B Tools/run.py monitor build/idle --seconds 60
```

The monitor needs one running copy of **Light Translate.app**. The other commands build their own programs in a private temporary directory under the output folder and remove that directory when the command returns. Compilation can take a minute and temporarily use several hundred MiB.

Use an unlocked Mac and keep the display awake. Install English and Simplified Chinese for Apple Translation before running **latency**, **stress**, or **demo**. The tools use fixed examples and Apple Translation. They do not need cloud credentials. The capture tools use ScreenCaptureKit with the current process and a window owned by that same process. They exclude the desktop and other apps.

## Monitor a running app

```sh
python3 -B Tools/run.py monitor build/hour --seconds 3600
```

This reads process counters about once a second. You can keep using the app. It stops if the target exits or restarts. It never sends keystrokes, reads the clipboard, scans the running app’s heap, or stops a process. The CSV contains elapsed time, CPU seconds, physical footprint, child count, wakeups, and disk counters. It uses no wall-clock timestamps or process identifiers.

- **CPU** uses 100% for one logical core. The combined counter includes the main process and active and exited children. The one-second peak uses interpolation between samples. A large sample gap or a run shorter than one second leaves this value empty.
- **Memory** uses MiB of physical footprint. Combined samples add the app and live children at the same instant. Shared allocations may count twice. Brief peaks may be missed. The browser, WindowServer, and separate system translation services are outside the measurement.
- **Outputs** are `samples.csv` and `summary.json`. The mean footprint is time weighted. A short sample is useful for checking setup. Use comparable workload lengths and warm-up conditions to compare versions.

## Test captures and cancellations

```sh
python3 -B Tools/run.py stress build/quick --cycles 6
python3 -B Tools/run.py stress build/4k --size 4k --cycles 144
python3 -B Tools/run.py stress build/6k --size 6k --cycles 72
python3 -B Tools/run.py stress build/bitmap --input bitmap --cycles 6
```

Each cycle count applies separately to cancellations after capture and confirmed translations. Every run also cancels 24 captures in flight. The default is 12 cycles per phase at 4K. The maximum is 144.

The program draws a sample in its own window, places it on a 3840 × 2160 or 6016 × 3384 canvas, freezes the frame, clears the original text, and checks the 836 × 192 crop. It verifies the recognized English and checks for a Chinese result. **Bitmap** draws the sample directly in memory to isolate the capture step. The 6K run allows more time for display updates, so CPU averages across sizes are not directly comparable.

At checkpoints, the test pauses its own process for inspection with macOS `leaks` and `heap`. The monitor records aggregate counts, weak references to source images, frames and crops, open descriptor and socket counts when available, and helper activity. The tools discard raw diagnostic output. No heap dump or screen capture is written to the report.

Look in `checkpoints.jsonl`, `samples.csv`, and `summary.json`. The test fails on missing checkpoints, leaked blocks, retained test images, unexpected helpers at idle, or incomplete translations. A missing diagnostic result is an error. The measurements include the test harness and time spent at checkpoints. Clean checkpoints cannot rule out every leak.

## Exercise stalled OCR

```sh
python3 -B Tools/run.py interrupt build/interrupt
```

This uses the real OCR service and reader with a [deliberately stalled Vision substitute](../Tests/StalledVision.swift). The 300 ms test deadline keeps the run short. The test expects 80 active cancellations, 16 timeouts, 576 cancelled queued requests, and no lingering helper at the six checkpoints. Two input images remain intentionally in scope during this test.

## Check recognition and latency

```sh
python3 -B Tools/run.py ocr build/ocr
python3 -B Tools/run.py latency build/timings --runs 4
```

**OCR** renders 34 [public examples](Checks/Examples.swift) at 160, 192, and 240 pixels high. The 36 single-line English checks must match exactly. The other 66 cases cover mixed scripts, punctuation, short labels, and multiple lines. They are scored separately from the pass requirement. Use `accuracy.csv` to find mismatches by zero-based case number and height. The output contains no recognized text.

**Bilingual and multiline checks** use a separate [672-case set](Checks/Labels.swift). It includes the original 102 checks plus 570 generated images. This command prints exact-match counts only. Font and Vision updates can affect scores. Use a new folder for the test executables and compiler cache.

```sh
mkdir -p build
mkdir build/labels && bash Tools/compile.sh "$PWD/build/labels" labels && build/labels/Labels
```

For version 29 on macOS 27.3, the reference result was 637/672. The Mixed and ExtraMixed groups scored 113/120 and 34/48. No screen capture, language packs or keyboard access are required.

**Latency** starts a fresh process per run. Each run translates 12 different English sentences. The timer starts when a crop is confirmed on an already frozen synthetic 4K frame and ends when the local translation returns. It excludes keyboard and mouse input, frame acquisition, and result drawing. Restarting a helper does not clear system model caches. `latency.csv` separates crop, recognition, and translation times. The summary reports first and subsequent medians.

For a manual browser check, open [selection.html](Checks/selection.html) locally in Edge. Use the installed app and follow the three gestures on the page. It contains no scripts or network requests. The automated tests do not press a physical Fn key or verify every browser page.

## Rebuild the demo

```sh
python3 -B Tools/run.py demo build/walkthrough
```

The generator uses the app’s native settings view, frozen-screen hint, selection controls, and actual Apple translations. It draws the scenery, sample menu, pointer, and keystrokes. Its own sample windows may appear briefly. It uses no microphone or desktop recording.

| File under the output directory | Check |
| --- | --- |
| `assets/demo.mp4` | 18 seconds, 1680 × 1024, 540 decoded frames with verified timestamps, one video track, no audio |
| `assets/preview.png` | 137 animated PNG frames decoded and compared against the renderer |
| Eight stills in `assets/` | 1680 × 1024 PNGs with ancillary camera metadata removed |
| `contact.png` | 21 sampled frames for visual inspection |

Review the contact sheet, stills, and translations before publishing. Font rendering, translations, and compressed bytes can vary across systems. The command does not replace repository assets or publish anything.

## Interpreting failures

Run `python3 -B Tools/run.py COMMAND --help` for options. Each successful command writes `summary.json` and exits with status zero. Failed runs can leave partial evidence. Use a fresh folder when retrying. If a tool cannot access its own window, check the active display session. If the recognition or translation check fails, verify the local language packs and inspect the case number.

Run the separate [core checks](../Tests/verify.sh) with `bash Tests/verify.sh build/core` to compile and verify the app bundle, gestures, OCR protocol, timeout handling, and reader exit behavior.
