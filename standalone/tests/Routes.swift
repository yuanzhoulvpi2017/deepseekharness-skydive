import Foundation

func checkRoutes() {
    let bili = "https://www.bilibili.com"
    for input in ["请帮我打开 B 站。", "访问哔哩哔哩", "打开浏览器，进入B站", "用默认浏览器打开bilibili", "www.bilibili.com"] {
        let route = WebRoute.parse(input)
        precondition(route?.url.absoluteString == bili && route?.browser == nil && route?.followUp == nil, input)
    }
    let multi = WebRoute.parse("帮我用 Chrome 打开 B站，然后看看首页有什么视频")
    precondition(multi?.browser == "chrome" && multi?.url.absoluteString == bili && multi?.followUp == "看看首页有什么视频")
    precondition(WebRoute.parse("打开谷歌浏览器访问哔哩哔哩官网")?.browser == "chrome")
    for task in ["去B站搜一下周杰伦","在B站搜索周杰伦","打开 B 站，然后搜索周杰伦","请帮我用Chrome在哔哩哔哩上搜一下周杰伦","打开bilibili.com搜索周杰伦"] {
        let result = WebRoute.parse(task)!
        precondition(result.url.host == "search.bilibili.com" && result.url.path == "/all" && result.followUp == nil,task)
        precondition(URLComponents(url:result.url,resolvingAgainstBaseURL:false)?.queryItems == [URLQueryItem(name:"keyword",value:"周杰伦")])
        precondition(WebRoute.mentions(result.url,in:task))
        for model in ["B站","周杰伦","搜索周杰伦","https://www.bilibili.com",result.url.absoluteString] {
            precondition(WebRoute.destination(model,task:task) == result.url,model)
        }
    }
    let spaced = WebRoute.parse("用 Chrome 在 B 站搜索 DeepSeek")
    precondition(spaced?.browser == "chrome" && spaced?.url.absoluteString == "https://search.bilibili.com/all?keyword=DeepSeek" && spaced?.followUp == nil)
    let encoded = WebRoute.parse("用 Chrome 打开B站搜一下C++ &x=1")!
    precondition(encoded.browser == "chrome" && encoded.url.absoluteString.contains("C%2B%2B"))
    precondition(URLComponents(url:encoded.url,resolvingAgainstBaseURL:false)?.queryItems?.count == 1)
    precondition(WebRoute.parse("打开B站搜一下周杰伦然后播放第一条")?.followUp == "搜一下周杰伦然后播放第一条")
    precondition(WebRoute.destination("哔哩哔哩",task:"打开B站")?.absoluteString == bili)
    precondition(WebRoute.destination("www.bilibili.com/v/popular/all",task:"去B站看看热门")?.path == "/v/popular/all")
    precondition(WebRoute.destination("https://example.org/search?q=Books",task:"在example.org搜索Books")?.query == "q=Books")
    precondition(WebRoute.destination("https://example.org/search?q=secret",task:"在example.org搜索Books") == nil)
    precondition(!WebRoute.mentions(URL(string:bili)!,in:"打开bilibili.com.evil.org"))
    precondition(!WebRoute.mentions(URL(string:"https://example.org")!,in:"打开notexample.org"))
    precondition(!WebRoute.mentions(URL(string:"https://www.google.com")!,in:"请用谷歌浏览器打开B站"))
    let link = "http://example.org:8080/Aa/Bv?q=Test%20X&x=1,2#Part"
    let exact = WebRoute.parse("在 Safari 里打开 " + link)
    precondition(exact?.browser == "safari" && exact?.url.absoluteString == link)
    precondition(WebRoute.webURL("example.com/ABC")?.absoluteString == "https://example.com/ABC")
    for invalid in ["file:///tmp/test", "javascript:alert(1)", "data:text/plain,test", "https://user:pass@example.com",
                    "chrome://settings", "https://link.invalid\\@example.org", "//example.org", "example.org:70000",
                    "https://localhost/link", "http://127.0.0.1", "example..org", "example.org/%HA", "evil.com\nhttps://example.org",
                    "https://example.org/%6cogout", "https://example.org/path/delete/42", "https://example.org/?action=remove",
                    "https://example.org/?next=%2f%2fevil.org", "example.org/redirect?target=evil.org", "example.org/%252F%252Fevil.org"] {
        precondition(WebRoute.webURL(invalid) == nil && WebRoute.parse("打开" + invalid) == nil, invalid)
        precondition(WebRoute.destination(invalid,task:"请访问"+invalid) == nil,invalid)
    }
    for other in ["打开浏览器", "打开计算器", "别打开B站", "打开B站，然后算了", "打开B站\n别打开了",
                  "打开B站是什么意思", "我应该怎么打开B站", "打开B站伪装网站", "打开B站并发消息", "搜索 B站"] {
        precondition(WebRoute.parse(other) == nil, other)
    }
}
