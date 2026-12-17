# Light Translate 1.10.3 · 轻译

macOS 26 及以上的原生菜单栏翻译工具。构建 20 面向 Apple Silicon。默认英文，可在 General → App Language 切换简体中文。关闭设置窗口后仍可从菜单栏的文字气泡进入设置。

## 构建 20 的触发键

在 **通用 → 触发按键** 中可选 Fn、左 Option 或右 Option。首次使用默认 Fn（部分键盘标为 fn / 🌐）。旧版明确选过的左右 Option 会保留。切换即时生效，退出重开后保留选择。长按门槛仍为 200 毫秒。

轻译只对系统报告的对应修饰键响应，不更改 macOS 键盘设置。部分外接键盘在硬件内处理 Fn，不会向 Mac 发送该键。如果 Fn 触发了系统的切换输入法、表情或听写，或键盘不发送 Fn 事件，可在轻译中选择左或右 Option。参见 [Apple 键盘设置说明](https://support.apple.com/en-kz/guide/mac-help/-kbdm162/mac)。

## 安装与更新

- [下载和安装](../README.md)页面提供 Apple Silicon 版本。预编译应用仅做了本地签名，未使用 Developer ID 签名或经 Apple 公证。请确认来源，或检查源码后自行构建。
- 更新前退出上一版。应用首次取得两项权限后，会用合成文字准备一次高精度 OCR。准备期间可以翻译已选文字。
- 主程序与识别进程需要来自同一版本，请保持应用包完整。图片取词和框选只采集当前显示器的目标区域，允许在同一显示器跨窗口选取。

## 选区、框选及回收

- 已经选中文字时，按住指定的触发键约 200 毫秒便开始检查选区，松开不重复提交。无选区时保留松键取词与左、右拖动。继续拖动会取消尚未完成的检查。
- 读取选区时直接查询前台应用，优先取文档的跨行选区。支持网页富文本的文字标记范围和多个选区范围。仅沿指针、焦点所在控件的祖先查找。第三方应用若未开放选区信息，可能仍取不到完整内容。
- 读取失败时用小提示提供「框选翻译…」，点按钮才进入拖框。微信临时复制关闭，不沿用旧版本的开关。苹果邮件不使用临时复制。
- 选框四角为圆角方块，四边为短柄，命中时变色并切换方向光标。框内拖动位置，框外重新选择。关闭后约 4 秒回收选框窗口，10 秒回收译文窗口与会话，识别进程空闲约 6 秒后退出。
- 窄幅、单行英文的快速识别关闭语言纠正，低置信度或其他版式仍可走高精度识别。拼写、人名和标点需留意核对。

## 立即使用

- 默认显示英文。在 **General → App Language** 选择「简体中文」。在 **General → Trigger Key** 选择 Fn 或左、右 Option。轻点触发键不翻译。
- 在 General 的授权行点 **Allow…**。macOS 27.3 的控制项目名为 **System & App Protection Override**（系统与App保护覆盖），27.0 到 27.2 为 **Device Control & Data Access**，macOS 26 为 **Accessibility**。开启保护覆盖后，系统允许控制整台 Mac 和访问应用数据。请核对授权对象。仅使用手动输入时无需授予全局控制。
- 图片取词与框选还需为同一应用开启 **Screen & System Audio Recording**（录屏与系统录音）。轻译只在触发时请求目标区域的静态图像，不采集音频。按系统提示重新打开应用，点击 **Check Again**。
- 默认使用 **Apple Translation**。English & Chinese 已显示 **Ready** 时无需下载。需要时点 Download，由本人确认系统下载，也可在系统设置的「通用 → 语言与地区 → 翻译语言」管理离线包。详见 [Apple 的翻译说明](https://support.apple.com/zh-cn/guide/mac-help/mchldd8b3c15/27/mac/27)。
- 不开全局权限也可用 **Translate Text**，输入文字并按 ⌘↩。切换翻译服务时在 **Translation** 中选好引擎、目标语言和接口，填写所需凭据并点击 **Save & Use**。

## 操作

长按从按下当前触发键开始计时，达到 **200 毫秒** 后再按鼠标。与其他翻译工具并用时尽量错开触发键。

| 要做的事 | 手势 |
|---|---|
| 选中一个词或多段文字 | 长按触发键后按住左键拖选文字，松开鼠标翻译。拖动中先松开触发键也可以。需要原应用提供可读取的选区 |
| 译已有选区 | 正常选中文字，按住触发键达 200 毫秒即触发。选区优先于光标下的词 |
| 取光标下的词 | 没有选区时，将指针放到词上，长按再松开触发键。先读取可访问文本，必要时尝试识别附近小块画面 |
| 触控板框选 | 在系统已开启双指辅助点按时，长按触发键后双指轻点一次，松开触发键。出现拖动提示后，从任意起点单指按下并拖动，抬手调整。也可用菜单栏的 Translate Region… |
| 鼠标截图翻译 | 开启 Translate Region，长按触发键后在想要的起点按住鼠标右键拖动，松开进入调整。此时可松开触发键 |
| 调整截图范围 | 拖边或角改尺寸，拖框内移动，框外拖动重画。范围限制在起始屏幕。调整时屏幕内容仍是实时的 |
| 确认或取消 | 按 Return、点 Translate 或双击框内，才会截取最终范围一次。按 Esc 或点 Cancel 放弃 |
| 处理浮窗 | 扬声器读原文、复制按钮复制译文、齿轮打开设置。点击外部或按 Esc 关闭，长文可滚动 |
| 暂停或恢复 | 通过菜单栏 Pause / Resume 停用或启用全局监听，手动翻译仍然可用 |

**Appearance** 中可选 Frosted 毛玻璃或 Solid 纯色。窗口跟随系统深浅模式，浮窗尊重「减弱动态效果」和「降低透明度」。Show processing time 默认关闭，开启后显示发起处理到取得译文的耗时，不包含长按、拖动、调整、最终绘制时间。

## 引擎与配置

默认把中文译成英语，其他语言译成简体中文。也能固定为简体中文、英语、日语、韩语、法语、德语或西班牙语。短词和中英混排的语种判断可能出错。

| 服务 | 用户填写 | 发送方式 |
|---|---|---|
| [Apple 本机翻译](https://developer.apple.com/documentation/translation/translationsession) | 下载所需的两种语言 | 本机 Translation 框架，未安装时给出提示 |
| [百度通用文本翻译](https://fanyi-api.baidu.com/product/113) | APP ID、密钥 | 表单 POST，按[签名说明](https://developer.baidu.com/article/detail.html?id=3863400)用原文和随机盐计算 MD5，再编码。本版按 4,500 个 UTF-8 字节分段 |
| [Google Cloud Translation Basic v2](https://docs.cloud.google.com/translate/docs/reference/rest/v2/translate) | 已启用翻译服务的 API Key | JSON POST，使用 [X-Goog-Api-Key 请求头](https://docs.cloud.google.com/docs/authentication/api-keys-use) |
| [DeepL Free / Pro](https://developers.deepl.com/docs/getting-started/auth) | 对应版本的 API Key | 两个独立地址，使用 DeepL-Auth-Key 鉴权和[文本翻译 JSON](https://developers.deepl.com/api-reference/translate/request-translation) |

默认地址已填好。自定义地址需包含完整 HTTPS 请求路径，且兼容所选引擎的请求和返回格式。不能带查询参数、密钥或用户名，不跟随重定向。服务商和接口地址共同决定钥匙串条目。换地址时重新输入相应凭据，保存后输入框留空。同一已保存地址不改凭据时留空即可。密钥无需添加鉴权前缀。

## 邮件、微信选区与隐私

选中文字，把指针留在选区上并长按触发键。部分应用只画出高亮，未向系统提供可读取的文字。微信和邮件无法提供可读取的文字时，可松开触发键，点击小浮窗中的框选按钮，拖动并按 Return。若只取到一个词，可从菜单栏选择 Translate Region… 手动框选。也可长按触发键后双指点按，松开再单指拖框。

菜单栏 **Use Temporary Copy in WeChat This Session**（本次运行允许微信临时复制）每次启动均关闭。开启后，仅在微信位于前台、主动触发翻译且读取不到选区时，尝试向微信发送一次复制指令。为尽量保留原剪贴板，遇到图片、文件、标记为机密的条目等会跳过。检测到新文字后尝试还原原内容。焦点切换、复制延迟、其他应用并发复制等情况可能使还原失败或内容错误。剪贴板管理器、跨设备剪贴板可能保留或同步内容。请勿在敏感对话中启用。在线引擎会收到所取文字。

## 性能和隐私

- 闲置时只接收修饰键变化，不设轮询定时器、不监听剪贴板、不记录翻译历史。只在长按候选期间、选框调整和结果显示时接收相关事件。框选拖动按屏幕刷新率合并多余事件，最多每秒 60 帧，停止后不持续重绘。
- 屏幕图像由主程序通过 macOS ScreenCaptureKit 按需截取，经匿名管道交给应用内的 LightOCR，使用 Apple Vision 识别。确认框选后才准备识别进程，输入小图时先尝试单行英文快速识别。不符合条件的版式仍可转到多语种高精度识别。模糊、小字、混排或受保护画面可能无法识别。
- 相同坐标不代表内容相同。小图使用像素摘要及图像格式比对，最多复用 8 秒内的 8 份识别文字。识别缓存只保存摘要和文字，识别进程闲置退出时清空。独立短文本的译文最多缓存 64 条，保存服务设置时会重建翻译器。退出进程清空内存。
- Apple 本机翻译使用系统语言包。在线翻译会把识别、选取或输入的**文字**发给所选服务，图片留在本机。不会在失败时自动切换到云服务。已识别的密码控件拒绝直接取词，请勿框选敏感信息。
- 长选区按完整字符、句尾、空格及换行分段，沿用整段的翻译方向，依次提交并合并。服务本身、可用内存和原应用提供的选区仍有限制。长文使用云服务可能产生多次计费请求或触发限流。

衡量资源开销时将 QingTranslate 和 LightOCR 合计。内存看物理占用量和峰值，1 MiB 为 1,048,576 字节。CPU 看一段时间累计的用户态与内核态用时。1 秒内耗用 10 毫秒 CPU 相当于平均占用一个逻辑核心的 1%。静止时可以看到 0.0%，触发、合成、识别和翻译均有成本。统计不含系统服务、GPU 或其他应用。单次识别和翻译不能保证每秒低于 1%。

## 更新和回退

没有在线更新器。请完整保留应用包，两个进程的通信格式必须匹配。回到上一版时，退出新版再打开保留的旧版。偏好和钥匙串账户名称沿用，系统权限及钥匙串访问可能需要本人再次确认。

## 从源码构建

在本说明所在的 `Source` 目录执行下列命令，参数为一个新的输出目录。已有同名应用时构建会停止。构建机需要支持 macOS 26.4 或更新 SDK 的 Apple 命令行工具或 Xcode。产物面向构建机的 CPU 架构。没有第三方包。

```sh
./build.sh "../build/local"
```

输出目录内含 `Light Translate.app` 和本次构建缓存。请保留整个应用包，内含主程序 QingTranslate 和识别进程 LightOCR。重新签名、重新构建或更改位置后，系统可能要求重新授予权限。构建入口使用 Apple Swift 前端整模块编译、Clang 链接和本机签名。

| 文件 | 用途 |
|---|---|
| `Sources/Main.swift`、`AppController.swift` | 菜单栏生命周期、权限刷新、任务取消与显示时序 |
| `Sources/Trigger.swift`、`Region.swift` | 事件监听、长按、选框调整和确认 |
| `Sources/Reading.swift` | 辅助功能、单次屏幕取样和识别入口 |
| `Sources/OCRFrames.swift`、`OCRService.swift` | 分词、图像和文字传输、短时识别缓存、进程复用与回收 |
| `Worker/Reader.swift`、`VisionOCR.swift` | 读取本机管道、Vision 识别与指针匹配 |
| `Sources/Engines.swift` | 语种判断、钥匙串、接口、错误处理与内存缓存 |
| `Sources/Overlay.swift`、`Settings.swift`、`Locale.swift` | 浮窗、设置、手动翻译与中英界面 |
| `Resources` | 应用清单、图标源文件和打包用图标 |

交互参考 [Hover Translate 官网](https://hover-translate.com/)。调研过 [HoverLingo](https://github.com/pohodadi-max/HoverLingo) 和 [Kianzzz/hover-translate](https://github.com/Kianzzz/hover-translate)。代码和图标独立实现。
