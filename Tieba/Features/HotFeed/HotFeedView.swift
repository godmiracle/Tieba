import SwiftUI
import UIKit

@MainActor
struct HotFeedView: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    @Environment(\.localFilterStore) private var localFilterStore
    @State private var model: HotFeedModel
    @State private var recommendedPostFeed: RecommendedPostFeedModel
    @State private var source: HomeSource = .recommendation
    @State private var isShowingRecommendationScrollToTop = false
    @State private var visitedSources: Set<HomeSource> = [.recommendation]
    @State private var activationInProgress: Set<HomeSource> = []
    @State private var recommendationTopRevision = 0
    @State private var hotTopRevision = 0
    @State private var navigationAtRoot = false
    @State private var handledReselectRevision = 0
    private let isHomeSelected: Bool
    private let reselectRevision: Int
    private let library: LocalProfileLibraryModel
    private let detailService: any TiebaReadOnlyServing
    private let loginModel: AccountLoginModel?
    private let favoritesModel: AuthenticatedFavoritesModel?
    private let accountGeneration: Int?

    private var theme: ReadingTheme { readingThemeStore.theme }
    private var visibleRecommendedThreads: [ThreadSummary] { localFilterStore.visibleThreads(recommendedPostFeed.threads) }
    private var visibleHotThreads: [ThreadSummary] { localFilterStore.visibleThreads(model.threads) }

    init(
        model: HotFeedModel,
        recommendedPostFeed: RecommendedPostFeedModel,
        library: LocalProfileLibraryModel,
        detailService: any TiebaReadOnlyServing,
        loginModel: AccountLoginModel? = nil,
        favoritesModel: AuthenticatedFavoritesModel? = nil,
        accountGeneration: Int? = nil,
        isHomeSelected: Bool = true,
        reselectRevision: Int = 0
    ) {
        self.isHomeSelected = isHomeSelected
        self.reselectRevision = reselectRevision
        self.library = library
        self.detailService = detailService
        self.loginModel = loginModel
        self.favoritesModel = favoritesModel
        self.accountGeneration = accountGeneration
        _model = State(initialValue: model)
        _recommendedPostFeed = State(initialValue: recommendedPostFeed)
    }

    init(library: LocalProfileLibraryModel, detailService: any TiebaReadOnlyServing) {
        self.isHomeSelected = true
        self.reselectRevision = 0
        self.library = library
        self.detailService = detailService
        self.loginModel = nil
        self.favoritesModel = nil
        self.accountGeneration = nil
        _model = State(initialValue: HotFeedModel())
        _recommendedPostFeed = State(initialValue: RecommendedPostFeedModel())
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                NavigationLink {
                    SearchView(
                        service: detailService,
                        library: library,
                        detailService: detailService,
                        loginModel: loginModel,
                        favoritesModel: favoritesModel,
                        accountGeneration: accountGeneration
                    )
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(theme.palette.secondaryText)
                        Text("搜索贴吧、帖子")
                            .foregroundStyle(theme.palette.secondaryText)
                        Spacer()
                    }
                    .font(.body)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(theme.palette.surface, in: .rect(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home-search-entry")
                .accessibilityLabel("搜索贴吧、帖子")
                .padding(.horizontal)
                .padding(.top, 8)
                .padding(.bottom, 2)

                Picker("首页内容", selection: Binding(get: { source }, set: { selectSource($0) })) {
                    ForEach(HomeSource.allCases) { source in
                        Text(source.title).tag(source)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("home-content-source")
                .padding(.horizontal)
                .padding(.vertical, 8)

                // Keep each real list mounted after its first visit. Changing
                // channels only changes visibility and hit testing, not the
                // independent native List's scroll position or loaded rows.
                ZStack {
                    recommendedContent
                        .refreshable { guard source == .recommendation else { return }; await recommendedPostFeed.refresh() }
                        .opacity(source == .recommendation ? 1 : 0)
                        .allowsHitTesting(source == .recommendation)
                        .accessibilityHidden(source != .recommendation)
                    if visitedSources.contains(.hot) {
                        content
                            .refreshable { guard source == .hot else { return }; await model.refresh() }
                            .opacity(source == .hot ? 1 : 0)
                            .allowsHitTesting(source == .hot)
                            .accessibilityHidden(source != .hot)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(HomeChannelPanGesture(enabled: isHomeSelected && navigationAtRoot) { direction in
                    guard isHomeSelected, navigationAtRoot,
                          let next = HomeChannelSwipePolicy.adjacent(source, direction: direction) else { return }
                    selectSource(next)
                })
            }
            .safeAreaInset(edge: .top, spacing: 0) { LocalFilterFeedback() }
            .background(theme.palette.pageBackground)
            .navigationTitle("首页")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: ThreadSummary.self) { thread in
                NativeThreadDetailView(
                    thread: thread, library: library, service: detailService,
                    loginModel: loginModel, favoritesModel: favoritesModel,
                    accountGeneration: accountGeneration
                )
            }
            .onAppear {
                navigationAtRoot = true
                if isHomeSelected { activate(source); handleReselection() }
            }
            .onDisappear { navigationAtRoot = false }
            .onChange(of: isHomeSelected) { _, selected in
                if selected && navigationAtRoot { activate(source); handleReselection() }
            }
            .onChange(of: reselectRevision) { _, _ in handleReselection() }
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

    @ViewBuilder
    private var recommendedContent: some View {
        switch recommendedPostFeed.state {
        case .idle, .loading where recommendedPostFeed.threads.isEmpty:
            ScrollView { HotFeedSkeleton().padding(.horizontal) }
                .accessibilityLabel("正在加载推荐帖子")
        case .failed(let message) where recommendedPostFeed.threads.isEmpty:
            ContentUnavailableView {
                Label("无法加载推荐帖子", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("重试") { Task { await recommendedPostFeed.retry() } }
                    .buttonStyle(.borderedProminent)
            }
            .accessibilityIdentifier("recommended-posts-failed")
        case .empty:
            ContentUnavailableView("暂无推荐帖子", systemImage: "text.page.badge.magnifyingglass", description: Text("稍后再试。"))
                .accessibilityIdentifier("recommended-posts-empty")
        default:
            let visible = visibleRecommendedThreads
            ScrollViewReader { proxy in
                ZStack(alignment: .bottomTrailing) {
                    List {
                        Section("推荐帖子") {
                            if visible.count < recommendedPostFeed.threads.count {
                                LocalFilteredRowsNotice(hiddenCount: recommendedPostFeed.threads.count - visible.count,
                                                        allHidden: visible.isEmpty)
                            }
                            ForEach(visible) { thread in
                                ThreadListMediaCard(thread: thread) {
                                    NavigationLink(value: thread) { ThreadRow(thread: thread) }
                                        .accessibilityIdentifier("recommended-thread-row-\(thread.id)")
                                        .contextMenu {
                                            LocalFilterThreadMenu(thread: thread, origin: .recommendation)
                                        }
                                }
                                .id(thread.id)
                            }
                        }
                        if recommendedPostFeed.hasMore {
                            Section {
                                Button(recommendedPostFeed.isLoadingMore ? "正在加载…" : "加载更多") {
                                    Task { await recommendedPostFeed.loadMore() }
                                }
                                .disabled(recommendedPostFeed.isLoadingMore || recommendedPostFeed.appendError != nil)
                                .accessibilityIdentifier("recommended-load-more")
                                .accessibilityHint("继续下滑可自动加载更多推荐帖子")
                            }
                        }
                        if let message = recommendedPostFeed.appendError {
                            Section { Button("加载更多失败：\(message)，重试") { Task { await recommendedPostFeed.retry() } } }
                        }
                    }
                    .listStyle(.plain)
                    .readingListAppearance(theme)
                    // A row's `onAppear` is not a stable pagination trigger for a
                    // SwiftUI List: rows may be created eagerly or skipped during a
                    // fast drag. Use the list's geometry and prefetch before the
                    // viewport reaches the end instead.
                    .onScrollGeometryChange(for: RecommendationScrollState.self) { geometry in
                        let contentOffset = geometry.contentOffset.y + geometry.contentInsets.top
                        let visibleBottom = geometry.contentOffset.y + geometry.containerSize.height
                        let contentBottom = geometry.contentSize.height - geometry.contentInsets.bottom
                        return RecommendationScrollState(
                            hasScrolled: contentOffset > 0,
                            nearBottom: visibleBottom >= contentBottom - Self.recommendationPrefetchDistance,
                            showScrollToTop: contentOffset > Self.recommendationScrollToTopThreshold
                        )
                    } action: { _, scrollState in
                        isShowingRecommendationScrollToTop = scrollState.showScrollToTop
                        guard source == .recommendation, isHomeSelected, navigationAtRoot,
                              !visible.isEmpty, scrollState.hasScrolled, scrollState.nearBottom else { return }
                        Task { await recommendedPostFeed.loadMore() }
                    }

                    if isShowingRecommendationScrollToTop,
                       let firstThreadID = visible.first?.id {
                        Button {
                            withAnimation(.easeInOut(duration: 0.35)) {
                                proxy.scrollTo(firstThreadID, anchor: .top)
                            }
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(theme.palette.accent)
                                .frame(width: 44, height: 44)
                                .background(theme.palette.surface, in: Circle())
                                .overlay {
                                    Circle()
                                        .stroke(theme.palette.separator.opacity(0.8), lineWidth: 1)
                                }
                                .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("recommended-scroll-to-top")
                        .accessibilityLabel("回到顶部")
                        .accessibilityHint("返回推荐帖子列表顶部")
                        .padding(.trailing, 16)
                        .padding(.bottom, 76)
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: isShowingRecommendationScrollToTop)
                .onChange(of: recommendationTopRevision) { _, _ in
                    guard source == .recommendation, let firstID = visible.first?.id else { return }
                    withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(firstID, anchor: .top) }
                }
            }
        }
    }

    private var feedList: some View {
        let visible = visibleHotThreads
        return ScrollViewReader { proxy in
            List {
                if !model.topics.isEmpty {
                    Section {
                        TopicStrip(
                            topics: model.topics,
                            selectedTopicID: model.selectedTopicID
                        ) { topic in
                            Task { await model.selectTopic(topic) }
                        }
                        .id("home-hot-topic-top")
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                }

                Section {
                    if visible.count < model.threads.count {
                        LocalFilteredRowsNotice(hiddenCount: model.threads.count - visible.count,
                                                allHidden: visible.isEmpty)
                    }
                    ForEach(visible) { thread in
                        ThreadListMediaCard(thread: thread) {
                            NavigationLink(value: thread) { ThreadRow(thread: thread) }
                                .accessibilityIdentifier("thread-row-\(thread.id)")
                                .contextMenu { LocalFilterThreadMenu(thread: thread, origin: .hot) }
                        }
                        .id(thread.id)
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
            .readingListAppearance(theme)
            .onChange(of: hotTopRevision) { _, _ in
                guard source == .hot else { return }
                withAnimation(.easeInOut(duration: 0.3)) {
                    if !model.topics.isEmpty { proxy.scrollTo("home-hot-topic-top", anchor: .top) }
                    else if let firstID = visible.first?.id { proxy.scrollTo(firstID, anchor: .top) }
                }
            }
        }
    }

    private func selectSource(_ next: HomeSource) {
        guard next != source else { return }
        visitedSources.insert(next)
        source = next
        if isHomeSelected && navigationAtRoot { activate(next) }
    }

    private func activate(_ item: HomeSource) {
        // Model loads are guarded by their own initial-load state. They must
        // not be cancelled merely because the independent visible source changed.
        guard activationInProgress.insert(item).inserted else { return }
        Task {
            defer { activationInProgress.remove(item) }
            switch item {
            case .hot: await model.loadIfNeeded()
            case .recommendation: await recommendedPostFeed.loadIfNeeded()
            }
        }
    }

    private func handleReselection() {
        guard isHomeSelected, navigationAtRoot, handledReselectRevision != reselectRevision else { return }
        handledReselectRevision = reselectRevision
        switch source {
        case .recommendation: recommendationTopRevision &+= 1
        case .hot: hotTopRevision &+= 1
        }
    }

    private static let recommendationPrefetchDistance: CGFloat = 600
    private static let recommendationScrollToTopThreshold: CGFloat = 600

    private struct RecommendationScrollState: Equatable {
        let hasScrolled: Bool
        let nearBottom: Bool
        let showScrollToTop: Bool
    }

    private var refreshAccessibilityValue: String {
        if model.isRefreshing {
            return "刷新中"
        }
        return model.lastRefreshSucceeded == true ? "刷新成功" : "可刷新"
    }
}

private struct TopicStrip: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let topics: [HotTopic]
    let selectedTopicID: HotTopic.ID?
    let onSelect: (HotTopic) -> Void

    private var palette: ReadingThemePalette { readingThemeStore.theme.palette }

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
                                    .fill(palette.placeholder)
                            }
                            .frame(width: 180, height: 100)
                            .clipShape(.rect(cornerRadius: 16))

                            Text("#\(topic.rank) · \(topic.title)")
                                .font(.headline)
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)

                            Text(topic.discussionCount, format: .number.notation(.compactName))
                                .font(.caption)
                                .foregroundStyle(palette.secondaryText)
                                .contentTransition(.numericText())
                        }
                        .frame(width: 180, alignment: .leading)
                        .padding(10)
                        .background(
                            selectedTopicID == topic.id
                                ? palette.selectedSurface
                                : palette.surface,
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
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-hot-topic-strip")
    }
}

private struct ThreadPublicAvatar: View {
    let url: URL?
    let placeholderColor: Color
    var body: some View {
        Group {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ui-testing-fixtures"),
               ProcessInfo.processInfo.arguments.contains("-ui-testing-home-avatars") {
                if url?.path.hasSuffix("fixture-avatar-01") == true {
                    Image(systemName: "person.crop.circle.badge.checkmark").resizable().scaledToFill()
                        .foregroundStyle(.blue).accessibilityLabel("作者头像")
                } else { placeholder }
            } else { imageContent }
            #else
            imageContent
            #endif
        }
    }
    @ViewBuilder private var imageContent: some View {
        if let url {
            // 保留原首页图片加载路径；地址缺失/错误/超时使用稳定占位。
            ThreadBoundedImage(url: url) { phase in
                if case .success(let image) = phase {
                    image.resizable().scaledToFill().accessibilityLabel("作者头像")
                } else { placeholder }
            }
        } else { placeholder }
    }
    private var placeholder: some View {
        Image(systemName: "person.crop.circle.fill").resizable()
            .foregroundStyle(placeholderColor).accessibilityLabel("默认头像")
    }
}

private struct ThreadRow: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let thread: ThreadSummary

    private var palette: ReadingThemePalette { readingThemeStore.theme.palette }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ThreadPublicAvatar(url: thread.avatarURL, placeholderColor: palette.tertiaryText)
                    .frame(width: 28, height: 28)
                    .clipShape(.circle)

                Text(thread.forumName + "吧")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryText)

                if TiebaReadingTime.validDate(thread.createdAt) != nil {
                    Text("·").foregroundStyle(palette.tertiaryText)
                    TiebaTimestampText(date: thread.createdAt, kind: .publication)
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
            }

            Text(thread.title)
                .font(.headline)
                .foregroundStyle(palette.primaryText)
                .lineLimit(3)

            if !thread.summary.isEmpty {
                Text(thread.summary)
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(3)
            }

            HStack {
                Text(thread.authorName)
                    .lineLimit(1)
                Spacer()
                if let agreeCount = thread.agreeCount {
                    Label(agreeCount.formatted(.number.notation(.compactName)), systemImage: "hand.thumbsup")
                }
                Label(
                    thread.replyCount.formatted(.number.notation(.compactName)),
                    systemImage: "bubble"
                )
            }
            .font(.caption)
            .foregroundStyle(palette.secondaryText)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

private struct HotFeedSkeleton: View {
    @Environment(\.readingThemeStore) private var readingThemeStore

    private var placeholder: Color { readingThemeStore.theme.palette.placeholder }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            RoundedRectangle(cornerRadius: 22)
                .fill(placeholder)
                .frame(height: 150)

            ForEach(0..<5, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 10) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(placeholder)
                        .frame(width: 120, height: 14)
                    RoundedRectangle(cornerRadius: 6)
                        .fill(placeholder)
                        .frame(height: 22)
                    RoundedRectangle(cornerRadius: 6)
                        .fill(placeholder)
                        .frame(width: 240, height: 16)
                }
            }
        }
        .redacted(reason: .placeholder)
    }
}

enum HomeSource: String, CaseIterable, Identifiable {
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

// Directional recognition is local to home content, not the tab bar or
// navigation stack. The vertical list and horizontal topic strip retain
// their system gestures; taps on rows remain normal NavigationLinks.
enum HomeSwipeDirection: Equatable { case next, previous }

enum HomeChannelSwipePolicy {
    static func startsHorizontally(_ velocity: CGPoint) -> Bool {
        abs(velocity.x) > abs(velocity.y) * 1.5 && abs(velocity.x) > 20
    }

    static func direction(translation: CGPoint) -> HomeSwipeDirection? {
        guard abs(translation.x) >= 64, abs(translation.x) > abs(translation.y) * 1.5 else { return nil }
        return translation.x < 0 ? .next : .previous
    }

    static func adjacent(_ current: HomeSource, direction: HomeSwipeDirection) -> HomeSource? {
        switch (current, direction) {
        case (.recommendation, .next): .hot
        case (.hot, .previous): .recommendation
        default: nil
        }
    }

    static func isHorizontalScroll(_ scroll: UIScrollView) -> Bool {
        guard scroll.isScrollEnabled else { return false }
        if scroll.accessibilityIdentifier == "home-hot-topic-strip" || scroll.alwaysBounceHorizontal { return true }
        if let collection = scroll as? UICollectionView {
            if let flow = collection.collectionViewLayout as? UICollectionViewFlowLayout { return flow.scrollDirection == .horizontal }
            if let layout = collection.collectionViewLayout as? UICollectionViewCompositionalLayout {
                return layout.configuration.scrollDirection == .horizontal
            }
        }
        return scroll.contentSize.width - scroll.bounds.width > max(44, scroll.bounds.width * 0.12)
    }
}

struct HomeChannelPanGesture: UIGestureRecognizerRepresentable {
    let enabled: Bool
    let onSwipe: (HomeSwipeDirection) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        pan.cancelsTouchesInView = true
        configure(pan, context: context)
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        configure(recognizer, context: context)
    }

    private func configure(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.enabled = enabled
        if recognizer.isEnabled != enabled { recognizer.isEnabled = enabled }
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        guard enabled, recognizer.state == .ended,
              let direction = HomeChannelSwipePolicy.direction(translation: recognizer.translation(in: nil)) else { return }
        onSwipe(direction)
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var enabled = true
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard enabled, let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            return HomeChannelSwipePolicy.startsHorizontally(pan.velocity(in: nil))
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard enabled, touch.type == .direct else { return false }
            var view = touch.view
            while let candidate = view {
                if candidate is UITextField || candidate is UITextView || candidate is UISlider ||
                    candidate is UISwitch || candidate is UISegmentedControl ||
                    candidate.accessibilityIdentifier == "home-hot-topic-strip" { return false }
                if let scroll = candidate as? UIScrollView, HomeChannelSwipePolicy.isHorizontalScroll(scroll) { return false }
                if candidate === gestureRecognizer.view { break }
                view = candidate.superview
            }
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            guard let scroll = other.view as? UIScrollView, other === scroll.panGestureRecognizer else { return false }
            return !HomeChannelSwipePolicy.isHorizontalScroll(scroll)
        }
    }
}
