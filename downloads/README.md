# Light Translate 1.10.3 (29)

[**Download for Mac**](https://github.com/micros0612/Light-Translate/releases/download/v1.10.3-build29/Light-Translate-1.10.3-arm64.zip) &nbsp; / &nbsp; [SHA-256](https://github.com/micros0612/Light-Translate/releases/download/v1.10.3-build29/SHA256SUMS) &nbsp; / &nbsp; [Release notes](https://github.com/micros0612/Light-Translate/releases/tag/v1.10.3-build29) &nbsp; / &nbsp; [Installation and permissions](../Source/README.md#installation)

Requires an Apple Silicon Mac running macOS 26 or later. The app uses a local signature and has no Apple notarization. macOS may block it.

## Translate a menu before it disappears

Open the menu and hold **Fn** for 200 ms. When you see **Screen frozen**, right-drag from the button across the text. Press **Return** to translate. **Esc** discards the frame.

| Freeze | Select | Translate |
| :---: | :---: | :---: |
| [![Frozen menu with both mouse gestures](../assets/frozen.png)](../assets/frozen.png) | [![A box around Save Changes](../assets/menu.png)](../assets/menu.png) | [![Translation beside the closed menu](../assets/menu-result.png)](../assets/menu-result.png) |

[Watch the demo](../assets/demo.mp4?raw=1) or [see how to capture text in an image](../assets/region.png) and [view the result](../assets/image-result.png).

## Verify the download

Save the ZIP and [SHA256SUMS](https://github.com/micros0612/Light-Translate/releases/download/v1.10.3-build29/SHA256SUMS) from the same release in one folder. In Terminal, open that folder and run

```sh
shasum -a 256 -c SHA256SUMS
```

The expected result is `Light-Translate-1.10.3-arm64.zip: OK`. Older releases use the same filename. For **1.10.3 (29)** the SHA-256 digest is

```text
3744f155d7fe4e960f06cb7854f42928db013abad08a678f3412170bcb282a84
```

The [repository copy](./Light-Translate-1.10.3-arm64.zip?raw=1) contains the same app. Quit Light Translate before replacing its entire bundle. Check permissions again after an upgrade. [Previous release](https://github.com/micros0612/Light-Translate/releases/tag/v1.10.3-build28)

## Performance

### Reading bilingual labels

A menu item such as `Camera 相机` used to come back as `Camera FET` in one of our tests. This version reads both parts. Short lines beneath a sentence are also less likely to move above it.

| Synthetic screenshots | 1.10.3 (28) | 1.10.3 (29) |
| --- | ---: | ---: |
| English sentences | 36/36 | 36/36 |
| English labels and phrases | 234/240 | 234/240 |
| Multiline English | 45/48 | 48/48 |
| Mixed English and Chinese | 7/120 | 113/120 |

Exact matches include spaces, punctuation, case and line breaks. The bilingual set uses 40 labels at three sizes. All seven remaining differences in this set involved spacing. Adding 48 harder examples brought the total to **147 of 168** exact matches for version 29. Of the 21 differences, 18 involved only spaces. The examples were used during development. Actual results depend on font, contrast and layout.

### Recognition time and memory

The comparisons below use matching test images on one Apple Silicon Mac running macOS 27.3. Each version ran four rounds per group. First results are medians for fixed opening samples in new helper processes. The operating system retained its caches. Subsequent times are averages after six warm-up requests.

| Workload | First result | Subsequent image | CPU time per image | Average memory | Peak memory |
| --- | ---: | ---: | ---: | ---: | ---: |
| English sentences (28) | 50.6 ms | 4.19 ms | 4.48 ms | 40.3 MiB | 42.3 MiB |
| English sentences (29) | 51.8 ms | 4.33 ms | 4.59 ms | 40.3 MiB | 42.8 MiB |
| Bilingual labels (28) | 102.0 ms | 28.79 ms | 16.48 ms | 66.2 MiB | 79.6 MiB |
| Bilingual labels (29) | 152.8 ms | 27.61 ms | 17.55 ms | 74.9 MiB | 92.8 MiB |

The first bilingual result took about 51 ms longer. Some of the faster responses from version 28 missed the Chinese text. These measurements cover the LightOCR process and local data transfer. They exclude screen capture, translation, display and other processes. [Earlier end-to-end tests for version 28](https://github.com/micros0612/Light-Translate/blob/v1.10.3-build28/downloads/README.md#performance) used a different workload.

### CPU use and cleanup

- **Continuous recognition.** With all 168 bilingual labels in a single session, version 29 averaged 27.49 ms per image and 89.64 MiB of physical memory, with a 116.80 MiB peak. At full speed the helper averaged 64.79% CPU. A separate test at ten images per second averaged 34.60% CPU. One logical core is 100%.
- **Idle.** The helper exited after about 6.3 seconds of inactivity in both test cycles and started again on the next request.
- **Leak checks.** Across 1,200 repeated bilingual requests, the macOS `leaks` tool reported zero leaked bytes at all five checkpoints. This test covered the recognition helper. It cannot rule out leaks in other workloads.

## Run the code checks

From the repository root, use a fresh output directory and an Apple toolchain with the macOS 26.4 SDK or later.

```sh
bash Tests/verify.sh build/check-29
```

The checks build and sign a local app, test selection, capture and reading order, and exercise recognition boundaries, timeouts, and helper shutdown. They leave the installed app alone. [Run the 672 synthetic OCR cases](../Tools/README.md#check-recognition-and-latency) separately to see scores for your Mac.
