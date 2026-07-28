import SwiftUI

@MainActor
struct HotFeedView: View {
    @State private var model: HotFeedModel
    @State private var recommendedPostsAvailability: RecommendedPostsAvailabilityModel
    @State private var source: HomeSource = .recommendation

    init() {
        _model = State(initialValue: HotFeedModel())
        _recommendedPostsAvailability = State(initialValue: RecommendedPostsAvailabilityModel())
    }

    init(model: HotFeedModel) {
        _model = State(initialValue: model)
        _recommendedPostsAvailability = State(initialValue: RecommendedPostsAvailabilityModel())
    }

    init(
        model: HotFeedModel,
        recommendedPostsAvailability: RecommendedPostsAvailabilityModel
    ) {
        _model = State(initialValue: model)
        _recommendedPostsAvailability = State(initialValue: recommendedPostsAvailability)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("首页内容", selection: $source) {
                    ForEach(HomeSource.allCases) { source in
                        Text(source.title).tag(source)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("home-content-source")
                .padding(.horizontal)
                .padding(.vertical, 8)

                if source == .hot {
                    content
                        .refreshable { await model.refresh() }
                        .task { await model.loadIfNeeded() }
                } else {
                    RecommendedPostsUnavailableView(model: recommendedPostsAvailability)
                }
            }
            .navigationTitle("首页")
            .toolbar {
                if source == .hot {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("刷新", systemImage: "arrow.clockwise") {
                            Task { await model.refresh() }
                        }
                        .disabled(model.state == .loading || model.isRefreshing)
                        .accessibilityIdentifier("refresh-hot-feed")
                        .accessibilityLabel(
                            model.lastRefreshSucceeded == true ? "刷新，最近刷新成功" : "刷新"
                        )
                        .accessibilityValue(refreshAccessibilityValue)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle where model.threads.isEmpty,
             .loading where model.threads.isEmpty:
            ScrollView {
                HotFeedSkeleton()
                    .padding(.horizontal)
            }
            .accessibilityLabel("正在加载热门帖子")
        case .failed(let message) where model.threads.isEmpty:
            ContentUnavailableView {
                Label("无法加载热门内容", systemImage: "wifi.exclamationmark")
            } description: {
                VStack(spacing: 6) {
                    Text(message)
#if DEBUG
                    if let diagnosticSummary = model.diagnosticSummary {
                        Text(diagnosticSummary)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("hot-feed-diagnostic")
                    }
#endif
                }
            } actions: {
                Button("重试") {
                    Task { await model.retry() }
                }
                .buttonStyle(.borderedProminent)
            }
        case .empty:
            ContentUnavailableView(
                "暂无热门帖子",
                systemImage: "text.page.badge.magnifyingglass",
                description: Text("换个话题或稍后再试。")
            )
        default:
            feedList
        }
    }

    private var feedList: some View {
        List {
            if !model.topics.isEmpty {
                Section {
                    TopicStrip(
                        topics: model.topics,
                        selectedTopicID: model.selectedTopicID
                    ) { topic in
                        Task { await model.selectTopic(topic) }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }


            Section {
                ForEach(model.threads) { thread in
                    NavigationLink(value: thread) {
                        ThreadRow(thread: thread)
                    }
                    .accessibilityIdentifier("thread-row-\(thread.id)")
                }
            } header: {
                if let topic = model.selectedTopic {
                    Text(topic.title)
                } else {
                    Text("全站热帖")
                }
            }
        }
        .listStyle(.plain)
        .navigationDestination(for: ThreadSummary.self) { thread in
            NativeThreadDetailView(thread: thread)
        }
    }

    private var refreshAccessibilityValue: String {
        if model.isRefreshing {
            return "刷新中"
        }
        return model.lastRefreshSucceeded == true ? "刷新成功" : "可刷新"
    }
}

private struct TopicStrip: View {
    let topics: [HotTopic]
    let selectedTopicID: HotTopic.ID?
    let onSelect: (HotTopic) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 10) {
                ForEach(topics) { topic in
                    Button {
                        onSelect(topic)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            AsyncImage(url: topic.imageURL) { image in
                                image
                                    .resizable()
                                    .scaledToFill()
                            } placeholder: {
                                Rectangle()
                                    .fill(.tertiary)
                            }
                            .frame(width: 180, height: 100)
                            .clipShape(.rect(cornerRadius: 16))

                            Text("#\(topic.rank) · \(topic.title)")
                                .font(.headline)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)

                            Text(topic.discussionCount, format: .number.notation(.compactName))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .contentTransition(.numericText())
                        }
                        .frame(width: 180, alignment: .leading)
                        .padding(10)
                        .background(
                            selectedTopicID == topic.id
                                ? Color.accentColor.opacity(0.12)
                                : Color(uiColor: .secondarySystemBackground),
                            in: .rect(cornerRadius: 22)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        "热榜第 \(topic.rank) 名，\(topic.title)，\(topic.discussionCount) 次讨论"
                    )
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
    }
}

private struct ThreadRow: View {
    let thread: ThreadSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                AsyncImage(url: thread.avatarURL) { image in
                    image
                        .resizable()
                        .scaledToFill()
                } placeholder: {
                    Image(systemName: "person.crop.circle.fill")
                        .resizable()
                        .foregroundStyle(.tertiary)
                }
                .frame(width: 28, height: 28)
                .clipShape(.circle)

                Text(thread.forumName + "吧")
                    .font(.subheadline.weight(.semibold))

                Text("·")
                    .foregroundStyle(.tertiary)

                Text(thread.createdAt, style: .relative)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(thread.title)
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(3)

            if !thread.summary.isEmpty {
                Text(thread.summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            HStack {
                Text(thread.authorName)
                    .lineLimit(1)
                Spacer()
                Label(
                    thread.agreeCount.formatted(.number.notation(.compactName)),
                    systemImage: "hand.thumbsup"
                )
                Label(
                    thread.replyCount.formatted(.number.notation(.compactName)),
                    systemImage: "bubble"
                )
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

private struct HotFeedSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            RoundedRectangle(cornerRadius: 22)
                .fill(.tertiary)
                .frame(height: 150)

            ForEach(0..<5, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 10) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(.tertiary)
                        .frame(width: 120, height: 14)
                    RoundedRectangle(cornerRadius: 6)
                        .fill(.tertiary)
                        .frame(height: 22)
                    RoundedRectangle(cornerRadius: 6)
                        .fill(.tertiary)
                        .frame(width: 240, height: 16)
                }
            }
        }
        .redacted(reason: .placeholder)
    }
}

private struct RecommendedPostsUnavailableView: View {
    let model: RecommendedPostsAvailabilityModel

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "text.page.badge.magnifyingglass")
        } description: {
            Text(description)
                .accessibilityIdentifier("recommended-posts-unavailable-description")
            if model.hasRetried {
                Text(retryResult)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("recommended-posts-retry-result")
            }
        } actions: {
            Button("重新验证") {
                Task { await model.revalidate() }
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.state == .checking)
            .accessibilityIdentifier("retry-recommended-posts")
        }
        .accessibilityIdentifier("recommended-posts-unavailable")
    }

    private var title: String {
        model.state == .checking ? "正在验证推荐帖子" : "推荐帖子暂不可用"
    }

    private var description: String {
        switch model.state {
        case .checking:
            "正在按匿名只读契约重新验证推荐帖子接口。"
        case .unavailable:
            "当前无法通过匿名只读验证提供推荐帖子；可重新验证接口状态。"
        case .responseChanged:
            "接口响应已变化，但当前版本尚未完成匿名帖子解码验证。"
        }
    }

    private var retryResult: String {
        switch model.state {
        case .unavailable:
            "刚刚重新验证：推荐帖子仍不可用。"
        case .responseChanged:
            "刚刚重新验证：接口响应已变化，尚未显示未验证帖子。"
        case .checking:
            "正在重新验证。"
        }
    }
}

private enum HomeSource: String, CaseIterable, Identifiable {
    case recommendation
    case hot

    var id: Self { self }

    var title: String {
        switch self {
        case .hot: "热榜"
        case .recommendation: "推荐"
        }
    }
}
