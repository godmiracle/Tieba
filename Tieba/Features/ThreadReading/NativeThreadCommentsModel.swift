import Foundation
import Observation

/// One parent floor, one independent pagination window. No background preview requests.
@MainActor
@Observable
final class NativeThreadCommentsModel: Identifiable {
    nonisolated let id = UUID()
    let floor: Int
    private let threadID: Int64
    private let postID: Int64
    private let service: any TiebaReadOnlyServing

    private(set) var comments: [TiebaComment] = []
    private(set) var hasLoaded = false
    private(set) var isLoading = false
    private(set) var hasMore = true
    private(set) var errorMessage: String?
    private var currentPage = 0
    @ObservationIgnored private var seen = Set<Int64>()

    init(threadID: Int64, postID: Int64, floor: Int, service: any TiebaReadOnlyServing) {
        self.threadID = threadID
        self.postID = postID
        self.floor = floor
        self.service = service
    }

    func loadNext() async {
        guard !isLoading, hasMore, threadID > 0, postID > 0 else { return }
        let target = currentPage + 1
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let result = try await service.fetchComments(.init(threadID: threadID, postID: postID, page: target))
            try Task.checkCancellation()
            guard result.page.currentPage == 0 || result.page.currentPage == target,
                  result.comments.allSatisfy({ $0.id > 0 && $0.postID == postID }) else {
                throw TiebaReadOnlyClientError.invalidResponse
            }
            let unique = result.comments.filter { seen.insert($0.id).inserted }
            comments.append(contentsOf: unique)
            currentPage = target
            hasLoaded = true
            // Do not auto-request or keep loading duplicate-only / empty pages.
            hasMore = !unique.isEmpty && (result.page.totalPage > 0
                ? target < result.page.totalPage : result.page.hasMore)
        } catch is CancellationError {
            // Closing a sheet cancels its task, and does not report a network error.
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = "楼中楼加载失败，请稍后重试。"
        }
    }
}
