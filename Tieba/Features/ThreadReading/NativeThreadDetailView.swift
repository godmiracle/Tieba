import SwiftUI

struct NativeThreadDetailView: View {
    @State private var model: NativeThreadDetailModel
    @Bindable private var library: LocalProfileLibraryModel

    init(
        thread: ThreadSummary,
        library: LocalProfileLibraryModel,
        service: any TiebaReadOnlyServing
    ) {
        _model = State(initialValue: NativeThreadDetailModel(thread: thread, service: service))
        self.library = library
    }

    init(model: NativeThreadDetailModel, library: LocalProfileLibraryModel) {
        _model = State(initialValue: model)
        self.library = library
    }

    var body: some View {
        Group {
            switch model.state {
            case .idle, .loading:
                ProgressView("正在加载帖子内容…")
                    .accessibilityIdentifier("native-thread-detail")
            case .loaded:
                postList
                    .accessibilityIdentifier("native-thread-detail")
            case .empty:
                ContentUnavailableView(
                    "暂无可显示内容",
                    systemImage: "text.page.badge.magnifyingglass",
                    description: Text("该帖子暂时没有可读取的楼层。")
                )
                .accessibilityIdentifier("native-thread-detail")
            case let .failed(message):
                ContentUnavailableView {
                    Label("帖子加载失败", systemImage: "exclamationmark.icloud")
                } description: {
                    Text(message)
                } actions: {
                    Button("重试") { Task { await model.reload() } }
                        .buttonStyle(.borderedProminent)
                }
                .accessibilityIdentifier("native-thread-detail")
            }
        }
        .navigationTitle(model.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(
                    library.isFavorite(model.summary) ? "取消收藏" : "收藏",
                    systemImage: library.isFavorite(model.summary) ? "bookmark.fill" : "bookmark"
                ) {
                    library.toggleFavorite(model.summary)
                }
                .accessibilityIdentifier("toggle-local-favorite")
                .accessibilityLabel(library.isFavorite(model.summary) ? "取消本机收藏" : "收藏到本机")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("刷新", systemImage: "arrow.clockwise") {
                    Task { await model.reload() }
                }
                .disabled(model.state == .loading)
                .accessibilityIdentifier("reload-native-thread")
            }
        }
        .task {
            await model.loadIfNeeded()
            recordSuccessfulVisitIfNeeded()
        }
        .onChange(of: model.state) { _, _ in recordSuccessfulVisitIfNeeded() }
    }

    private func recordSuccessfulVisitIfNeeded() {
        if let thread = model.consumeSuccessfulVisit() {
            library.recordVisit(thread)
        }
    }

    private var postList: some View {
        List {
            if let thread = model.thread, !thread.summary.isEmpty {
                Section {
                    Text(thread.summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                ForEach(model.posts) { post in
                    NativeThreadPostRow(post: post)
                }
            }
        }
        .listStyle(.plain)
        .accessibilityIdentifier("native-thread-content")
    }
}

private struct NativeThreadPostRow: View {
    let post: TiebaPost

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(post.authorName.isEmpty ? "匿名用户" : post.authorName)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(post.floor) 楼")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !post.plainText.isEmpty {
                Text(post.plainText)
                    .textSelection(.enabled)
            }

            ForEach(Array(post.fragments.enumerated()), id: \.offset) { _, fragment in
                if case let .image(url?) = fragment {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFit()
                    } placeholder: {
                        ProgressView()
                    }
                    .clipShape(.rect(cornerRadius: 10))
                }
            }

            if let createdAt = post.createdAt {
                Text(createdAt, style: .relative)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}
