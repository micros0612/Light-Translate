import Foundation
import AppKit
import CoreGraphics
import CoreText

// 固定样本只在内存中绘制。逐字符核对，包含空格、大小写及换行。
@main enum Labels {
    struct Sample {
        let group: String
        let text: String
        let h: Int
        let size: Int
        let sub: Int
        let dark: Bool
    }

    static func samples() -> [Sample] {
        var result = [Sample]()
        for h in [160, 192, 240] {
            for (i, text) in (Examples.english + Examples.mixed).enumerated() {
                result.append(Sample(group: i < Examples.english.count ? "Standard" : "Original",
                                     text: text, h: h, size: 46, sub: i > 25 ? 19 : 46, dark: false))
            }
        }
        let standard = [(192, 46, false), (172, 32, true), (288, 36, false)]
        let extra = [(182, 38, false), (294, 34, true)]
        func add(_ group: String, _ styles: [(Int, Int, Bool)], _ texts: [String]) {
            for (style, (height, size, dark)) in styles.enumerated() {
                for (i, text) in texts.enumerated() {
                    let sub = group == "Multiline" && i >= 8 ? [19, 16, 20][style] : size
                    let h = text.components(separatedBy: "\n").count == 3 ? max(height, 228) : height
                    result.append(Sample(group: group, text: text, h: h, size: size, sub: sub, dark: dark))
                }
            }
        }
        add("English", standard, [
            "File menu", "Light Translate", "Release Notes",
            "Launch at Login", "Choose Plan", "Sign In",
            "Enable GPU", "Turn on Wi-Fi", "Press F",
            "C++ and C#", "Use A+B", "Go Home",
            "Window 10", "Save as PDF", "PNG File",
            "Run QA", "Open AI", "Reset All",
            "Open in Finder", "Check for Updates", "Turn it off",
            "Quick Press", "Light Theme", "Screen frozen",
            "Hold Fn", "Select All", "Does Nothing",
            "New Tab", "Open the menu.", "Welcome to our app.",
            "No. 42", "Exit", "OK",
            "Press Esc to cancel.", "It costs $3.50.", "Read-only mode",
            "Mac OS", "Use the USB-C cable.", "Add 2 + 3",
            "Wi-Fi ON", "I saw a red car.", "Bring a map, please.",
            "The sky is clear today.", "Type your name.", "Use Option + F.",
            "Zoom 125%", "Light and dark", "Hi! How are you?",
            "Use SSL", "Wi-Fi 6", "Sort A-Z",
            "Font Size", "Change Password", "Done",
            "Name ID", "API key", "Version 2.1",
            "Text to Speech", "Edit PDF", "Ask AI",
            "Copy URL", "Download ZIP", "Home",
            "Reopen Last Tab", "Add a file.", "Do you need help?",
            "First try\nSecond try", "Other\nOptions", "System Settings",
            "Hello, world!", "Input Source", "Press F1",
            "UTF-8 text", "Step 2 of 4", "Three plus four is seven.",
            "Save a copy", "LAN IP", "Auto OFF",
            "Go to X", "Command + R"
        ])
        add("Mixed", standard, [
            "Language 语言", "中文 English", "English 中文",
            "Hello 世界", "Open 打开", "保存 Save",
            "Finder 设置", "切换到 English", "Download 下载文件",
            "Settings 设置", "中文 test 中文", "File 文件\nEdit 编辑",
            "Privacy 隐私", "Mac 应用程序", "Search 搜索",
            "English and 中文", "Camera 相机", "Photos 照片",
            "Message 消息", "账户 Account", "播放 Play",
            "确认 Confirm", "Cancel 取消", "文档 Documents",
            "Copy 复制", "Print 打印", "Apple 支持",
            "Mail 邮件", "网页 Web", "Audio 音频",
            "Display 显示器", "浏览器 Browser", "Send发送",
            "密码Password", "Video 视频 Settings", "Version 版本 3",
            "Help 帮助\nAbout 关于", "Before 之前\nAfter 之后", "软件更新 Update",
            "输入法 Input Source"
        ])
        add("Multiline", standard, [
            "Open the file now.\nClick Next", "Quit\nCancel", "Preview\nExport",
            "First line\nSecond line\nThird line", "Good morning.\nGood night.", "Read the news.\nMore information",
            "Edit\nSave As\nClose", "The cat is in the garden.\nThe door is open.", "The book is on the desk.\nhi",
            "The new window opens.\nOK", "Press Return to continue.\nGo", "The sky is blue.\nup",
            "Open a new file.\nYes", "Please close the door.\nno", "You can leave now.\nbye",
            "Click to learn more.\nHelp"
        ])
        add("Controls", standard, [
            "打开文件", "保存更改", "请稍后重试",
            "第一行\n第二行", "日本語", "こんにちは",
            "Bonjour le monde", "Français", "123.45",
            "1 + 2 = 3", "E-mail", "OK!",
            "中文菜单", "系统设置"
        ])
        add("ExtraEnglish", extra, [
            "Zoom 80%", "Scale 150%", "Hardware & I/O",
            "Tax: 5.25%", "A/B testing", "MacBook Air",
            "iCloud Drive", "USB 3.2 Gen 2", "Price $19.99",
            "C# Developer", "Highlight ALL", "Error 404",
            "Review Changes", "JPEG or HEIC", "AES-256",
            "See you at 9:45.", "Version 2.0 (beta)", "CPU 88% GPU 77%",
            "Password required", "Files and Folders", "Add to Library",
            "Quit App", "Press Enter\nto continue", "Read & Write\nRead Only"
        ])
        add("ExtraMixed", extra, [
            "iCloud设置", "网页URL", "Windows系统",
            "使用Safari", "关于Mac", "Apple账户",
            "App商店", "USB设备", "Markdown预览",
            "打开Finder", "PDF文件", "音频Audio",
            "MacBook 设备", "启用 JavaScript", "Safari 浏览器",
            "Network 网络", "打开文件 Open File", "高级 Advanced",
            "Export 导出", "Email 邮箱", "更多 More Options",
            "通知 Notifications", "Next 下一步\nBack 上一步", "主页 Home\n收藏 Favorites"
        ])
        add("ExtraControls", extra, [
            "今天天气很好", "请开启安全模式", "语言与地区",
            "正在载入", "关闭\n打开", "请输入密码",
            "下午 3:15", "电脑设置", "Ajustes del sistema",
            "Über diesen Mac", "コピー", "日本語入力"
        ])
        return result
    }

