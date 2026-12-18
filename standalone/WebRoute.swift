import Foundation

struct WebRoute {
    let url: URL
    let browser: String?
    let followUp: String?

    private static let sites = [
        "b站":"www.bilibili.com", "哔哩哔哩":"www.bilibili.com", "bilibili":"www.bilibili.com",
        "百度":"www.baidu.com", "谷歌":"www.google.com", "google":"www.google.com",
        "github":"github.com", "知乎":"www.zhihu.com", "微博":"weibo.com",
        "小红书":"www.xiaohongshu.com", "抖音":"www.douyin.com", "淘宝":"www.taobao.com",
        "youtube":"www.youtube.com", "油管":"www.youtube.com", "deepseek":"www.deepseek.com"
    ]

    private static let searchHost = "search.bilibili.com"

    static func mentions(_ url:URL, in instruction:String) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        let text = instruction.lowercased().replacingOccurrences(of:#"谷歌浏览器|google\s*chrome"#,with:"",options:.regularExpression)
            .replacingOccurrences(of:#"b\s+站"#,with:"b站",options:.regularExpression)
        func contains(_ name: String) -> Bool {
            let safe = NSRegularExpression.escapedPattern(for:name)
            return text.range(of:#"(?<![a-z0-9_.-])\#(safe)(?![a-z0-9_.-])"#,options:.regularExpression) != nil
        }
        let domain = host == searchHost ? "bilibili.com" : (host.hasPrefix("www.") ? String(host.dropFirst(4)) : host)
        return contains(host) || contains(domain) || contains("www." + domain) || sites.contains { key, site in
            (site == domain || site == "www." + domain) && contains(key)
        }
    }

    // Filter common redirect parameters and action endpoints, including escaped forms.
    private static func canNavigate(_ url: URL) -> Bool {
        guard let parts = URLComponents(url:url,resolvingAgainstBaseURL:false) else { return false }
        var suffix = parts.percentEncodedPath + "?" + (parts.percentEncodedQuery ?? "") + "#" + (parts.percentEncodedFragment ?? "")
        for _ in 0..<3 {
            guard let next = suffix.removingPercentEncoding, next != suffix else { break }
            suffix = next
        }
        let actions = #"log[-_]?out|sign[-_]?out|delete|remove|unsubscribe|reset|payment|pay|checkout|purchase|redirect(?:_?uri|_?url|_?to)?|forward|jump|oauth2?"#
        let unsafeKeys = #"action|url|next|return(?:_?to|_?url)?|target|dest(?:ination)?|continue|callback|token|access_token"#
        let blocked = #"[\\\p{Cc}\p{Cf}]|%[a-f0-9]{2}|//|(?:javascript|data|file|https?):|[/&?#;=._-](?:\#(actions))(?:$|[/&?#;=._-])|[?&#;](?:\#(unsafeKeys))="#
        return suffix.range(of:blocked,options:[.regularExpression,.caseInsensitive]) == nil
    }

    // Validate the original authority before Foundation can repair malformed input.
    static func webURL(_ value: String) -> URL? {
        let label = #"[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?"#
        let pattern = #"^(?:(?i:https?)://)?(?:\#(label)\.)+[A-Za-z]{2,63}(?::[0-9]{1,5})?(?:[/?#].*)?$"#
        guard value.count <= 4096,
              value.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              value.range(of: #"[\\<>"\x60]|%(?![0-9A-Fa-f]{2})"#, options:.regularExpression) == nil,
              value.range(of:pattern, options:.regularExpression) != nil else { return nil }
        let explicit = value.lowercased().hasPrefix("https://") || value.lowercased().hasPrefix("http://")
        guard let url = URL(string:explicit ? value : "https://" + value),
              let host = url.host?.lowercased(), host.count <= 253,
              !["localhost","local","internal","lan"].contains(host.components(separatedBy:".").last ?? ""),
              (1...65535).contains(url.port ?? 443), canNavigate(url) else { return nil }
        return url
    }

    private static func target(_ token: String) -> URL? {
        let name = token.lowercased().replacingOccurrences(of:" ",with:"")
            .replacingOccurrences(of:#"(?:官网|网站|首页|主页|吧)$"#,with:"",options:.regularExpression)
        return webURL(sites[name] ?? token)
    }

    // Model suggestions may choose a page, but never supply new search data.
    static func destination(_ text: String, task: String) -> URL? {
        let value = text.trimmingCharacters(in:.whitespaces)
        guard !value.isEmpty, value.count <= 4096 else { return nil }
        let proposed = target(value) ?? parse(value)?.url
        if let requested = parse(task)?.url, requested.host == searchHost,
           let keyword = URLComponents(url:requested,resolvingAgainstBaseURL:false)?.queryItems?.first(where:{ $0.name == "keyword" })?.value {
            if [keyword,"搜索"+keyword,"搜一下"+keyword].contains(value) ||
               ["bilibili.com","www.bilibili.com",searchHost].contains(proposed?.host?.lowercased() ?? "") {
                return requested
            }
        }
        guard let url = proposed, url.port == nil || task.contains(value),
              let parts = URLComponents(url:url,resolvingAgainstBaseURL:false) else { return nil }
        if task.contains(value) { return url }
        guard parts.fragment == nil else { return nil }
        for item in parts.queryItems ?? [] {
            guard let term = item.value, !term.isEmpty, task.localizedCaseInsensitiveContains(term) else { return nil }
        }
        return url
    }

    private static func biliSearch(_ command: String, browser: String?) -> WebRoute? {
        let site = #"(?:b\s*站|哔哩哔哩|(?:https?://)?(?:www\.)?bilibili\.com/?|bilibili)"#
        let prefix = #"^(?:在\s*)?\#(site)\s*(?:上|里面?|中)?\s*[,，、；]?\s*(?:然后|再|接着|并且|并)?\s*(?:帮我|给我)?\s*"#
        guard let start = command.range(of:prefix,options:[.regularExpression,.caseInsensitive]) else { return nil }
        let rest = String(command[start.upperBound...])
        guard let verb = rest.range(of:#"^(?:搜索一下|搜一下|搜一搜|搜索|搜)\s*[:：]?\s*"#,options:.regularExpression) else { return nil }
        let keyword = rest[verb.upperBound...].trimmingCharacters(in:CharacterSet(charactersIn:"「」“”\""))
        guard !keyword.isEmpty else { return nil }
        if keyword.count > 120 || keyword.range(of:#"[,，；。]|然后|接着|再帮我|并(?:且|播放|打开|看看)|播放第"#,options:.regularExpression) != nil {
            return WebRoute(url:URL(string:"https://www.bilibili.com")!,browser:browser,followUp:rest)
        }
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = searchHost
        parts.path = "/all"
        parts.queryItems = [URLQueryItem(name:"keyword",value:keyword)]
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        guard let url = parts.url else { return nil }
        return WebRoute(url:url,browser:browser,followUp:nil)
    }

    static func parse(_ input: String) -> WebRoute? {
        guard input.count <= 4000, !input.contains(where: \.isNewline),
              input.range(of:#"算了|取消|停一下|等一下|(?:不要|别|不用|不必|无需|不许)(?:再)?(?:开|打|前往|访|去|进入|用|了|$)"#, options:.regularExpression) == nil else { return nil }
        var text = input.trimmingCharacters(in:.whitespaces)
        if text.hasSuffix("。") { text.removeLast() }
        func take(_ pattern: String) -> String? {
            guard let range = text.range(of:"^(?:\(pattern))", options:[.regularExpression,.caseInsensitive]) else { return nil }
            let prefix = String(text[range])
            text = text[range.upperBound...].trimmingCharacters(in:.whitespaces)
            return prefix
        }

        _ = take("麻烦你|麻烦|请你|请")
        _ = take("帮我|给我|替我")
        let verb = #"打开|开启|启动|访问|进入|前往|去|上|open\s+"#
        var requested = take(verb) != nil
        let via = take("使用|通过|用|在") != nil
        var browser: String?
        if let app = take(#"(?:Google\s*Chrome|Chrome|Safari|谷歌|苹果|默认)?\s*浏览器|(?:Google\s*Chrome|Chrome|Safari)(?![a-z0-9.-])"#) {
            let name = app.lowercased()
            if name.contains("chrome") || name.contains("谷歌") { browser = "chrome" }
            if name.contains("safari") || name.contains("苹果") { browser = "safari" }
            _ = take(#"(?:中|里|上)?\s*[,，、]?\s*(?:然后|再|并)?\s*(?:帮我|给我)?"#)
            requested = take(verb) != nil || requested
        } else if via { return biliSearch(text,browser:nil) }
        if requested { _ = take(#"(?:一下)?\s*[:：]?"#) }
        if !text.contains("，"), !text.contains("；"), let url = webURL(text),
           requested || input.trimmingCharacters(in:.whitespaces) == text {
            return WebRoute(url:url, browser:browser, followUp:nil)
        }
        if let search = biliSearch(text,browser:browser) { return search }
        guard requested else { return nil }
        // Split only explicit task boundaries. Preserve URL path case, query and fragment.
        let boundary = #"[,，；]\s*(?:然后|接着|再|并且|并)?|然后|接着|(?:并|再)?(?=帮我|看看|看一下|查看|找一下|搜一下|搜索)"#
        if let split = text.range(of:boundary,options:.regularExpression) {
            let first = text[..<split.lowerBound].trimmingCharacters(in:.whitespaces)
            let rest = text[split.upperBound...].trimmingCharacters(in:.whitespaces)
            if !rest.isEmpty, let url = target(first) {
                return WebRoute(url:url, browser:browser, followUp:rest)
            }
        }
        guard let url = target(text) else { return nil }
        return WebRoute(url:url, browser:browser, followUp:nil)
    }
}
