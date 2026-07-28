import CryptoKit
import Foundation

/// 贴吧移动端只读接口的请求构造器。
///
/// 请求字段和 Protobuf 编码与 `lumina37/aiotieba` 的只读实现保持一致；不携带
/// 登录 Cookie、BDUSS 或其他账户标识。
struct TiebaMobileReadOnlyRequestBuilder: TiebaReadOnlyRequestBuilding {
    private static let host = "tiebac.baidu.com"
    private static let appVersion = "12.64.1.1"
    private static let formSignatureSalt = "tiebaclient!!!"
    private static let multipartBoundary = "-*_r1999"

    func makeRequest(for endpoint: TiebaReadOnlyEndpoint) throws -> URLRequest {
        switch endpoint {
        case let .forumInfo(request):
            return try makeSignedFormRequest(
                path: "/c/f/frs/frsBottom",
                parameters: [("kw", request.forumName)]
            )

        case let .threads(request):
            let common = makeCommonRequest(version: Self.appVersion)
            let payload = ProtoWire.message(1, ProtoWire.concat(
                ProtoWire.string(1, request.forumName),
                ProtoWire.varint(2, request.pageSize),
                ProtoWire.varint(3, request.pageSize + 5),
                ProtoWire.varint(15, request.page == 1 ? 0 : request.page),
                ProtoWire.message(39, common),
                ProtoWire.varint(47, 0)
            ))
            return try makeProtobufRequest(path: "/c/f/frs/page", command: 301_001, payload: payload)

        case let .posts(request):
            let common = makeCommonRequest(version: Self.appVersion)
            let payload = ProtoWire.message(1, ProtoWire.concat(
                ProtoWire.varint(4, request.threadID),
                ProtoWire.varint(5, request.onlyThreadAuthor ? 1 : 0),
                ProtoWire.varint(6, 0),
                ProtoWire.varint(13, max(request.pageSize, 2)),
                ProtoWire.varint(18, request.page),
                ProtoWire.message(25, common)
            ))
            return try makeProtobufRequest(path: "/c/f/pb/page", command: 302_001, payload: payload)

        case let .comments(request):
            let common = makeCommonRequest(version: Self.appVersion)
            let payload = ProtoWire.message(1, ProtoWire.concat(
                ProtoWire.varint(1, request.threadID),
                ProtoWire.varint(2, request.postID),
                ProtoWire.varint(4, request.page),
                ProtoWire.message(9, common)
            ))
            return try makeProtobufRequest(path: "/c/f/pb/floor", command: 302_002, payload: payload)

        case let .search(request):
            return try makeSignedFormRequest(
                path: "/c/s/searchpost",
                parameters: [
                    ("_client_version", Self.appVersion),
                    ("kw", request.forumName),
                    ("only_thread", request.onlyThread ? "1" : "0"),
                    ("pn", String(request.page)),
                    ("rn", String(request.pageSize)),
                    ("sm", String(request.kind.rawValue)),
                    ("word", request.query)
                ]
            )

        case .forumRecommendations:
            let common = makeRecommendationCommonRequest()
            let payload = ProtoWire.message(1, ProtoWire.concat(
                ProtoWire.varint(1, 1),
                ProtoWire.varint(2, 0),
                ProtoWire.varint(3, 1),
                ProtoWire.message(4, common),
                ProtoWire.varint(7, 0)
            ))
            return try makeProtobufRequest(
                path: "/c/f/forum/forumrecommend",
                command: 303_011,
                payload: payload
            )
        }
    }

    private func makeCommonRequest(version: String) -> Data {
        ProtoWire.concat(
            ProtoWire.varint(1, 2),
            ProtoWire.string(2, version)
        )
    }

    /// 该接口在未登录状态也要求完整的匿名客户端基础字段，不能使用账户凭据。
    private func makeRecommendationCommonRequest() -> Data {
        ProtoWire.concat(
            ProtoWire.varint(1, 2),
            ProtoWire.string(2, Self.appVersion),
            ProtoWire.string(3, "tieba-ios-anonymous"),
            ProtoWire.string(6, "1024324o"),
            ProtoWire.varint(8, Int64(Date().timeIntervalSince1970 * 1_000)),
            ProtoWire.string(9, "iPhone"),
            ProtoWire.varint(12, 1),
            ProtoWire.string(24, "1.0.3")
        )
    }

