import Foundation
import zlib
import Observation

/// Rechecks only the anonymous probe contract for personalized posts. It never
/// treats a successful transport response as a usable post feed.
protocol AnonymousPersonalizedPostsChecking: Sendable {
    func revalidateAnonymousContract() async -> AnonymousPersonalizedPostsProbeResult
}

enum AnonymousPersonalizedPostsProbeResult: Sendable, Equatable {
    /// The endpoint still rejects an anonymous request, including `error_code = 110001`.
    case unavailable
    /// The endpoint response changed, but this version has no verified post decoder yet.
    case responseChanged
    /// The endpoint and protobuf envelope were accepted but did not provide a
    /// recoverable post for this anonymous installation.
    case empty
}

struct URLSessionAnonymousPersonalizedPostsChecker: AnonymousPersonalizedPostsChecking {
    private let session: URLSession
    private let requestBuilder: any TiebaReadOnlyRequestBuilding

    init(
        session: URLSession? = nil,
        requestBuilder: any TiebaReadOnlyRequestBuilding = TiebaMobileReadOnlyRequestBuilder()
    ) {
        self.session = session ?? Self.makeAnonymousSession()
        self.requestBuilder = requestBuilder
    }

    func revalidateAnonymousContract() async -> AnonymousPersonalizedPostsProbeResult {
        do {
            let request = try requestBuilder.makeRequest(
                for: .personalizedPostsProbe(.init(loadType: 1, page: 1))
            )
            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse,
                  (200..<300).contains(response.statusCode) else {
                return .unavailable
            }
            let protobufData = try GzipProtobufPayload.decodeIfNeeded(
                data,
                contentEncoding: response.value(forHTTPHeaderField: "Content-Encoding")
            )
            let envelope = try PersonalizedPostsProbeEnvelope(protobufData: protobufData)
            guard envelope.errorCode == 0 else { return .unavailable }
            return envelope.recoverableThreadCount > 0 ? .responseChanged : .empty
        } catch {
            return .unavailable
        }
    }

    private static func makeAnonymousSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }
}

@MainActor
@Observable
final class RecommendedPostsAvailabilityModel {
    private(set) var state: RecommendedPostsAvailabilityState = .unavailable
    private(set) var hasRetried = false

    private let checker: any AnonymousPersonalizedPostsChecking

    init() {
        checker = URLSessionAnonymousPersonalizedPostsChecker()
    }

    init(checker: any AnonymousPersonalizedPostsChecking) {
        self.checker = checker
    }

    func revalidate() async {
        guard state != .checking else { return }
        state = .checking
        let result = await checker.revalidateAnonymousContract()
        hasRetried = true
        state = switch result {
        case .unavailable: .unavailable
        case .responseChanged: .responseChanged
        case .empty: .empty
        }
    }
}

enum RecommendedPostsAvailabilityState: Equatable {
    case unavailable
    case checking
    case responseChanged
    case empty
}

nonisolated struct PersonalizedPostsProbeEnvelope {
    let errorCode: Int
    let recoverableThreadCount: Int

    init(protobufData: Data) throws {
        let outer = try ProtoField.readAll(from: protobufData)
        // `error` itself is optional in proto3. A success may contain only
        // `data`; when an error field is present it still must be a message.
        let errorField = outer.first { $0.number == 1 }
        if let errorField {
            guard let errorPayload = errorField.bytes else {
                throw ProbeDecodeError.malformed
            }
            let errorFields = try ProtoField.readAll(from: errorPayload)
            errorCode = errorFields.firstVarint(for: 1).map(Int.init) ?? 0
        } else {
            errorCode = 0
        }
        let dataField = outer.first { $0.number == 2 }
        if let dataField {
            guard dataField.bytes != nil else { throw ProbeDecodeError.malformed }
        }
        guard errorField != nil || dataField != nil else {
            throw ProbeDecodeError.malformed
        }

        let responseData = try dataField?.bytes.map(ProtoField.readAll(from:)) ?? []
        recoverableThreadCount = try responseData.bytes(for: 2).reduce(into: 0) { count, rawThread in
            let thread = try ProtoField.readAll(from: rawThread)
            let id = thread.firstVarint(for: 1) ?? 0
            let title = thread.firstBytes(for: 3).flatMap { String(data: $0, encoding: .utf8) } ?? ""
            if id > 0, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                count += 1
            }
        }
    }
}

