# 轻译 · Light Translate

**留在原来的窗口，读懂生词、长句和图片里的字。**

长按 <kbd>Fn</kbd>，译文就出现在原文旁。装好中英语言包，断网也能翻译。

[**下载 Mac 版**](downloads/Light-Translate-1.10.3-arm64.zip?raw=1) · [下载 18 秒演示（MP4）](assets/demo.mp4?raw=1) · [使用与构建指南](Source/README.md)

适用于 Apple Silicon · macOS 26 及以上 · 1.10.3（构建 20）· 本地签名，未经 Apple 公证

[![轻译操作演示。指向 sunrise 查看“日出”，选中整句翻译，再框选图片中的英文。](assets/preview.png)](assets/lookup.png)

## 三种用法

| 读到什么 | 怎么翻译 |
| --- | --- |
| 一个生词 | 指向单词，长按 <kbd>Fn</kbd> 后松开。点浮窗里的扬声器听原文。 |
| 一段文字 | 先选中文字，再长按 <kbd>Fn</kbd>。在浮窗中一键复制译文。 |
| 图片里的字 | 长按 <kbd>Fn</kbd>，按住鼠标右键拖框。松开后调整范围，按 <kbd>回车</kbd> 翻译，按 <kbd>Esc</kbd> 取消。 |

| 选中整句 | 框选图片 · [查看译文](assets/image-result.png) |
| :---: | :---: |
| [![英文选区和整句译文](assets/selection.png)](assets/selection.png) | [![图片框选和翻译按钮](assets/region.png)](assets/region.png) |

用触控板时，也可以从菜单栏选择「框选翻译…」，单指按下拖框。

长按门槛为 **200 毫秒**。远程桌面或外接键盘未传递 Fn 时，可在 [通用设置](assets/overview.png) 切换到左或右 Option。

## 第一次用

> **安装提示**　预编译包仅在本地签名，未使用 Developer ID 签名或通过 Apple 公证。macOS 可能阻止打开。请先确认来源并核对 [SHA-256](downloads/SHA256SUMS)，也可[从源码构建](Source/README.md#从源码构建)。

1. 解压，把 **Light Translate.app** 拖入「应用程序」。从菜单栏打开设置，在 **General → App Language** 选择简体中文。
2. 选择 **Apple 本机翻译**。在「通用」查看「中英语言包」，未就绪时点「准备语言包」。
3. 按需授权，按系统提示重开轻译，点「重新检测」。只用手动翻译可跳过授权。

### 权限与隐私

- 全局取词需要系统控制权限。部分 macOS 版本称为「系统与 App 保护覆盖」，允许控制整台 Mac 和访问应用数据。
- 图片取词和框选还需「录屏与系统录音」。轻译只在触发时截取局部画面，在本机识别图片，不录音。
- 默认使用 Apple 本机翻译。主动改用百度、Google Cloud 或 DeepL 后，待译文字会发给所选服务。

## 1.10.3 更新

- 首次使用默认 Fn，保留已选的左、右 Option。
- 修复反复截图翻译后图像对象持续累积的问题。
- 更新系统权限名称，修正语言包下载后的状态显示。

[源码](Source/) · [离线测试](Tests/verify.sh) · [构建与验证](downloads/README.md)

<sub>截图和无声视频使用构建 20 的原生界面与 Apple 本机译文。湖景、指针和按键用于演示操作。</sub>
