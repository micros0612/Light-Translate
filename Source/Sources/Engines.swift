import Foundation
import CryptoKit
import NaturalLanguage
import Security
import Translation

enum Provider: String, CaseIterable {
    case apple = "Apple 本机翻译"
    case baidu = "百度翻译"
    case google = "Google Cloud"
    case deepLFree = "DeepL Free"
    case deepLPro = "DeepL Pro"

    var address: String {
        switch self {
        case .apple: return ""
        case .baidu: return "https://fanyi-api.baidu.com/api/trans/vip/translate"
        case .google: return "https://translation.googleapis.com/language/translate/v2"
        case .deepLFree: return "https://api-free.deepl.com/v2/translate"
        case .deepLPro: return "https://api.deepl.com/v2/translate"
        }
    }

    var guide: String {
        switch self {
        case .apple: return "https://support.apple.com/zh-cn/guide/mac-help/intl163/mac"
        case .baidu: return "https://fanyi-api.baidu.com/product/113"
        case .google: return "https://docs.cloud.google.com/translate/docs/reference/rest/v2/translate"
        case .deepLFree, .deepLPro: return "https://developers.deepl.com/docs/getting-started/auth"
        }
    }
}

enum Destination: String, CaseIterable {
    case automatic = "中文译成英语，其他译成中文"
    case chinese = "简体中文"
    case english = "英语"
    case japanese = "日语"
    case korean = "韩语"
    case french = "法语"
    case german = "德语"
    case spanish = "西班牙语"

    func code(for provider: Provider) -> String {
        switch self {
        case .automatic: preconditionFailure("先根据原文确定目标语种")
        case .chinese:
            switch provider {
            case .apple: return "zh-Hans"
            case .baidu: return "zh"
            case .google: return "zh-CN"
            default: return "ZH-HANS"
            }
        case .english: return "en"
        case .japanese: return provider == .baidu ? "jp" : "ja"
        case .korean: return provider == .baidu ? "kor" : "ko"
        case .french: return provider == .baidu ? "fra" : "fr"
        case .german: return "de"
        case .spanish: return provider == .baidu ? "spa" : "es"
        }
    }
}

struct TranslationOptions: Hashable {
    var provider: Provider
    var destination: Destination
    var address: String

    static func current() -> TranslationOptions {
        let defaults = UserDefaults.standard
        let provider = Provider(rawValue: defaults.string(forKey: "provider") ?? "") ?? .apple
        let destination = Destination(rawValue: defaults.string(forKey: "destination") ?? "") ?? .automatic
        return TranslationOptions(provider: provider, destination: destination, address: savedAddress(provider))
    }

    static func savedAddress(_ provider: Provider) -> String {
        UserDefaults.standard.string(forKey: "address." + provider.rawValue) ?? provider.address
    }

    func save() {
        let defaults = UserDefaults.standard
        defaults.set(provider.rawValue, forKey: "provider")
        defaults.set(destination.rawValue, forKey: "destination")
        if provider != .apple { defaults.set(address, forKey: "address." + provider.rawValue) }
    }

    func endpoint() throws -> URL {
        guard let url = URL(string: address), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else {
            throw Notice(L("Enter a full HTTPS endpoint without credentials, query parameters or fragments.", "请填写 HTTPS 接口完整地址，不要带账号、密钥、查询参数或片段。"))
        }
        return url
    }

    // 地址是鉴权范围的一部分。换代理时必须单独填入密钥。
    var account: String { provider.rawValue + "@" + address }
}

struct Credential: Codable {
    let appID: String
    let secret: String

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "local.qingtranslate.credentials",
         kSecAttrAccount as String: account]
    }

    func save(for account: String) throws {
        let fields = [kSecValueData as String: try JSONEncoder().encode(self)]
        let query = Self.query(account)
        var status = SecItemUpdate(query as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(fields) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Notice(L("Could not save to Keychain (\(status)). Check your login keychain.", "钥匙串写入失败（\(status)）。请确认登录钥匙串可用。")) }
    }

    static func load(for account: String) throws -> Credential {
        var query = query(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            throw Notice(L("Add credentials for this endpoint in Translation settings.", "未能读取此接口的凭据。请在「翻译服务」中填写密钥并保存。"))
        }
        return try JSONDecoder().decode(Credential.self, from: data)
    }
}

