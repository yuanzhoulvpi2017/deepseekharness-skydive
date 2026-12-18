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
    precondition(WebRoute.parse("去B站搜一下周杰伦")?.followUp == "搜一下周杰伦")
    let link = "http://example.org:8080/Aa/Bv?q=Test%20X&x=1,2#Part"
    let exact = WebRoute.parse("在 Safari 里打开 " + link)
    precondition(exact?.browser == "safari" && exact?.url.absoluteString == link)
    precondition(WebRoute.webURL("example.com/ABC")?.absoluteString == "https://example.com/ABC")
    for invalid in ["file:///tmp/test", "javascript:alert(1)", "data:text/plain,test", "https://user:pass@example.com",
                    "chrome://settings", "https://link.invalid\\@example.org", "//example.org", "example.org:70000",
                    "https://localhost/link", "http://127.0.0.1", "example..org", "example.org/%HA", "evil.com\nhttps://example.org"] {
        precondition(WebRoute.webURL(invalid) == nil && WebRoute.parse("打开" + invalid) == nil, invalid)
    }
    for other in ["打开浏览器", "打开计算器", "别打开B站", "打开B站，然后算了", "打开B站\n别打开了",
                  "打开B站是什么意思", "我应该怎么打开B站", "打开B站伪装网站", "打开B站并发消息", "搜索 B站"] {
        precondition(WebRoute.parse(other) == nil, other)
    }
}
