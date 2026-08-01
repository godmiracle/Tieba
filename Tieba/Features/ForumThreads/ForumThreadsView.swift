import SwiftUI
import Observation

@MainActor
struct ForumThreadsView: View {
    let forum: TiebaRecommendedForum
    @State private var model: ForumThreadsModel
    private let library: LocalProfileLibraryModel
    private let detailService: any TiebaReadOnlyServing
    private let loginModel: AccountLoginModel?
    private let favoritesModel: AuthenticatedFavoritesModel?
    private let accountGeneration: Int?

    init(
        forum: TiebaRecommendedForum,
        model: ForumThreadsModel,
        library: LocalProfileLibraryModel,
        detailService: any TiebaReadOnlyServing,
        loginModel: AccountLoginModel? = nil,
        favoritesModel: AuthenticatedFavoritesModel? = nil,
        accountGeneration: Int? = nil
    ) {
        self.forum = forum
        self.library = library
        self.detailService = detailService
        self.loginModel = loginModel
        self.favoritesModel = favoritesModel
        self.accountGeneration = accountGeneration
        _model = State(initialValue: model)
    }

    var body: some View {
        content
            .navigationTitle(forum.name + "吧")
            .accessibilityIdentifier("forum-threads-\(forum.id)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("刷新", systemImage: "arrow.clockwise") {
                    Task { await model.reload() }
                }
                .disabled(model.state == .loading)
            }
            .refreshable { await model.reload() }
            .task { await model.loadIfNeeded() }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle, .loading where model.threads.isEmpty:
            ProgressView("正在加载帖子")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message) where model.threads.isEmpty:
            ContentUnavailableView {
                Label("无法加载帖子", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("重试") { Task { await model.reload() } }
            }
        case .empty:
            ContentUnavailableView("暂无帖子", systemImage: "text.page", description: Text("稍后再试。"))
        default:
            List(model.threads) { thread in
                NavigationLink {
                    NativeThreadDetailView(
                        thread: thread,
                        library: library,
                        service: detailService,
                        loginModel: loginModel,
                        favoritesModel: favoritesModel,
                        accountGeneration: accountGeneration
                    )
                } label: {
                    ForumThreadRow(thread: thread)
                }
                .accessibilityIdentifier("forum-thread-row-\(thread.id)")
            }
            .listStyle(.plain)
        }
    }
}

@MainActor
@Observable
final class ForumThreadsModel {
    private(set) var threads: [ThreadSummary] = []
    private(set) var state: FeedLoadState = .idle
    private let forumName: String
    private let service: any TiebaReadOnlyServing
    private var hasLoaded = false

    init(forumName: String, service: any TiebaReadOnlyServing = URLSessionTiebaReadOnlyClient()) {
        self.forumName = forumName
        self.service = service
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    func reload() async {
        state = threads.isEmpty ? .loading : .loaded
        do {
            let result = try await service.fetchThreads(.init(forumName: forumName, page: 1, pageSize: 30))
            threads = result.threads.map { thread in
                ThreadSummary(
                    id: thread.id,
                    forumName: thread.forumName.isEmpty ? forumName : thread.forumName,
                    forumID: thread.forumID,
                    title: thread.title,
                    summary: thread.summary,
                    authorName: thread.authorName,
                    avatarURL: nil,
                    replyCount: thread.replyCount,
                    agreeCount: 0,
                    createdAt: thread.updatedAt ?? thread.createdAt ?? .now
                )
            }
            state = threads.isEmpty ? .empty : .loaded
        } catch {
            if threads.isEmpty {
                state = .failed((error as? LocalizedError)?.errorDescription ?? "帖子加载失败，请稍后重试。")
            }
        }
    }
}

private struct ForumThreadRow: View {
    let thread: ThreadSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(thread.title)
                .font(.headline)
                .lineLimit(3)
            if !thread.summary.isEmpty {
                Text(thread.summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            HStack {
                Text(thread.authorName)
                Spacer()
                Label(thread.replyCount.formatted(.number.notation(.compactName)), systemImage: "bubble.right")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}
