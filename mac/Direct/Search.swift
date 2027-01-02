import AppKit

// For an explicit web search the model only sees the command bar. It cannot
// construct arbitrary URLs, navigate other apps or send any other screen text.
enum WebSearch {
    // Normalize only the command prefix. Preserve the exact search phrase,
    // including spaces in English, punctuation in names and + signs in C++.
    private static let filler = CharacterSet.whitespacesAndNewlines.union(
        CharacterSet(charactersIn: "，,。！？?!、：:；;…～~\u{200B}\u{FEFF}"))
    private static let prefix = try! NSRegularExpression(pattern:
        #"^(?:嗯|那个|你好|桐木)?(?:请|麻烦|能不能|可以)?(?:你)?(?:帮我|帮忙|给我|替我)?(?:在网上|上网|联网|用浏览器|打开浏览器|用必应)?(?:搜索一下|搜索下|搜一下|搜一搜|搜索|搜下|搜)"#)
    static func keywords(_ instruction: String) -> String? {
        let phrase = instruction.trimmingCharacters(in: filler)
        var tight = ""
        var ends: [String.Index] = []
        var pos = phrase.startIndex
        while pos < phrase.endIndex, ends.count < 35 {
            let c = phrase[pos]
            pos = phrase.index(after: pos)
            if c.unicodeScalars.allSatisfy({ filler.contains($0) }) { continue }
            tight.append(c)
            ends += Array(repeating: pos, count: String(c).utf16.count)
        }
        guard let match = prefix.firstMatch(in: tight, range: NSRange(location: 0, length: tight.utf16.count)),
              match.range.length > 0 else { return nil }
        var query = String(phrase[ends[match.range.length - 1]...]).trimmingCharacters(in: filler)
        if let first = query.first, let last = query.last,
           ["「」","“”","\"\"","『』"].contains(String([first,last])), query.count > 1 {
            query = String(query.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }
        let local = ["剪贴板","当前","屏幕","页面","窗口","本地","邮件","联系人","聊天记录",
                     "文件夹","密码","密钥","验证码","我的","这个","这段","然后","并且","并打开","并点击","并发送","并下载",
                     "帮我搜","通讯录","相册","私钥","银行卡","身份证","剪切板","@","/Users/"]
        guard (1...100).contains(query.count), !local.contains(where: query.contains),
              query.rangeOfCharacter(from: .controlCharacters) == nil,
              query.rangeOfCharacter(from: CharacterSet(charactersIn: "，。；！？")) == nil,
              query.rangeOfCharacter(from: .alphanumerics) != nil else { return nil }
        return query
    }

    // Ambiguous speech should never be interpreted as an unrelated click.
    static func needsClarification(_ input: String) -> Bool {
        let value = input.trimmingCharacters(in: filler)
        if value.hasPrefix("点击") || value.hasPrefix("在当前") || value.hasPrefix("输入") { return false }
        return value.range(of: #"^(?:请|麻烦)?(?:你)?(?:帮我|给我|替我)?(?:上网|联网)?(?:搜|收一下|收下)"#,
                           options: .regularExpression) != nil
    }

    @MainActor static func inputImage(_ view: NSView) throws -> Data {
        view.layoutSubtreeIfNeeded()
        let h = min(36, view.bounds.height)
        let rect = NSRect(x: 0, y: view.isFlipped ? 0 : view.bounds.height - h, width: view.bounds.width, height: h)
        guard let rep = view.bitmapImageRepForCachingDisplay(in: rect) else { throw Stop("暂时无法读取输入框") }
        view.cacheDisplay(in: rect, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { throw Stop("无法读取指令") }
        return data
    }

    static func url(for instruction: String, action: Action) throws -> URL {
        guard let expected = keywords(instruction), action.kind == "type",
              let text = action.text?.trimmingCharacters(in: filler),
              text == expected || text == expected.trimmingCharacters(in: filler) else { throw Stop("未确认搜索词，请简化指令后重试") }
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "www.bing.com"
        parts.path = "/search"
        parts.queryItems = [URLQueryItem(name: "q", value: expected)]
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { throw Stop("无法打开搜索") }
        return url
    }
}
