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
    private(set) var paginationNotice: String?
    private var consecutiveNoProgress = 0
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
        guard currentPage < Int(Int32.max) else { hasMore = false; return }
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
            // 只依据真实回复 ID 去重；缺子楼序号不影响有效回复。
            // 服务端窗口可能重叠、甚至暂时没有新增数据，不应据此立刻截断后续页。
            consecutiveNoProgress = unique.isEmpty ? consecutiveNoProgress + 1 : 0
            let serverHasMore = result.page.totalPage > 0
                ? target < result.page.totalPage : result.page.hasMore
            hasMore = serverHasMore && consecutiveNoProgress < 2
            // 仅允许用户手动翻页；两次无法前进则停止，避免异常游标反复请求。
            paginationNotice = serverHasMore && !hasMore
                ? "连续两页没有新增回复，已暂停翻页；已加载内容保留。" : nil
        } catch is CancellationError {
            // Closing a sheet cancels its task, and does not report a network error.
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = "楼中楼加载失败，请稍后重试。"
        }
    }
}
