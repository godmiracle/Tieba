import SwiftUI

@MainActor
struct AuthenticatedMessagesView: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    @State private var model: AuthenticatedMessagesModel
    @State private var kind: AuthenticatedMessageKind = .replies
    let generation: Int
    let library: LocalProfileLibraryModel
    let detailService: any TiebaReadOnlyServing
    let loginModel: AccountLoginModel
    let favoritesModel: AuthenticatedFavoritesModel

    private var theme: ReadingTheme { readingThemeStore.theme }

    init(
        model: AuthenticatedMessagesModel,
        generation: Int,
        library: LocalProfileLibraryModel,
        detailService: any TiebaReadOnlyServing,
        loginModel: AccountLoginModel,
        favoritesModel: AuthenticatedFavoritesModel
    ) {
        _model = State(initialValue: model)
        self.generation = generation
        self.library = library
        self.detailService = detailService
        self.loginModel = loginModel
        self.favoritesModel = favoritesModel
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("消息类型", selection: $kind) {
                ForEach(AuthenticatedMessageKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("messages-kind")
            .padding(.horizontal)
            .padding(.vertical, 8)

            content(for: kind)
        }
        .background(theme.palette.pageBackground)
        .navigationTitle("消息")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: kind) {
            await model.loadIfNeeded(kind: kind, generation: generation)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("authenticated-messages")
    }

    @ViewBuilder
    private func content(for kind: AuthenticatedMessageKind) -> some View {
        let items = model.items(for: kind)
        switch model.state(for: kind) {
        case .idle where items.isEmpty, .loading where items.isEmpty:
            ProgressView("正在加载\(kind.title)消息")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message) where items.isEmpty:
            ContentUnavailableView {
                Label("无法加载\(kind.title)消息", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("重试") {
                    Task { await model.reload(kind: kind, generation: generation) }
                }
            }
        case .empty:
            ContentUnavailableView(
                emptyTitle(for: kind),
                systemImage: kind == .replies ? "arrowshape.turn.up.left" : "at",
                description: Text("下拉刷新后再试。")
            )
            .accessibilityIdentifier("messages-empty-\(kind.rawValue)")
        default:
            messageList(items: items, kind: kind)
        }
    }

    private func emptyTitle(for kind: AuthenticatedMessageKind) -> String {
        switch kind {
        case .replies: "暂无回复我的消息"
        case .mentions: "暂无提到我的消息"
        }
    }

    private func messageList(items: [AuthenticatedMessage], kind: AuthenticatedMessageKind) -> some View {
        List {
            ForEach(items) { message in
                messageCell(message, kind: kind)
                    .accessibilityIdentifier("authenticated-message-row-\(message.id)")
            }

            if model.hasMore(for: kind) {
                Section {
                    Button(model.isLoadingMore(for: kind) ? "正在加载…" : "加载更多") {
                        Task { await model.loadMore(kind: kind, generation: generation) }
                    }
                    .disabled(model.isLoadingMore(for: kind))
                    .accessibilityIdentifier("messages-load-more-\(kind.rawValue)")
                }
            }

            if let error = model.appendError(for: kind) {
                Section {
                    Button("加载更多失败：\(error)，重试") {
                        Task { await model.loadMore(kind: kind, generation: generation) }
                    }
                }
            }
        }
        .listStyle(.plain)
        .readingListAppearance(theme)
        .refreshable {
            await model.reload(kind: kind, generation: generation)
        }
    }

    @ViewBuilder
    private func messageCell(_ message: AuthenticatedMessage, kind: AuthenticatedMessageKind) -> some View {
        if let thread = message.threadSummary {
            NavigationLink {
                NativeThreadDetailView(
                    thread: thread,
                    library: library,
                    service: detailService,
                    loginModel: loginModel,
                    favoritesModel: favoritesModel,
                    accountGeneration: generation
                )
            } label: {
                AuthenticatedMessageRow(message: message, kind: kind)
            }
        } else {
            AuthenticatedMessageRow(message: message, kind: kind)
        }
    }
}

private struct AuthenticatedMessageRow: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let message: AuthenticatedMessage
    let kind: AuthenticatedMessageKind

    private var palette: ReadingThemePalette { readingThemeStore.theme.palette }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                AsyncImage(url: message.senderAvatarURL) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    default: Image(systemName: "person.crop.circle.fill").resizable().scaledToFill().foregroundStyle(.tertiary)
                    }
                }
                .frame(width: 38, height: 38)
                .clipShape(.circle)

                VStack(alignment: .leading, spacing: 3) {
                    Text(message.senderName)
                        .font(.headline)
                        .foregroundStyle(palette.primaryText)
                    Text(eventDescription)
                        .font(.subheadline)
                        .foregroundStyle(palette.secondaryText)
                }

                Spacer(minLength: 8)
                TiebaTimestampText(date: message.createdAt, kind: .message)
                    .font(.caption)
                    .foregroundStyle(palette.tertiaryText)
                    .lineLimit(1)
            }

            if !message.content.isEmpty {
                Text(message.content)
                    .font(.body)
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(4)
            }

            if let quotedContent = message.quotedContent, !quotedContent.isEmpty {
                Text(quotedContent)
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(2)
                    .padding(.leading, 8)
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(palette.separator)
                            .frame(width: 2)
                    }
            }

            HStack(spacing: 6) {
                if !message.forumName.isEmpty {
                    Label("\(message.forumName)吧", systemImage: "text.bubble")
                }
                if !message.threadTitle.isEmpty {
                    Text(message.threadTitle)
                        .lineLimit(1)
                }
            }
            .font(.caption)
            .foregroundStyle(palette.tertiaryText)
        }
        .padding(.vertical, 5)
    }

    private var eventDescription: String {
        switch kind {
        case .replies:
            "回复了你的\(message.isComment ? "评论" : "帖子")"
        case .mentions:
            "提到了你"
        }
    }
}
