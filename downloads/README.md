# Light Translate 1.10.3

**Build 25** for Apple Silicon running macOS 26 or later.

[**Download for Mac**](https://github.com/micros0612/Light-Translate/releases/download/v1.10.3-build25/Light-Translate-1.10.3-arm64.zip) &nbsp; [SHA-256](https://github.com/micros0612/Light-Translate/releases/download/v1.10.3-build25/SHA256SUMS) &nbsp; [Watch the demo](../assets/demo.mp4?raw=1) &nbsp; [Installation and permissions](../Source/README.md#installation)

## What changed

- **Freeze a menu.** Hold the trigger key for 200 ms to request a single frame. Once **Screen frozen** appears, you can right-drag from a button, even if its popover closes. Press Return to translate or Esc to cancel.
- **Select exactly what you mean.** Highlight text before holding the key, or hold it first and left-drag. Build 25 removes automatic word lookup on hover, so pointing at a label no longer triggers a translation.
- **Adjust the crop without another capture.** Resizing the box keeps the original frame. Confirming copies only the selected pixels. Cancelling releases the frame.

| Freeze | Select | Translate |
| :---: | :---: | :---: |
| [![A menu preserved on screen](../assets/frozen.png)](../assets/frozen.png) | [![A selection drawn from the menu button](../assets/menu.png)](../assets/menu.png) | [![The translation of Save Changes](../assets/menu-result.png)](../assets/menu-result.png) |

We verified the button gesture on the Light Theme popover in Raycast. Custom controls, protected content, and menus that close before the frame arrives can still prevent capture.

## Verify the download

The app is locally signed and has not been notarized by Apple. macOS may prevent it from opening. Download the ZIP and [SHA256SUMS](SHA256SUMS) to the same folder. In that folder, run the following command.

```sh
shasum -a 256 -c SHA256SUMS
```

The expected result is `Light-Translate-1.10.3-arm64.zip: OK`. Builds 20 and 25 share a filename. Use the checksum from the [Build 25 release](https://github.com/micros0612/Light-Translate/releases/tag/v1.10.3-build25) before installing.

To roll back, quit Light Translate and replace the entire app with [Build 20](https://github.com/micros0612/Light-Translate/tree/v1.10.3/downloads). macOS may ask for permission again.

## Performance

We sampled Build 25 on a 10-core Apple Silicon Mac running macOS 27.3 with Apple Translation. The hour included **3,601 samples** at roughly one-second intervals, including both endpoints. The app ran continuously with no gaps in the samples.

| Elapsed time | Mean CPU | Peak CPU | Median app memory | Peak app memory | Peak with OCR |
| --- | ---: | ---: | ---: | ---: | ---: |
| 0–15 min | 0.214% | 17.87% | 31.61 MiB | 68.66 MiB | 111.83 MiB |
| 15–30 min | 0.001% | 0.04% | 31.61 MiB | 31.61 MiB | 31.61 MiB |
| 30–45 min | 0.023% | 4.34% | 31.61 MiB | 32.74 MiB | 32.74 MiB |
| 45–60 min | 0.002% | 0.11% | 31.56 MiB | 31.56 MiB | 31.56 MiB |
| **Full hour** | **0.060%** | **17.87%** | **31.61 MiB** | **68.66 MiB** | **111.83 MiB** |

**Workload.** The OCR helper was present in 20 samples, all in the first 15 minutes. The app spent most of the hour idle. The resource counters do not tell us how many translations or cancellations took place.

**CPU.** The measurements include user and kernel time for the app and its OCR helper. One fully occupied logical core counts as 100%. The peak is the highest average over a single sampling interval. Dividing by 10 gives an approximate 0.006% average and 1.79% peak across the machine. This treats performance and efficiency cores equally.

**Memory.** We measured physical footprint in MiB (1,048,576 bytes). The combined peak sums the two processes at the same instant. Shared resources may count twice. These measurements exclude system translation services, window compositing, and GPU work. Brief spikes can fall between samples.

**Leak checks.** Median app memory was 31.41 MiB in the first five minutes and 31.56 MiB in the last five. The macOS `leaks` tool found no leaks at the start of the hour or at any of the four 15-minute checks. At those four checks, no frozen frames, selection views, or result panels remained live. The `CGImage` count stayed at 104.

## Repeated 4K captures

A separate test used a 3840 × 2160 image in a controlled window. It covered **144 region translations** and **168 cancellations**. Of those cancellations, 144 came after capture and 24 while capture was in progress. For each translation, the test checked crop boundaries, recognized text, and the Chinese translation.

All tracked source images, canvases, and crops were released. None of the 13 checks detected a leak. These results cover this Mac and these workloads. Other apps, display setups, and longer sessions may behave differently.

## Run the code checks

With Xcode or Apple command line tools providing the macOS 26.4 SDK or later, run this from the repository root with a fresh output directory.

```sh
bash Tests/verify.sh build/check-25
```

The script checks the signature, core behavior, OCR communication, settings, translations, trigger keys, and frozen frames. It does not install the app. The hour of monitoring and the 4K workload were separate tests.
