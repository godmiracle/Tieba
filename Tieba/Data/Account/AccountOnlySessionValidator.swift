import CryptoKit
import Foundation

/// 与匿名只读网络完全独立的账户会话校验器。
/// 请求形状与本机 TiebaLite `OfficialTiebaApi.loginFlow` 对齐，所有凭据仅在本类型和 Keychain 会话中流动。
struct AccountOnlySessionValidator: AccountSessionValidating {
    private static let cookieNames: Set<String> = [AccountSessionMaterial.bduss, AccountSessionMaterial.stoken]
    private static let loginURL = URL(string: "https://c.tieba.baidu.com/c/s/login")!
    /// 采用本项目 iOS 只读链路的版本标识，不伪装 Android 客户端。
    // `/c/s/login` follows the TiebaLite OfficialTiebaApi contract, whose
    // login/profile family is pinned to the V11 protocol version.
    private static let clientVersion = "11.10.8.6"
    private let session: URLSession

    init(session: URLSession = Self.makeSession()) { self.session = session }

    func validate(candidate: AccountSessionCandidate) async -> AccountSessionValidationResult {
        await validate(
            materials: candidate.materials(only: Self.cookieNames),
            sourceDomains: candidate.sourceDomains(only: Self.cookieNames)
        )
    }

    func validate(restored: AccountSession) async -> AccountSessionValidationResult {
        await validate(materials: restored.materials(only: Self.cookieNames.union([
            AccountSessionMaterial.userID
        ])), sourceDomains: [:])
    }

    private func validate(materials: [String: String], sourceDomains: [String: String]) async -> AccountSessionValidationResult {
        guard let request = Self.makeLoginRequest(materials: materials) else { return .rejected }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return .networkFailure }
            guard (200..<300).contains(http.statusCode) else {
                return http.statusCode == 401 || http.statusCode == 403 ? .expired : .networkFailure
            }
            return Self.decodeValidatedSession(from: data, materials: materials, sourceDomains: sourceDomains)
        } catch {
            return .networkFailure
        }
    }

    /// 可由 fixture 验证的纯请求构造；不打印或返回材料值。
    static func makeLoginRequest(materials: [String: String]) -> URLRequest? {
        guard let bduss = materials[AccountSessionMaterial.bduss], !bduss.isEmpty,
              let stoken = materials[AccountSessionMaterial.stoken], !stoken.isEmpty else {
            return nil
        }
        // TiebaLite 的显式 loginFlow(bduss, stoken) 传 `BDUSS|`，并在
        // 尚未知道 UID 时省略可选的 user_id；`|null` 是无账户默认调用的
        // 占位形式，真机会被服务端判为无效候选。
        var parameters = [
            ("bdusstoken", "\(bduss)|"),
            ("stoken", stoken)
        ]
        if let userID = materials[AccountSessionMaterial.userID], !userID.isEmpty {
            parameters.append(("user_id", userID))
        }
        parameters.append(contentsOf: [
            ("channel_id", ""),
            ("channel_uid", ""),
            ("_client_version", clientVersion),
            ("authsid", "null")
        ])
        var request = URLRequest(url: loginURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("ka=open", forHTTPHeaderField: "Cookie")
        request.setValue("Tieba-iOS/\(clientVersion)", forHTTPHeaderField: "User-Agent")
        request.httpBody = signedFormData(parameters)
        return request
    }

    /// TiebaLite 的 `SortAndSignInterceptor` 会在包含 `_client_version`
    /// 的表单上按原始字段排序后追加 `MD5(sorted + "tiebaclient!!!")`。
    /// 签名只覆盖请求形状，不记录或输出会话材料。
    static func signedFormData(_ values: [(String, String)]) -> Data? {
        let sorted = values.sorted { lhs, rhs in
            lhs.0 == rhs.0 ? lhs.1 < rhs.1 : lhs.0 < rhs.0
        }
        let canonical = sorted.map { "\($0.0)=\($0.1)" }.joined()
        let digest = Insecure.MD5.hash(data: Data((canonical + "tiebaclient!!!").utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return encodedFormData(sorted + [("sign", digest)])
    }

    static func encodedFormData(_ values: [(String, String)]) -> Data? {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let body = values.map { key, value in
            "\(key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
        }.joined(separator: "&")
        return body.data(using: .utf8)
    }

    static func encodedFormData(_ values: [String: String]) -> Data? {
        encodedFormData(values.sorted { $0.key < $1.key })
    }

    /// 只在登录成功且 `LoginBean` 的身份与 anti.tbs 完整时建立可持久化会话。
    static func decodeValidatedSession(
        from data: Data,
        materials: [String: String],
        sourceDomains: [String: String] = [:]
    ) -> AccountSessionValidationResult {
        guard let response = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let code = responseCode(in: response) else {
            return .unavailable
        }
        guard code == 0 else { return .rejected }
        guard let user = response["user"] as? [String: Any],
              let anti = response["anti"] as? [String: Any],
              let userID = nonEmptyString(user["id"]),
              let displayName = nonEmptyString(user["name"]),
              let portrait = nonEmptyString(user["portrait"]),
              let tbs = nonEmptyString(anti["tbs"]) else {
            return .rejected
        }
        var verifiedMaterials = materials
        verifiedMaterials[AccountSessionMaterial.userID] = userID
        verifiedMaterials[AccountSessionMaterial.displayName] = displayName
        verifiedMaterials[AccountSessionMaterial.portrait] = portrait
        verifiedMaterials[AccountSessionMaterial.tbs] = tbs
        return .valid(.init(materials: verifiedMaterials, sourceDomains: sourceDomains))
    }

    static func responseCode(from data: Data) -> Int? {
        guard let response = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return responseCode(in: response)
    }

    private static func responseCode(in response: [String: Any]) -> Int? {
        for key in ["error_code", "errorno"] {
            if let number = response[key] as? NSNumber { return number.intValue }
            if let value = response[key] as? String, let code = Int(value) { return code }
        }
        return nil
    }

    private static func nonEmptyString(_ value: Any?) -> String? {
        guard let value = value as? String, !value.isEmpty else { return nil }
        return value
    }

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }
}