enum CloudAPI {
    static func request(for text: String, target: Destination, options: TranslationOptions,
                        credential: Credential, salt: String) throws -> URLRequest {
        let provider = options.provider
        let code = target.code(for: provider)
        var request = URLRequest(url: try options.endpoint(), timeoutInterval: 12)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        switch provider {
        case .baidu:
            guard text.utf8.count <= 6000 else { throw Notice(L("Baidu accepts up to 6,000 UTF-8 bytes per request.", "百度单次最多提交 6,000 个 UTF-8 字节，请分段翻译。")) }
            // 签名使用原始 UTF-8，随后才按表单编码，避免 +、&、换行改变原文。
            let raw = credential.appID + text + salt + credential.secret
            let digest = Insecure.MD5.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
            let fields = [("q", text), ("from", "auto"), ("to", code), ("appid", credential.appID),
                          ("salt", salt), ("sign", digest)]
            let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
            let body = fields.map { key, value in
                key + "=" + (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
            }.joined(separator: "&")
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(body.utf8)
        case .google:
            request.setValue(credential.secret, forHTTPHeaderField: "X-Goog-Api-Key")
            request.httpBody = try JSONSerialization.data(withJSONObject: ["q": text, "target": code, "format": "text"])
        case .deepLFree, .deepLPro:
            request.setValue("DeepL-Auth-Key " + credential.secret, forHTTPHeaderField: "Authorization")
            let payload: [String: Any] = ["text": [text], "target_lang": code.uppercased()]
            request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        case .apple: preconditionFailure("本机翻译无需构造请求")
        }
        return request
    }

    static func translation(_ data: Data, status: Int, provider: Provider) throws -> String {
        switch status {
        case 200..<300: break
        case 401, 403: throw Notice(L("Check your API key, service access and endpoint.", "认证失败，请检查密钥、服务权限与接口地址。"))
        case 429, 456: throw Notice(L("Rate or quota limit reached. Check your service plan.", "请求频率或用量超限，请检查服务配额。"))
        case 300..<400: throw Notice(L("Enter the final HTTPS address. Redirects are disabled.", "接口返回重定向，请填写最终 HTTPS 地址。"))
        default: throw Notice(L("\(provider.title) returned HTTP \(status). Check the endpoint.", "\(provider.rawValue) 返回 HTTP \(status)。请检查接口配置与服务状态。"))
        }
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        var translated: String?
        switch provider {
        case .baidu:
            if let raw = json?["error_code"], let code = Int(String(describing: raw)), code != 52000 {
                let hint: String
                switch code {
                case 52003, 54001: hint = L("Verify the APP ID, secret and translation access.", "请核对 APP ID 和密钥，并确认已开通通用文本翻译。")
                case 54003: hint = L("Too many requests. Try again later.", "请求过快，请稍后再试。")
                case 54004: hint = L("Check the account balance.", "请检查翻译账户余额。")
                default: hint = L("Check the Baidu dashboard.", "请检查百度翻译控制台。")
                }
                throw Notice(L("Baidu error \(code). \(hint)", "百度错误 \(code)。\(hint)"))
            }
            let rows = json?["trans_result"] as? [[String: Any]]
            translated = rows?.compactMap { $0["dst"] as? String }.joined(separator: "\n")
        case .google:
            let body = json?["data"] as? [String: Any]
            let rows = body?["translations"] as? [[String: Any]]
            translated = rows?.first?["translatedText"] as? String
        case .deepLFree, .deepLPro:
            let rows = json?["translations"] as? [[String: Any]]
            translated = rows?.first?["text"] as? String
        case .apple: break
        }
        guard let translated, !translated.isEmpty else { throw Notice(L("No translation received. Check the response format.", "接口没有返回有效译文，请核对所选服务的响应格式。")) }
        return translated
    }
}

// 自定义端点不可把带有原文及凭据的请求重定向至其他地址。
private final class DirectOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct TranslationResult {
    let text: String
    let target: Destination
}

// 长选区沿段落、句尾或空白拆分。按完整字符计数，保留换行，不截断末尾。
struct TextPart {
    let input: String
    let separator: String

