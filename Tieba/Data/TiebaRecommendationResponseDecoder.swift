import Foundation

/// `forumrecommend` 当前返回的是推荐贴吧卡片；字段与公开 proto 的旧版定义不一致，
/// 因此仅解析已在匿名真实响应中稳定出现的卡片字段。
struct TiebaRecommendationResponseDecoder {
    func decode(from data: Data) throws -> [TiebaRecommendedForum] {
        let response = try ProtoReader(data: data).fields()
        if let errorPayload = response.firstData(for: 1) {
            let error = try ProtoReader(data: errorPayload).fields()
            let code = Int32(error.firstVarint(for: 1) ?? 0)
            guard code == 0 else {
                throw TiebaReadOnlyClientError.server(
                    code: code,
                    message: error.firstString(for: 2) ?? ""
                )
            }
        }

        guard let payload = response.firstData(for: 2) else {
            throw TiebaReadOnlyClientError.invalidResponse
        }
        let fields = try ProtoReader(data: payload).fields()
        return try fields.dataValues(for: 10).compactMap { card in
            let cardFields = try ProtoReader(data: card).fields()
            let id = cardFields.firstVarint(for: 2) ?? 0
            let name = cardFields.firstString(for: 3) ?? ""
            guard id > 0, !name.isEmpty else { return nil }
            return TiebaRecommendedForum(
                id: id,
                name: name,
                avatarURL: secureRecommendationURL(cardFields.firstString(for: 1)),
                slogan: cardFields.firstString(for: 7) ?? "",
                memberCount: Int(cardFields.firstVarint(for: 5) ?? 0),
                postCount: Int(cardFields.firstVarint(for: 6) ?? 0),
                sectionTitle: cardFields.firstString(for: 11) ?? "推荐贴吧"
            )
        }
    }
}

private func secureRecommendationURL(_ value: String?) -> URL? {
    guard let value, !value.isEmpty else { return nil }
    let normalized = value.hasPrefix("http://")
        ? "https://" + value.dropFirst("http://".count)
        : value
    return URL(string: String(normalized))
}

private struct ProtoReader {
    enum Value {
        case varint(Int64)
        case data(Data)
    }

    let data: Data

    func fields() throws -> [Int: [Value]] {
        var offset = 0
        var output: [Int: [Value]] = [:]
        while offset < data.count {
            let key = try readVarint(at: &offset)
            let number = Int(key >> 3)
            switch key & 0x07 {
            case 0:
                output[number, default: []].append(.varint(try readVarint(at: &offset)))
            case 2:
                let length = try readVarint(at: &offset)
                guard length >= 0, length <= Int64(data.count - offset) else {
                    throw TiebaReadOnlyClientError.invalidResponse
                }
                let end = offset + Int(length)
                output[number, default: []].append(.data(data.subdata(in: offset..<end)))
                offset = end
            case 1:
                offset += 8
            case 5:
                offset += 4
            default:
                throw TiebaReadOnlyClientError.invalidResponse
            }
            guard offset <= data.count else { throw TiebaReadOnlyClientError.invalidResponse }
        }
        return output
    }

    private func readVarint(at offset: inout Int) throws -> Int64 {
        var result: UInt64 = 0
        for shift in stride(from: 0, through: 63, by: 7) {
            guard offset < data.count else { throw TiebaReadOnlyClientError.invalidResponse }
            let byte = data[offset]
            offset += 1
            result |= UInt64(byte & 0x7F) << UInt64(shift)
            if byte & 0x80 == 0 { return Int64(bitPattern: result) }
        }
        throw TiebaReadOnlyClientError.invalidResponse
    }
}

private extension Dictionary where Key == Int, Value == [ProtoReader.Value] {
    func firstData(for field: Int) -> Data? {
        self[field]?.compactMap { if case let .data(value) = $0 { value } else { nil } }.first
    }

    func dataValues(for field: Int) -> [Data] {
        self[field]?.compactMap { if case let .data(value) = $0 { value } else { nil } } ?? []
    }

    func firstVarint(for field: Int) -> Int64? {
        self[field]?.compactMap { if case let .varint(value) = $0 { value } else { nil } }.first
    }

    func firstString(for field: Int) -> String? {
        firstData(for: field).flatMap { String(data: $0, encoding: .utf8) }
    }
}
