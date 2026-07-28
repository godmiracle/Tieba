import Foundation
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
}

struct URLSessionAnonymousPersonalizedPostsChecker: AnonymousPersonalizedPostsChecking {
    private let session: URLSession

    init(session: URLSession? = nil) {
        self.session = session ?? Self.makeAnonymousSession()
    }

    func revalidateAnonymousContract() async -> AnonymousPersonalizedPostsProbeResult {
        guard let url = URL(string: "https://tiebac.baidu.com/c/f/excellent/personalized") else {
            return .unavailable
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = Data("load_type=1&pn=1".utf8)
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        do {
            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse,
                  (200..<300).contains(response.statusCode) else {
                return .unavailable
            }
            let envelope = try JSONDecoder().decode(PersonalizedPostsProbeEnvelope.self, from: data)
            return envelope.errorCode == 0 ? .responseChanged : .unavailable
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
        }
    }
}

enum RecommendedPostsAvailabilityState: Equatable {
    case unavailable
    case checking
    case responseChanged
}

private struct PersonalizedPostsProbeEnvelope: Decodable {
    let errorCode: Int

    enum CodingKeys: String, CodingKey {
        case errorCode = "error_code"
    }
}