nonisolated struct ProtoField {
    let number: Int
    let wireType: Int
    let varint: UInt64?
    let bytes: Data?

    static func readAll(from data: Data) throws -> [ProtoField] {
        var index = data.startIndex
        var result: [ProtoField] = []
        while index < data.endIndex {
            let key = try readVarint(data, &index)
            let number = Int(key >> 3)
            let wireType = Int(key & 0x07)
            switch wireType {
            case 0:
                result.append(.init(number: number, wireType: wireType, varint: try readVarint(data, &index), bytes: nil))
            case 2:
                let count = try Int(readVarint(data, &index))
                guard count >= 0, data.distance(from: index, to: data.endIndex) >= count else { throw ProbeDecodeError.malformed }
                let end = data.index(index, offsetBy: count)
                result.append(.init(number: number, wireType: wireType, varint: nil, bytes: data[index..<end]))
                index = end
            case 1:
                try skip(8, in: data, index: &index)
                result.append(.init(number: number, wireType: wireType, varint: nil, bytes: nil))
            case 5:
                try skip(4, in: data, index: &index)
                result.append(.init(number: number, wireType: wireType, varint: nil, bytes: nil))
            default:
                throw ProbeDecodeError.unsupportedWireType
            }
        }
        return result
    }

    static func readVarint(_ data: Data, _ index: inout Data.Index) throws -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while index < data.endIndex, shift < 64 {
            let byte = data[index]
            index = data.index(after: index)
            result |= UInt64(byte & 0x7F) << shift
            if byte & 0x80 == 0 { return result }
            shift += 7
        }
        throw ProbeDecodeError.malformed
    }

    private static func skip(_ count: Int, in data: Data, index: inout Data.Index) throws {
        guard data.distance(from: index, to: data.endIndex) >= count else {
            throw ProbeDecodeError.malformed
        }
        index = data.index(index, offsetBy: count)
    }

    static func firstBytes(for number: Int, in fields: [ProtoField]) -> Data? {
        fields.first { $0.number == number }?.bytes
    }

    static func firstVarint(for number: Int, in fields: [ProtoField]) -> UInt64? {
        fields.first { $0.number == number }?.varint
    }
}

// Shared by the anonymous protocol probe and the production personalized-feed
// decoder. Keep this file-internal rather than `private`: the latter limits
// access to this lexical declaration and breaks the decoder in another file.
nonisolated extension Array where Element == ProtoField {
    func firstBytes(for number: Int) -> Data? { ProtoField.firstBytes(for: number, in: self) }
    func firstVarint(for number: Int) -> UInt64? { ProtoField.firstVarint(for: number, in: self) }
    func bytes(for number: Int) -> [Data] { compactMap { $0.number == number ? $0.bytes : nil } }
}

nonisolated enum ProbeDecodeError: Error { case malformed, unsupportedWireType }

/// URLSession normally delivers decompressed bodies, but a custom protocol or
/// a transport change may leave a gzip member intact. Decode only when the
/// header *and* gzip magic agree so already-decoded URLSession data is safe.
nonisolated enum GzipProtobufPayload {
    static func decodeIfNeeded(_ data: Data, contentEncoding: String?) throws -> Data {
        guard contentEncoding?.localizedCaseInsensitiveContains("gzip") == true,
              data.starts(with: Data([0x1f, 0x8b])) else {
            return data
        }

        var stream = z_stream()
        guard inflateInit2_(&stream, 15 + 16, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw ProbeDecodeError.malformed
        }
        defer { inflateEnd(&stream) }

        let input = [UInt8](data)
        let inputCount = input.count
        return try input.withUnsafeBytes { source in
            stream.next_in = UnsafeMutablePointer(mutating: source.bindMemory(to: Bytef.self).baseAddress)
            stream.avail_in = uInt(inputCount)
            var output = Data()
            var status = Int32(Z_OK)

            repeat {
                var chunk = [UInt8](repeating: 0, count: 32 * 1024)
                let capacity = chunk.count
                let written = try chunk.withUnsafeMutableBytes { destination -> Int in
                    stream.next_out = destination.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(capacity)
                    status = inflate(&stream, Z_NO_FLUSH)
                    guard status == Z_OK || status == Z_STREAM_END else {
                        throw ProbeDecodeError.malformed
                    }
                    return capacity - Int(stream.avail_out)
                }
                output.append(contentsOf: chunk.prefix(written))
            } while status != Z_STREAM_END

            return output
        }
    }
}
