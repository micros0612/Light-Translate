# Light Translate

[Download for Mac](https://github.com/micros0612/Light-Translate/releases/download/v1.10.3-build28/Light-Translate-1.10.3-arm64.zip) &nbsp; [Release notes](https://github.com/micros0612/Light-Translate/releases/tag/v1.10.3-build28) &nbsp; [Performance](../downloads/README.md#performance) &nbsp; [Build from source](#build-from-source)

Light Translate runs in the macOS menu bar. It opens in English. To change the interface language, choose **General → App Language**. This setting is independent of the translation direction.

## New in 1.10.3 (28)

Hold Fn to see both mouse gestures. This version also improves text selection in Microsoft Edge, speeds up recognition of single English lines, and stops a stalled recognition helper automatically.

## Installation

1. On an Apple Silicon Mac running macOS 26 or later, [verify the ZIP](../downloads/README.md#verify-the-download). The prebuilt app uses a local signature. It has no Developer ID signature or Apple notarization, so macOS may block it.
2. Quit the old version, unzip the download, and move **Light Translate.app** to Applications. Keep the app bundle intact so the main app and its text recognition helper use the same communication format.
3. Open Light Translate and click the speech bubble in the menu bar. In **General**, check **English & Chinese**. If needed, click **Download** and confirm the system prompt. Once the status reads **Ready**, you can use Apple Translation offline for this language pair.
4. In **General → Trigger Key**, choose **Fn**, **Left Option**, or **Right Option**. Changes take effect immediately. New installs use Fn. An existing Option preference carries over.

Some keyboards handle Fn in hardware. If your Mac does not receive the key, or the Globe key switches input sources, opens emoji, or starts dictation, try either Option key. Light Translate leaves your [macOS keyboard settings](https://support.apple.com/guide/mac-help/-kbdm162/mac) unchanged.

[![General settings with Fn selected and offline translation ready](../assets/overview.png)](../assets/overview.png)

## Permissions

**Manual translation requires neither permission.** Choose **Translate Text**, enter text, and press Command–Return.

| Feature | Access required |
| --- | --- |
| Global shortcuts and selected text | **System & App Protection Override** on macOS 27.3. This allows control of the Mac and access to app data. The app labels this permission **Device Control & Data Access** on 27.0–27.2 and **Accessibility** on macOS 26. |
| Region translation | The above permission plus **Screen & System Audio Recording**. The app requests a single frame of the display under the pointer. It does not record audio. |

Use **Allow…** in General for the features you want. Review the app name in System Settings, reopen Light Translate if prompted, then click **Check Again**. With region translation enabled and both permissions granted, the app prepares accurate recognition in the background with synthetic text. It remembers successful preparation for the current version. Initial preparation can briefly increase CPU and memory use. You can translate selected text while this runs.

## Gestures

Hold the trigger key for **200 ms**. A short tap does nothing. On a frozen screen, a small guide highlights the mouse button for each gesture. It disappears as soon as you drag.

| Action | Gesture |
| --- | --- |
| Translate selected text | Select a word or passage, then hold the key. Translation begins without waiting for key release. |
| Select while holding | Hold the key, then drag with the left mouse button. Once dragging begins you can let go of the key. Release the mouse to translate. |
| Capture a menu | Open the menu and hold the key. When **Screen frozen** appears, follow **Right-drag to capture** to draw a box. You can start on the button that opened the menu. |
| Use a trackpad | Enable two-finger secondary click in macOS. Hold the key, tap with two fingers, then release the key. When prompted, press and drag with one finger. |
| Change the region | Drag a corner or edge to resize. Drag inside the box to move it or outside to draw a new one. |
| Translate or cancel | Press Return, click **Translate**, or double-click inside the box to translate. Press Esc or click **Cancel** to discard the capture. |
| Use the result | Listen to the original, copy the translation, or open settings. Scroll longer passages. Press Esc or click outside to dismiss. |
| Pause shortcuts | Choose **Pause** in the menu bar. Manual translation remains available. Choose **Resume** to restore shortcuts. |

### Capturing a disappearing menu

Enable **Translate Region** in General. At the hold threshold, the app requests one frame from the display under the pointer. Wait for **Screen frozen** before you right-drag. A menu may close when the overlay takes focus, but the selection still uses that first frame. If you let go without starting a selection, the app discards the frame. You can also choose **Translate Region…** in the menu bar.

The app uses the control type returned during its selection check. A recognized button or menu item can hand focus to the overlay after the frame arrives and the app confirms there is no selected text. Ordinary text still supports left-dragging. Custom controls may omit their type, and the app cannot recover a menu that vanished before the capture.

Resizing never requests a second frame. To switch displays, cancel and start again. Cancelling, switching apps or Spaces, or putting the Mac to sleep dismisses the overlay and cancels pending work. Turning off **Translate Region** prevents the long press from capturing a full frame.

### When an app hides its selection

Light Translate asks the frontmost app for its current selection. It supports multiline selections, web text markers, and multiple ranges where available. It checks the controls under the pointer and at keyboard focus, plus their ancestors. Starting a drag cancels any pending lookup. Hovering over a word does not translate it.

In Microsoft Edge, the app checks the web selection at the pointer and keyboard focus. For both selection gestures it retries briefly if the browser has yet to expose the text. Edge selection uses macOS accessibility APIs and leaves the clipboard and browser settings alone.

Some apps draw a highlight without exposing the text. Use region translation in that case. Light Translate skips selection reads in recognized password fields. Avoid drawing a box over sensitive information.

**Use Temporary Copy in WeChat This Session** is off at every launch. When enabled, it sends one copy command only if WeChat is in front, you request a translation, and the selection is unavailable. It skips images, files, and items marked confidential. It tries to restore the clipboard, but timing, focus changes, clipboard managers, and cross-device sync can affect or retain the contents. Avoid this option for sensitive conversations. Apple Mail never uses this fallback.

## Translation settings

Automatic mode translates Chinese into English and other languages into Simplified Chinese. You can choose a fixed target of Simplified Chinese, English, Japanese, Korean, French, German, or Spanish. Detection can be unreliable for very short or mixed-language text.

Open **Translation**, choose a provider and target, enter any required details, then click **Save & Use**.

| Provider | Setup | How it works |
| --- | --- | --- |
| [Apple Translation](https://developer.apple.com/documentation/translation/translationsession) | Install the source and target languages. | Translates on your Mac. Missing language packs prompt a download. |
| [Baidu Translate](https://fanyi-api.baidu.com/product/113) | App ID and secret | Signed form requests, split at 4,500 UTF-8 bytes. [Signing details](https://developer.baidu.com/article/detail.html?id=3863400) |
| [Google Cloud Translation Basic v2](https://docs.cloud.google.com/translate/docs/reference/rest/v2/translate) | API key with translation enabled | JSON requests with the [X-Goog-Api-Key header](https://docs.cloud.google.com/docs/authentication/api-keys-use). |
| [DeepL Free or Pro](https://developers.deepl.com/docs/getting-started/auth) | API key for your plan | Separate endpoints with DeepL authentication and [JSON translation requests](https://developers.deepl.com/api-reference/translate/request-translation). |

The default endpoints are prefilled. A custom endpoint must include the full HTTPS path and support the selected provider’s request and response formats. Omit usernames, credentials, and query parameters from the URL. The app does not follow redirects.

Keychain entries are specific to the provider and endpoint. Enter a key without its authentication prefix. Fields clear after saving. Leave them blank to reuse the current credentials at the same endpoint, or enter credentials again after changing the address.

Online providers receive selected, recognized, or typed **text**. Images stay on the Mac. Light Translate never falls back to a cloud provider automatically. It splits long passages at character, sentence, space, or line boundaries, keeps the translation direction, and joins the results. Online requests can incur charges or hit rate limits.

## Appearance

Choose **Frosted** or **Solid**. Both follow the system appearance. Result panels respect Reduce Motion and Reduce Transparency. **Show processing time** measures the interval from processing to receipt of the translation. It excludes the hold gesture, selection, adjustment, and final drawing time.

## How LightOCR works

LightOCR is the small Swift helper bundled with Light Translate. It runs [Apple Vision](https://developer.apple.com/documentation/vision/recognizing-text-in-images) on your Mac. The helper extracts text. The main app sends that text to the translation provider you selected.

1. The main app uses ScreenCaptureKit to capture one frame in memory. A four-byte pixel buffer alone takes about 16.25 MiB at 2560 × 1664 or 31.64 MiB at 3840 × 2160. Layers, cropping, and recognition need extra memory.
2. When you confirm, the app copies just the selected pixels and sends them through a local pipe to LightOCR. For narrow crops up to 256 pixels high, the helper tries fast English recognition. It accepts a single English phrase only after checking the text and the area outside the detected line. Extra marks, low confidence, or a complex background trigger accurate multilingual recognition. Accuracy still depends on image quality.
3. LightOCR returns the recognized text through a second pipe. To avoid repeating work on identical small crops, the app can hold up to eight recent results for eight seconds. The cache contains image digests, format details, and text. The worker exits and the cache clears after about six idle seconds.

Each recognition request has a 30-second limit, including time in the queue and pipe transfers. Initial setup allows 90 seconds for warm-up. If recognition stalls or you cancel it, the app stops the active helper and gives it 300 ms to exit before forcing it to stop. The next request can start a new helper. The app never resends a timed-out image automatically. LightOCR also exits if the app quits mid-request.

Small glyphs, blurred text, names, punctuation, mixed scripts, and protected content can be difficult to recognize. For short, ambiguous menu titles, automatic mode may retry as English when the detected language pair is unavailable and English–Chinese is installed. For some keyboard commands, Apple Translation receives extra context while the panel preserves the original wording.

The app keeps up to 64 short translations in memory and writes no translation history. Saving provider settings rebuilds the translator. Selection and result windows are released after roughly four and ten idle seconds, respectively. While idle, the app listens for modifier changes without polling the clipboard. Drag updates follow the display refresh rate up to 60 frames per second.

[See timings, CPU, memory, and leak checks for 1.10.3 (28)](../downloads/README.md#performance). Include both `QingTranslate` and `LightOCR` when measuring the app’s CPU time and memory footprint.

## Updates and rollback

Updates are manual. Quit the running version before replacing the complete app bundle. To roll back, install a [previous build](https://github.com/micros0612/Light-Translate/releases/tag/v1.10.3-build25). The app uses the same preference and Keychain names across builds. Changing the signature or location can cause macOS to request permissions or Keychain access again.

## Build from source

Use Xcode or Apple command line tools with the macOS 26.4 SDK or later. From the repository root, use fresh output directories.

```sh
bash Source/build.sh build/local
bash Tests/verify.sh build/check-28
```

The build script uses the Swift frontend, Clang, and local code signing. It targets the build Mac’s architecture and needs no third-party packages. It stops if the destination already contains the app. The output includes **Light Translate.app** and the build cache. Keep both executables inside the app.

| Source | Responsibility |
| --- | --- |
| [Main](Sources/Main.swift) and [AppController](Sources/AppController.swift) | Menu bar, permissions, cancellation, and presentation |
| [Trigger](Sources/Trigger.swift), [Region](Sources/Region.swift), and [FrozenRegion](Sources/FrozenRegion.swift) | Key events, selection, capture, cropping, and cleanup |
| [Reading](Sources/Reading.swift) | Accessibility selection and screen capture |
| [OCRFrames](Sources/OCRFrames.swift) and [OCRService](Sources/OCRService.swift) | Packet format, local pipes, caching, and worker lifetime |
| [Reader](Worker/Reader.swift) and [VisionOCR](Worker/VisionOCR.swift) | Image decoding and Apple Vision requests |
| [Engines](Sources/Engines.swift) | Language detection, providers, Keychain, and translation cache |
| [Overlay](Sources/Overlay.swift), [Settings](Sources/Settings.swift), and [Locale](Sources/Locale.swift) | Result panel, manual translation, preferences, and interface languages |
| [Resources](Resources/) | App metadata and icons |

### Acknowledgments

[Hover Translate](https://hover-translate.com/) informed the interaction design. We also reviewed [HoverLingo](https://github.com/pohodadi-max/HoverLingo) and [Kianzzz/hover-translate](https://github.com/Kianzzz/hover-translate). Light Translate has its own implementation and icon.