    static func split(_ text: String, limit: Int = 4500) -> [TextPart] {
        var output = [TextPart]()
        var rest = text[...]
        while !rest.isEmpty {
            var index = rest.startIndex
            var natural: String.Index?
            var space: String.Index?
            var count = 0
            while index < rest.endIndex {
                let character = rest[index]
                let next = rest.index(after: index)
                let bytes = rest[index..<next].utf8.count
                if count + bytes > limit && count > 0 { break }
                count += bytes
                if count > limit / 2 {
                    if character.isWhitespace { space = index }
                    if character.isNewline { natural = index }
                    if "。！？!?".contains(character) || (character == "." && next < rest.endIndex && rest[next].isWhitespace) { natural = next }
                }
                index = next
            }
            let end = index == rest.endIndex ? index : (natural ?? space ?? index)
            var next = end
            while next < rest.endIndex && rest[next].isWhitespace { next = rest.index(after: next) }
            output.append(TextPart(input: String(rest[..<end]), separator: String(rest[end..<next])))
            rest = rest[next...]
        }
        return output
    }
}

actor Translator {
    private var activeSession: URLSession?
    private var network: URLSession {
        if let activeSession { return activeSession }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        let session = URLSession(configuration: config, delegate: DirectOnly(), delegateQueue: nil)
        activeSession = session
        return session
    }

    deinit {
        // 带重定向代理的会话需明确失效。只用 Apple 本机翻译时不创建会话。
        activeSession?.finishTasksAndInvalidate()
    }

    private var local: TranslationSession?
    private var recent: [(String, TranslationOptions, TranslationResult, Bool)] = []

    static func language(of text: String) -> String {
        // 孤立的英文短词常被判成另一种拉丁语系语言，优先满足英汉查词。
        if text.allSatisfy({ $0.isASCII && !$0.isWhitespace }) { return "en" }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        let detected = recognizer.dominantLanguage
        // 中文短句中的英文产品名容易左右自动判断，例如「先按 Option 再拖动」。
        if text.contains(where: { $0.isLetter && $0.isASCII }), text.contains(where: { !$0.isASCII }) {
            let han = text.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) }.count
            if han >= 2 && detected != .japanese && detected != .korean {
                let latin = text.filter { $0.isASCII && $0.isLetter }.count
                if 2 * han >= latin { return "zh-Hans" }
                // 中英界面短句更偏向英语，仍保留独立识别出的其他主要语种。
                if recognizer.languageHypotheses(withMaximum: 3)[.english] != nil { return "en" }
            }
        }
        return detected?.rawValue ?? "en"
    }

    // 框选的短菜单名有时会被猜成未安装的语种。只在英文也是靠前候选、首选不明确时考虑英文。
    static func ambiguousMenu(_ text: String) -> Bool {
        let words = text.split(separator: " ")
        guard (2...4).contains(words.count), words.allSatisfy({ word in
            word.first?.isUppercase == true && word.allSatisfy { $0.isASCII && $0.isLetter }
        }) else { return false }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        let guesses = recognizer.languageHypotheses(withMaximum: 2)
        return guesses[.english] != nil && (guesses.values.max() ?? 1) < 0.5
    }

    // 独立的键盘命令缺少上下文，Escape 容易被译成“逃生”。只给本机译文补充按键语义，保留 OCR 原文。
    static func keyboardContext(_ text: String) -> String {
        let command = #"(?m)^(Trigger|Press|Release|Hold|Tap|Send) (Escape|Caps Lock|Return|Enter|Tab|Shift|Control|Option|Command|Delete|Space)(?=[ \t]*(?:[({（][^\r\n]{1,4}[)}）])?[ \t]*$)"#
        return text.replacingOccurrences(of: command, with: "$1 the $2 key", options: .regularExpression)
    }

    func translate(_ text: String, options: TranslationOptions, confirmedEnglish: Bool = false,
                   fromRegion: Bool = false) async throws -> TranslationResult {
        if let cached = recent.last(where: { $0.0 == text && $0.1 == options && $0.3 == fromRegion }) { return cached.2 }
        try Task.checkCancellation()
        var source = confirmedEnglish ? "en" : Self.language(of: text)
        if fromRegion, options.provider == .apple, options.destination == .automatic,
           source != "en", Self.ambiguousMenu(text) {
            let availability = LanguageAvailability()
            let to = Locale.Language(identifier: "zh-Hans")
            if await availability.status(from: .init(identifier: source), to: to) != .installed,
               await availability.status(from: .init(identifier: "en"), to: to) == .installed {
                source = "en"
            }
            try Task.checkCancellation()
        }
        var target = options.destination
        if target == .automatic { target = source.hasPrefix("zh") ? .english : .chinese }
        if text.utf8.count <= 4500 {
            let phrase = fromRegion && options.provider == .apple && source == "en" && target == .chinese
                ? Self.keyboardContext(text) : text
            let result = try await translatePart(phrase, options: options, source: source, target: target)
            // 仅缓存独立的短文本。长选区中的片段沿用整段的语向，不和单独取词共用缓存。
            if text.utf8.count <= 2048 {
                if recent.count == 64 { recent.removeFirst() }
                recent.append((text, options, result, fromRegion))
            }
            return result
        }
        var combined = ""
        for piece in TextPart.split(text) {
            try Task.checkCancellation()
            if !piece.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let result = try await translatePart(piece.input, options: options, source: source, target: target)
                combined += result.text
            } else {
                combined += piece.input
            }
            combined += piece.separator
        }
        return TranslationResult(text: combined, target: target)
    }

    private func translatePart(_ text: String, options: TranslationOptions, source: String,
                               target: Destination) async throws -> TranslationResult {
        let translated: String
        if options.provider == .apple {
            let from = Locale.Language(identifier: source)
            let to = Locale.Language(identifier: target.code(for: .apple))
            if from.languageCode == to.languageCode {
                throw Notice(L("The source and target match. Choose a different language or Auto.", "原文和目标语言相同。请切换目标语言或使用自动互译。"))
            }
            if local?.sourceLanguage != from || local?.targetLanguage != to {
                if #available(macOS 26.4, *) {
                    local = TranslationSession(installedSource: from, target: to, preferredStrategy: .lowLatency)
                } else {
                    local = TranslationSession(installedSource: from, target: to)
                }
            }
            do {
                translated = try await local!.translate(text).targetText
            } catch {
                try Task.checkCancellation()
                let status = await LanguageAvailability().status(from: from, to: to)
                if status == .unsupported { throw Notice(L("Apple does not support this language pair.", "Apple 暂不支持该语言对，请尝试其他翻译服务。")) }
                if status == .supported { throw Notice(L("Download both languages in System Settings → General → Language & Region → Translation Languages.", "请先下载原文和译文的语言包。前往「系统设置 → 通用 → 语言与地区 → 翻译语言」。")) }
                throw Notice(L("Check the downloaded languages or try a different translation service.", "本机翻译暂时无法完成，请检查语言包或切换服务。"))
            }
        } else {
            let credential = try Credential.load(for: options.account)
            let request = try CloudAPI.request(for: text, target: target, options: options,
                                               credential: credential, salt: String(UInt64.random(in: 1...UInt64.max)))
            try Task.checkCancellation()
            let (data, response) = try await network.data(for: request)
            translated = try CloudAPI.translation(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0,
                                                  provider: options.provider)
        }
        try Task.checkCancellation()
        return TranslationResult(text: translated, target: target)
    }
}
