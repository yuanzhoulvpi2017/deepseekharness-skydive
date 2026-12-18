import Foundation
import Security

struct Issue: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum APIKey {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.yuanzhoulvpi2017.SkydiveMac",
        kSecAttrAccount as String: "api.deepseek.com"
    ]
    static func read() throws -> String {
        if let key = ProcessInfo.processInfo.environment["DEEPSEEK_API_KEY"], !key.isEmpty { return key }
        var item: CFTypeRef?
        var lookup = query
        lookup[kSecReturnData as String] = true
        let status = SecItemCopyMatching(lookup as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data, let key = String(data:data, encoding:.utf8) else {
            throw Issue("请在菜单栏「Skydive 设置」中填写 DeepSeek API Key。打开浏览器、计算器等本地指令无需密钥。")
        }
        return key
    }
    static func save(_ key: String) throws {
        let status: OSStatus
        if key.isEmpty {
            status = SecItemDelete(query as CFDictionary)
            if status == errSecItemNotFound { return }
        } else {
            guard !key.contains(where: { $0.isWhitespace }) else { throw Issue("密钥不能包含空白字符") }
            let fields = [kSecValueData as String: Data(key.utf8)]
            let result = SecItemUpdate(query as CFDictionary, fields as CFDictionary)
            status = result == errSecItemNotFound
                ? SecItemAdd(query.merging(fields){ _, b in b } as CFDictionary, nil) : result
        }
        if status != errSecSuccess { throw Issue("无法更新登录钥匙串（\(status)）") }
    }
}

struct Decision: Decodable {
    let action: String
    var text: String?
    var app: String?
    var id: Int?
}

enum DeepSeek {
    static func body(system:String, user:String) throws -> Data {
        let messages: [[String:Any]] = [["role":"system","content":system],["role":"user","content":user]]
        return try JSONSerialization.data(withJSONObject:[
            "model":"deepseek-flash","thinking":["type":"disabled"],"messages":messages,
            "response_format":["type":"json_object"],"max_tokens":1024
        ])
    }

    static func call(system:String, user:String) async throws -> Decision {
        var request = URLRequest(url:URL(string:"https://api.deepseek.com/chat/completions")!,timeoutInterval:35)
        request.httpMethod = "POST"
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.setValue("Bearer " + (try APIKey.read()),forHTTPHeaderField:"Authorization")
        request.httpBody = try body(system:system,user:user)
        try Task.checkCancellation()
        let session = URLSession(configuration:.ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data,response) = try await session.data(for:request)
        try Task.checkCancellation()
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw Issue([401:"密钥无效，请检查 Skydive 设置",402:"DeepSeek API 余额不足",429:"请求过快，请稍后重试"][status] ?? "DeepSeek API 请求失败（\(status)）")
        }
        return try parse(data)
    }

    static func parse(_ data:Data) throws -> Decision {
        guard let json = try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let choices = json["choices"] as? [[String:Any]],
              let message = choices.first?["message"] as? [String:Any],
              let content = message["content"] as? String,
              let decision = try? JSONDecoder().decode(Decision.self,from:Data(content.utf8)) else {
            throw Issue("模型没有返回有效步骤，已停止。")
        }
        return decision
    }
}
