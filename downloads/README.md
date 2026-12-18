# Light Translate 1.10.3 (28)

[**Download for Mac**](https://github.com/micros0612/Light-Translate/releases/download/v1.10.3-build28/Light-Translate-1.10.3-arm64.zip) &nbsp; / &nbsp; [SHA-256](https://github.com/micros0612/Light-Translate/releases/download/v1.10.3-build28/SHA256SUMS) &nbsp; / &nbsp; [Release notes](https://github.com/micros0612/Light-Translate/releases/tag/v1.10.3-build28) &nbsp; / &nbsp; [Installation and permissions](../Source/README.md#installation)

Requires an Apple Silicon Mac running macOS 26 or later. The app uses a local signature and has no Apple notarization. macOS may block it.

## Translate a menu before it disappears

Open the menu and hold **Fn** for 200 ms. When you see **Screen frozen**, right-drag from the button across the text. Press **Return** to translate. **Esc** discards the frame.

| Freeze | Select | Translate |
| :---: | :---: | :---: |
| [![Frozen menu with both mouse gestures](../assets/frozen.png)](../assets/frozen.png) | [![A box around Save Changes](../assets/menu.png)](../assets/menu.png) | [![Translation beside the closed menu](../assets/menu-result.png)](../assets/menu-result.png) |

[Watch the demo](../assets/demo.mp4?raw=1) or [see how to capture text in an image](../assets/region.png) and [view the result](../assets/image-result.png).

## Verify the download

Save the ZIP and [SHA256SUMS](https://github.com/micros0612/Light-Translate/releases/download/v1.10.3-build28/SHA256SUMS) from the same release in one folder. In Terminal, open that folder and run

```sh
shasum -a 256 -c SHA256SUMS
```

The expected result is `Light-Translate-1.10.3-arm64.zip: OK`. Older releases use the same filename. For **1.10.3 (28)** the SHA-256 digest is

```text
dcec2b8abcf8407d54b1d35103da9bbc141b5ba94e80b0fa43fa3d347a5b3dd9
```

The [repository copy](./Light-Translate-1.10.3-arm64.zip?raw=1) contains the same app. Quit Light Translate before replacing its entire bundle. Check permissions again after an upgrade. [Previous release](https://github.com/micros0612/Light-Translate/releases/tag/v1.10.3-build25)

## Performance

One Apple Silicon Mac with 10 logical cores ran macOS 27.3 and local English-to-Simplified-Chinese translation. The tests below measure different stages. Results vary with text, language, hardware, and model caches.

### From selection to translation

The timer started with a confirmed crop on an already frozen 4K frame. It covered cropping, starting the helper, text recognition, and translation. It excluded the key hold, screen capture, dragging, and drawing the result.

Each version ran four times with 12 single-line English samples per run. Restarting the process did not clear system model caches.

| Version | First result, median of 4 | First result, range | Next 44, median | Next 44, 95th percentile |
| --- | ---: | ---: | ---: | ---: |
| 1.10.3 (25) | 2,058 ms | 169–4,189 ms | 56.9 ms | 78.4 ms |
| **1.10.3 (28)** | **110 ms** | **108–115 ms** | **34.0 ms** | **40.9 ms** |

Short English lines can use faster recognition. Additional marks, multiple lines, mixed scripts, or low confidence can require the more expensive model. Small punctuation and mixed-language lines remain challenging. [How recognition works](../Source/README.md#how-lightocr-works)

### CPU and memory

| Workload in 1.10.3 (28) | Average CPU | Peak CPU over 1 s | Average memory | Peak memory |
| --- | ---: | ---: | ---: | ---: |
| 4K, 144 translations | 8.37% | 15.04% | 46.23 MiB | 85.99 MiB |
| 4K, 144 cancellations after capture | 2.96% | 5.94% | 12.21 MiB | 44.28 MiB |
| 6K, 72 translations | 5.42% | 10.37% | 47.60 MiB | 127.95 MiB |

The test program captured its own sample window and rendered the frozen frame at 3840 × 2160 or 6016 × 3384. The 6K run waited longer between frames, so average CPU across resolutions is not directly comparable. One logical core is 100%. Memory is the combined physical footprint of the test process and helper. Shared allocations may count twice. System translation services, the browser, WindowServer, and GPU work are excluded. Sampling can miss short spikes.

- **First setup.** In a separate run, preparing the accurate model took 12.16 seconds. The helper alone peaked at 99.69% CPU and 53.16 MiB. This cost can recur after an update.
- **Idle.** An earlier test copy of this version averaged about 0.01% CPU and used about 12.42 MiB during seconds 5–29 after restart. This was a short startup sample before the final hint redesign. [The previous one-hour observation covered version 1.10.3 (25)](https://github.com/micros0612/Light-Translate/blob/v1.10.3-build25/downloads/README.md#performance).
- **Leak checks.** The final 4K and 6K tests covered 216 translations, 216 cancellations after capture, and 48 during capture. The macOS `leaks` tool reported no leaks in the test process at 24 checkpoints. Tracked source images and crops were released. These checks cover the tested scenarios.

## Run the code checks

From the repository root, use a fresh output directory and an Apple toolchain with the macOS 26.4 SDK or later.

```sh
bash Tests/verify.sh build/check-28
```

The checks build and sign a local app, test selection and capture behavior, and exercise recognition boundaries, timeouts, and helper shutdown. They do not install the app or run the performance workloads above.
