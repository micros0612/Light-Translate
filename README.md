<p align="center">
  <img src="Source/Resources/Mark.svg" width="82" height="82" alt="">
</p>
<h1 align="center">Light Translate</h1>
<p align="center"><strong>Translate a sentence, a screenshot, or a menu that won’t stay open.</strong><br>
Hold Fn to freeze a menu. Translate the words even after it closes.</p>

<p align="center">
  <a href="https://github.com/micros0612/Light-Translate/releases/download/v1.10.3-build29/Light-Translate-1.10.3-arm64.zip"><strong>Download for Mac</strong></a> &nbsp; / &nbsp;
  <a href="assets/demo.mp4?raw=1">Watch the 18-second demo</a> &nbsp; / &nbsp;
  <a href="https://github.com/micros0612/Light-Translate/releases/tag/v1.10.3-build29">Release notes</a>
</p>
<p align="center"><sub>1.10.3 (29) &nbsp; / &nbsp; Apple Silicon &nbsp; / &nbsp; macOS 26 or later</sub></p>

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

## What’s new in 1.10.3 (29)

- **Read both languages on one line.** Capture labels like `Language 语言` or `Camera 相机` in a single box. Light Translate checks letter spacing to keep both parts together.
- **Keep short lines in order.** A brief reply is less likely to jump above the sentence it follows.
- **Consistent English recognition.** All 276 English sentences and labels in our comparison produced the same text as before.

On 120 synthetic bilingual labels, exact matches rose from **7 to 113**. In a broader set that included tightly spaced labels, **147 of 168** matched exactly. [See examples and limits](downloads/README.md#performance).

## Get started

1. [Download the app](https://github.com/micros0612/Light-Translate/releases/download/v1.10.3-build29/Light-Translate-1.10.3-arm64.zip) and [verify its checksum](downloads/README.md#verify-the-download). Quit the previous version, unzip the file, and move **Light Translate.app** to Applications. The app is locally signed and has no Apple notarization. macOS may block it. You can also [build from source](Source/README.md#build-from-source).
2. Open **General** from the menu bar. Download the English and Chinese language packs to use Apple Translation offline. The interface starts in English.
3. Choose your [permissions](Source/README.md#permissions). The shortcut requires access to control your Mac and read app data. Region translation also requires screen recording. **Translate Text** works without either permission.

**Screen images stay on your Mac.** Apple Vision reads the selected area locally. The app does not record audio. An optional cloud translation provider receives the text you ask it to translate.

## CPU and memory

In a test with 168 mixed English and Chinese labels on macOS 27.3, the recognition helper averaged **27.5 ms** per image and **89.6 MiB** of memory during consecutive requests. At a fixed ten images per second, it averaged **34.6% of one CPU core**. The helper exits after about six idle seconds.

The first bilingual result can take longer than in the previous version. [Compare timing, memory and CPU](downloads/README.md#performance).

[Run the performance tests or rebuild the demo](Tools/README.md)

[User guide](Source/README.md) &nbsp; / &nbsp; [Source](Source/) &nbsp; / &nbsp; [Tests](Tests/) &nbsp; / &nbsp; [Downloads](downloads/README.md)

<sub>The demo combines version 1.10.3 (28) panels and Apple translations with sample menus, illustrated scenery, and simulated mouse and keyboard input.</sub>
