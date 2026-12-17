<p align="center">
  <img src="Source/Resources/Mark.svg" width="86" height="86" alt="">
</p>
<h1 align="center">Light Translate</h1>
<p align="center"><strong>Translate text, menus, and images on your Mac.</strong><br>
Hold Fn to freeze a menu. Read the translation even after the menu closes.</p>

<p align="center">
  <a href="https://github.com/micros0612/Light-Translate/releases/download/v1.10.3-build25/Light-Translate-1.10.3-arm64.zip"><strong>Download for Mac</strong></a> &nbsp;&nbsp;
  <a href="assets/demo.mp4?raw=1">Watch the 18-second demo</a> &nbsp;&nbsp;
  <a href="https://github.com/micros0612/Light-Translate/releases/tag/v1.10.3-build25">Release notes</a>
</p>

<p align="center"><sub>Version 1.10.3 &nbsp; / &nbsp; Build 25 &nbsp; / &nbsp; Apple Silicon &nbsp; / &nbsp; macOS 26 or later</sub></p>

[![A frozen menu, a selected sentence, and an illustration with text, translated in place](assets/preview.png)](assets/demo.mp4?raw=1)

## Try it

| To translate | What to do |
| --- | --- |
| A [word](assets/lookup.png) or sentence | Select the text and hold <kbd>Fn</kbd> for 200 ms. The translation appears beside the selection. |
| A menu or popover | Hold <kbd>Fn</kbd> until **Screen frozen** appears. Right-drag from the button or menu to select an area, then press <kbd>Return</kbd>. |
| Text in an image | Freeze the screen and draw a box. Drag the edges to refine it. Press <kbd>Return</kbd> to translate or <kbd>Esc</kbd> to cancel. |

On a trackpad, hold the trigger key, tap with two fingers, release the key, then drag with one finger. Prefer Option? Choose either side in [General → Trigger Key](assets/overview.png).

| Selected text | Text in an image |
| :---: | :---: |
| [![An English sentence with its translation just below](assets/selection.png)](assets/selection.png) | [![A line of text selected in an illustration of a lake](assets/region.png)](assets/image-result.png) |

## Get started

1. [Download the ZIP](https://github.com/micros0612/Light-Translate/releases/download/v1.10.3-build25/Light-Translate-1.10.3-arm64.zip) and [verify its SHA-256 checksum](downloads/README.md#verify-the-download). Quit any previous version, unzip, and move **Light Translate.app** to Applications. The app is locally signed and has not been notarized by Apple. macOS may block it. You can also [build from source](Source/README.md#build-from-source).
2. Open **General** from the menu bar. The interface starts in English. Download the English and Chinese language packs for offline translation with Apple Translation.
3. Enable only the features you need. The global shortcut requires permission to control your Mac and access app data. Region translation also needs screen recording access. **Translate Text** works without either permission. [Review permissions](Source/README.md#permissions)

**Your screen stays on your Mac.** With region translation enabled, holding the trigger key captures one frame of the display under the pointer. Only the area you confirm goes to Apple Vision for text recognition. The app does not record audio. If you choose a cloud provider, it receives the text to translate.

## CPU and memory

One hour of mostly idle use with occasional screen translation on a 10-core Apple Silicon Mac. Samples were taken once per second.

| Metric | One-hour result | Sampled peak |
| --- | ---: | ---: |
| CPU, one logical core = 100% | 0.060% mean | 17.87% |
| CPU, share of all 10 cores | ≈ 0.006% mean | ≈ 1.79% |
| Main app memory | 31.61 MiB median | 68.66 MiB |
| App and OCR helper combined | 31.61 MiB median | 111.83 MiB |

All five leak checks were clear. A separate 4K test covered 144 translations and 168 cancellations. [See the measurements and test conditions](downloads/README.md#performance)

[User guide](Source/README.md) &nbsp; [Source](Source/) &nbsp; [Tests](Tests/) &nbsp; [Downloads](downloads/README.md)

<sub>The demo combines native Build 25 panels and Apple translations with an illustrated scene, sample menu, and simulated pointer and keystrokes.</sub>
