<p align="center">
  <img src="Source/Resources/Mark.svg" width="82" height="82" alt="">
</p>
<h1 align="center">Light Translate</h1>
<p align="center"><strong>Translate a sentence, a screenshot, or a menu that won’t stay open.</strong><br>
Hold Fn to freeze a menu. Translate the words even after it closes.</p>

<p align="center">
  <a href="https://github.com/micros0612/Light-Translate/releases/download/v1.10.3-build28/Light-Translate-1.10.3-arm64.zip"><strong>Download for Mac</strong></a> &nbsp; / &nbsp;
  <a href="assets/demo.mp4?raw=1">Watch the 18-second demo</a> &nbsp; / &nbsp;
  <a href="https://github.com/micros0612/Light-Translate/releases/tag/v1.10.3-build28">Release notes</a>
</p>
<p align="center"><sub>1.10.3 (28) &nbsp; / &nbsp; Apple Silicon &nbsp; / &nbsp; macOS 26 or later</sub></p>

[![Freeze a menu, select a sentence, and translate words in an image](assets/preview.png)](assets/demo.mp4?raw=1)

## One key, two gestures

| For | On your Mac |
| --- | --- |
| [Selected text](assets/selection.png) | Highlight a word or sentence and hold <kbd>Fn</kbd> for 200 ms. The translation appears as you hold. |
| [A passage on a web page](assets/lookup.png) | Hold <kbd>Fn</kbd> first, then drag with the left mouse button. Release the mouse to translate. |
| [A menu or image](assets/frozen.png) | Hold <kbd>Fn</kbd> until **Screen frozen** appears. Right-drag from the button or across the image. Press <kbd>Return</kbd> to translate or <kbd>Esc</kbd> to cancel. |

The menu can close while you draw. Light Translate keeps the frame you saw when you held the key. Adjust the edges as often as you like.

On a trackpad, hold the key, tap with two fingers, then drag with one finger. You can also use either Option key in [General → Trigger Key](assets/overview.png).

| Capture a menu | Read the translation |
| :---: | :---: |
| [![A box drawn from the menu button to Save Changes](assets/menu.png)](assets/menu.png) | [![The Chinese translation of Save Changes beside the closed menu](assets/menu-result.png)](assets/menu-result.png) |

## What’s new in 1.10.3 (28)

- **Faster English screenshots.** In a controlled test of single English lines, the median time to the first translation fell to **110 ms** from 2,058 ms in version 1.10.3 (25). The median for subsequent translations was **34 ms**.
- **Better text selection in Microsoft Edge.** Both gestures now give the page a moment to make its selection available. The clipboard stays untouched.
- **Clearer controls.** The frozen screen shows which mouse button selects text and which captures an area. If recognition stalls, a timeout lets the next request start with a fresh helper.

## Get started

1. [Download the app](https://github.com/micros0612/Light-Translate/releases/download/v1.10.3-build28/Light-Translate-1.10.3-arm64.zip) and [verify its checksum](downloads/README.md#verify-the-download). Quit the previous version, unzip the file, and move **Light Translate.app** to Applications. The app is locally signed and has no Apple notarization. macOS may block it. You can also [build from source](Source/README.md#build-from-source).
2. Open **General** from the menu bar. Download the English and Chinese language packs to use Apple Translation offline. The interface starts in English.
3. Choose your [permissions](Source/README.md#permissions). The shortcut requires access to control your Mac and read app data. Region translation also requires screen recording. **Translate Text** works without either permission.

**Screen images stay on your Mac.** Apple Vision reads the selected area locally. The app does not record audio. An optional cloud translation provider receives the text you ask it to translate.

## CPU and memory

Measured on one Apple Silicon Mac running macOS 27.3. CPU uses one logical core as 100%. The table includes the test app and its recognition helper.

| 4K workload | Average CPU | Peak CPU¹ | Average memory | Peak memory |
| --- | ---: | ---: | ---: | ---: |
| 144 translations | 8.37% | 15.04% | 46.23 MiB | 85.99 MiB |
| 144 cancellations | 2.96% | 5.94% | 12.21 MiB | 44.28 MiB |

¹ Peaks use a one-second window. Initial model preparation is separate and can briefly use a full core. All 24 leak checks were clear across 4K and 6K tests. [See conditions, timing boundaries, and limitations](downloads/README.md#performance).

[Run the performance tests or rebuild the demo](Tools/README.md)

[User guide](Source/README.md) &nbsp; / &nbsp; [Source](Source/) &nbsp; / &nbsp; [Tests](Tests/) &nbsp; / &nbsp; [Downloads](downloads/README.md)

<sub>The demo combines version 1.10.3 (28) panels and Apple translations with sample menus, illustrated scenery, and simulated mouse and keyboard input.</sub>