    static func main() throws {
        let cases = samples()
        precondition(cases.count == 672)
        let worker = Process()
        worker.executableURL = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("LightOCR")
        let input = Pipe(), output = Pipe()
        worker.standardInput = input
        worker.standardOutput = output
        try worker.run()
        let stream = input.fileHandleForWriting
        defer {
            try? stream.close()
            if worker.isRunning { worker.terminate() }
        }
        var counts = [String: Int](), hits = [String: Int]()
        for s in cases {
            try autoreleasepool {
                let w = 836, h = s.h
                let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                    bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                context.setFillColor(gray: s.dark ? 0.12 : 1, alpha: 1)
                context.fill(CGRect(x: 0, y: 0, width: w, height: h))
                let lines = s.text.components(separatedBy: "\n")
                for (i, part) in lines.enumerated() {
                    var attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: CGFloat(i == 1 ? s.sub : s.size))]
                    if s.dark { attributes[.foregroundColor] = NSColor.white }
                    let label = NSAttributedString(string: part, attributes: attributes)
                    let line = CTLineCreateWithAttributedString(label)
                    let gap = 60
                    let pos = h / 2 - 18 + (lines.count - 1) * gap / 2 - i * gap
                    precondition(CTLineGetTypographicBounds(line, nil, nil, nil) < Double(w - 50) && pos >= 16, s.group)
                    context.textPosition = CGPoint(x: 44, y: pos)
                    CTLineDraw(line, context)
                }
                let image = context.makeImage()!
                let frame = OCRFrame(image, bounds: CGRect(x: 0, y: 0, width: w/2, height: h/2), pointer: nil)
                try OCRPacket.send(frame.packet(colorSpace: image.colorSpace), to: stream)
                try OCRPacket.send(image.dataProvider!.data! as Data, to: stream)
                let reply = try SourceText(packet: OCRPacket.receive(from: output.fileHandleForReading))
                counts[s.group, default: 0] += 1
                if reply.text == s.text { hits[s.group, default: 0] += 1 }
            }
        }
        try stream.close()
        worker.waitUntilExit()
        guard worker.terminationStatus == 0 else { exit(1) }
        for key in counts.keys.sorted() {
            print(key, hits[key, default: 0], "/", counts[key, default: 0])
        }
        print("Total", hits.values.reduce(0, +), "/", cases.count)
    }
}
