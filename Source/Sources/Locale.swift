import Foundation

// 显示语言独立于翻译方向。原有服务标识、偏好与钥匙串账户名保持不变。
enum LanguageUI {
    static var chinese: Bool {
        get { UserDefaults.standard.bool(forKey: "uiChinese") }
        set { UserDefaults.standard.set(newValue, forKey: "uiChinese") }
    }
    static var name: String { L("Light Translate", "轻译") }
    static var permission: String {
        if #available(macOS 27.3, *) { return L("System & App Protection Override", "系统与App保护覆盖") }
        if #available(macOS 27, *) { return L("Device Control & Data Access", "设备控制和数据访问") }
        return L("Accessibility", "辅助功能")
    }
    static var permissionDetail: String {
        if #available(macOS 27.3, *) {
            return L("Allows control of your Mac and access to app data.", "允许控制整台 Mac 并访问应用数据，用于读取选中文字和响应快捷键。")
        }
        return L("Read selected text and respond to the trigger key.", "读取选中的文字，响应快捷键。")
    }
    static var screenPermission: String { L("Screen & System Audio Recording", "录屏与系统录音") }
}

func L(_ english: String, _ chinese: String) -> String {
    LanguageUI.chinese ? chinese : english
}

extension Provider {
    var title: String {
        switch self {
        case .apple: return L("Apple Translation", "Apple 本机翻译")
        case .baidu: return L("Baidu Translate", "百度翻译")
        default: return rawValue
        }
    }
}
extension Destination {
    var title: String {
        if LanguageUI.chinese { return rawValue }
        switch self {
        case .automatic: return "Chinese ↔ English (Auto)"
        case .chinese: return "Simplified Chinese"
        case .english: return "English"
        case .japanese: return "Japanese"
        case .korean: return "Korean"
        case .french: return "French"
        case .german: return "German"
        case .spanish: return "Spanish"
        }
    }
}