    private func makeSignedFormRequest(path: String, parameters: [(String, String)]) throws -> URLRequest {
        let signature = Self.makeSignature(parameters)
        var request = try makeBaseRequest(path: path)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.formEncode(parameters + [("sign", signature)])
        return request
    }

    private func makeProtobufRequest(path: String, command: Int, payload: Data) throws -> URLRequest {
        var request = try makeBaseRequest(path: path, queryItems: [URLQueryItem(name: "cmd", value: String(command))])
        request.httpMethod = "POST"
        request.setValue("protobuf", forHTTPHeaderField: "x_bd_data_type")
        request.setValue("multipart/form-data; boundary=\(Self.multipartBoundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.multipartBody(payload: payload)
        return request
    }

    private func makeBaseRequest(path: String, queryItems: [URLQueryItem] = []) throws -> URLRequest {
        var components = URLComponents()
        components.scheme = "https"
        components.host = Self.host
        components.path = path
        components.queryItems = queryItems.isEmpty ? nil : queryItems
        guard let url = components.url else {
            throw TiebaReadOnlyClientError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("aiotieba/4.7.1", forHTTPHeaderField: "User-Agent")
        request.setValue("gzip", forHTTPHeaderField: "Accept-Encoding")
        request.setValue("keep-alive", forHTTPHeaderField: "Connection")
        return request
    }

    private static func makeSignature(_ parameters: [(String, String)]) -> String {
        let canonical = parameters
            .sorted { lhs, rhs in
                lhs.0 == rhs.0 ? lhs.1 < rhs.1 : lhs.0 < rhs.0
            }
            .map { "\($0.0)=\($0.1)" }
            .joined()
        let digest = Insecure.MD5.hash(data: Data((canonical + formSignatureSalt).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func formEncode(_ parameters: [(String, String)]) -> Data {
        Data(parameters.map { "\(formComponent($0.0))=\(formComponent($0.1))" }.joined(separator: "&").utf8)
    }

    private static func formComponent(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._*"))
        return value.unicodeScalars.reduce(into: "") { result, scalar in
            if scalar == " " {
                result.append("+")
            } else if allowed.contains(scalar) {
                result.unicodeScalars.append(scalar)
            } else {
                for byte in String(scalar).utf8 {
                    result += String(format: "%%%02X", byte)
                }
            }
        }
    }

    private static func multipartBody(payload: Data) -> Data {
        var body = Data("--\(multipartBoundary)\r\n".utf8)
        body.append(Data("Content-Disposition: form-data; name=\"data\"; filename=\"file\"\r\n\r\n".utf8))
        body.append(payload)
        body.append(Data("\r\n--\(multipartBoundary)--\r\n".utf8))
        return body
    }
}

private enum ProtoWire {
    static func concat(_ fields: Data...) -> Data {
        fields.reduce(into: Data()) { $0.append($1) }
    }

    static func varint(_ field: Int, _ value: Int64) -> Data {
        precondition(value >= 0)
        return concat(rawVarint(UInt64(field << 3)), rawVarint(UInt64(value)))
    }

    static func varint(_ field: Int, _ value: Int) -> Data {
        varint(field, Int64(value))
    }

    static func string(_ field: Int, _ value: String) -> Data {
        message(field, Data(value.utf8))
    }

    static func message(_ field: Int, _ value: Data) -> Data {
        concat(rawVarint(UInt64(field << 3 | 2)), rawVarint(UInt64(value.count)), value)
    }

    private static func rawVarint(_ value: UInt64) -> Data {
        var value = value
        var data = Data()
        while value >= 0x80 {
            data.append(UInt8(value & 0x7f | 0x80))
            value >>= 7
        }
        data.append(UInt8(value))
        return data
    }
}
