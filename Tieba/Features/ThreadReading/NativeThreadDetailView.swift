import SwiftUI
import UIKit

@MainActor
struct NativeThreadDetailView: View {
    private static let postPrefetchDistance: CGFloat = 600
    private static let scrollToTopThreshold: CGFloat = 600

    @Environment(\.readingThemeStore) private var readingThemeStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: NativeThreadDetailModel
    @Bindable private var library: LocalProfileLibraryModel
    private let loginModel: AccountLoginModel?
    private let favoritesModel: AuthenticatedFavoritesModel?
    private let accountGeneration: Int?
    private let initialSearchPostID: Int64?
    @State private var didHandleSearchAnchor = false
    @State private var favoriteError: String?
    @State private var isShowingScrollToTop = false
    @State private var selectedComments: NativeThreadCommentsModel?
    @State private var resumeRevision = 0
    @State private var resumeKind: ReadingPositionKind = .manual
    @State private var handledResumeRevision = 0
    @State private var resumeScrollTarget: ReadingScrollTarget?

    private struct ReadingScrollTarget: Equatable {
        let postID: Int64
        let revision: Int
    }

    private var theme: ReadingTheme { readingThemeStore.theme }

    init(
        thread: ThreadSummary,
        library: LocalProfileLibraryModel,
        service: any TiebaReadOnlyServing,
        loginModel: AccountLoginModel? = nil,
        favoritesModel: AuthenticatedFavoritesModel? = nil,
        accountGeneration: Int? = nil,
        initialSearchPostID: Int64? = nil
    ) {
        _model = State(initialValue: NativeThreadDetailModel(thread: thread, service: service,
                                                            positionStore: .appStore()))
        self.library = library
        self.loginModel = loginModel
        self.favoritesModel = favoritesModel
        self.accountGeneration = accountGeneration
        self.initialSearchPostID = initialSearchPostID
    }

    init(model: NativeThreadDetailModel, library: LocalProfileLibraryModel,
         loginModel: AccountLoginModel? = nil, favoritesModel: AuthenticatedFavoritesModel? = nil,
         accountGeneration: Int? = nil) {
        _model = State(initialValue: model)
        self.library = library
        self.loginModel = loginModel
        self.favoritesModel = favoritesModel
        self.accountGeneration = accountGeneration
        self.initialSearchPostID = nil
    }

    var body: some View {
        Group {
            switch model.state {
            case .idle, .loading:
                VStack(spacing: 12) {
                    ProgressView()
                        .tint(theme.palette.accent)
                    Text("正在加载帖子内容…")
                        .font(.body)
                        .foregroundStyle(theme.palette.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(theme.palette.pageBackground)
                .accessibilityIdentifier("native-thread-detail")
                .accessibilityElement(children: .combine)
                .accessibilityLabel("正在加载帖子内容")
            case .loaded:
                postList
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
        .background(theme.palette.pageBackground.ignoresSafeArea())
        .navigationTitle(model.title)
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.palette.accent)
        .toolbar {
            if model.readingPosition != nil || model.automaticReadingPosition != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("阅读位置", systemImage: "clock.arrow.circlepath") {
                        if let position = model.automaticReadingPosition {
                            Button("继续上次阅读 · 第\(position.floor)楼", systemImage: "arrow.right") {
                                resumeKind = .automatic
                                resumeRevision += 1
                            }
                            .accessibilityIdentifier("thread-resume-automatic")
                            Button("清除自动阅读位置", systemImage: "clock.badge.xmark", role: .destructive) {
                                model.clearReadingPosition(kind: .automatic)
                            }
                            .accessibilityIdentifier("thread-clear-automatic-reading-position")
                        }
                        if let position = model.readingPosition {
                            Button("继续手动标记 · 第\(position.floor)楼", systemImage: "pin") {
                                resumeKind = .manual
                                resumeRevision += 1
                            }
                            .accessibilityIdentifier("thread-resume-position")
                            Button(role: .destructive) {
                                model.clearReadingPosition()
                            } label: {
                                Label("清除手动阅读标记", systemImage: "pin.slash")
                            }
                            .accessibilityIdentifier("thread-clear-reading-position")
                        }
                    }
                    .disabled(model.state != .loaded || model.isRestoringReadingPosition)
                    .accessibilityIdentifier("thread-reading-position-menu")
                    .accessibilityLabel(model.readingPosition.map { "阅读位置，手动标记第\($0.floor)楼" }
                        ?? model.automaticReadingPosition.map { "阅读位置，自动第\($0.floor)楼" } ?? "阅读位置")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if let favoritesModel, let accountGeneration {
                    let isFavorite = favoritesModel.isFavorite(model.summary)
                    Button(
                        isFavorite ? "取消收藏" : "收藏",
                        systemImage: isFavorite ? "bookmark.fill" : "bookmark"
                    ) {
                        Task {
                            favoriteError = await favoritesModel.toggle(
                                thread: model.summary,
                                postID: model.favoritePostID,
                                generation: accountGeneration
                            )
                        }
                    }
                    .disabled(
                        favoritesModel.isMutating
                            || (favoritesModel.state == .loading && favoritesModel.favorites.isEmpty)
                            || (!isFavorite && model.favoritePostID == nil)
                    )
                    .accessibilityIdentifier("toggle-favorite")
                    .accessibilityLabel(isFavorite ? "取消贴吧收藏" : "收藏到贴吧")
                } else if let loginModel {
                    Button("登录后收藏", systemImage: "bookmark") {
                        Task { await loginModel.startLogin() }
                    }
                    .accessibilityIdentifier("login-for-favorite")
                    .accessibilityLabel("登录后收藏")
                }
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
            if let favoritesModel, let accountGeneration {
                await favoritesModel.loadIfNeeded(generation: accountGeneration)
            }
            recordSuccessfulVisitIfNeeded()
        }
        .task(id: resumeRevision) {
            guard resumeRevision > handledResumeRevision else { return }
            let revision = resumeRevision
            handledResumeRevision = revision
            let kind = resumeKind
            if let target = await model.restoreReadingPosition(kind: kind), !Task.isCancelled {
                resumeScrollTarget = .init(postID: target, revision: revision)
            }
        }
        .sheet(item: $selectedComments) { comments in
            NativeThreadCommentsView(model: comments)
        }
        .onChange(of: model.state) { _, _ in recordSuccessfulVisitIfNeeded() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.invalidateAutomaticCapture(clearVisible: true) }
        }
        .onDisappear { model.invalidateAutomaticCapture(clearVisible: true) }
        .alert(
            "收藏操作失败",
            isPresented: Binding(get: { favoriteError != nil }, set: { if !$0 { favoriteError = nil } })
        ) {
            Button("好") { favoriteError = nil }
        } message: {
            Text(favoriteError ?? "请稍后重试。")
        }
    }

    private func recordSuccessfulVisitIfNeeded() {
        if let thread = model.consumeSuccessfulVisit() {
            library.recordVisit(thread)
        }
    }

    private var postList: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                List {
                    if let target = initialSearchPostID, !model.posts.contains(where: { $0.id == target }) {
                        Text("命中回复尚未在已加载楼层中找到，当前显示原帖。")
                            .font(.footnote).foregroundStyle(theme.palette.secondaryText)
                            .accessibilityIdentifier("search-reply-anchor-not-loaded")
                    }
                    if model.startsAfterFirstPage {
                        Button("已定位上次页 · 返回帖子首页", systemImage: "arrow.up.to.line") {
                            Task { await model.reload() }
                        }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("thread-resume-back-to-first-page")
                    }
                    if let thread = model.thread, !thread.summary.isEmpty {
                        Section {
                            Text(thread.summary)
                                .font(.body)
                                .foregroundStyle(theme.palette.secondaryText)
                                .lineSpacing(4)
                                .padding(.vertical, 4)
                        }
                    }

                    Section {
                        ForEach(model.posts) { post in
                            NativeThreadPostRow(post: post, canOpenComments: model.canOpenComments(for: post), openComments: {
                                model.invalidateAutomaticCapture()
                                selectedComments = model.commentsModel(for: post)
                            }, onPresentOverlay: { model.invalidateAutomaticCapture() }, isReadingMarked: model.readingPosition?.postID == post.id,
                               readingMark: model.canMarkReadingPosition(post) && !model.isRestoringReadingPosition
                                ? { model.markReadingPosition(post) } : nil)
                                .id(post.id)
                                .onScrollVisibilityChange(threshold: 0.01) { visible in
                                    model.readingVisibilityChanged(postID: post.id, visible: visible)
                                }
                                .onDisappear {
                                    model.readingVisibilityChanged(postID: post.id, visible: false)
                                }
                        }

                        if model.isLoadingMore {
                            ProgressView("正在加载更多楼层…")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                                .accessibilityIdentifier("native-thread-load-more")
                        } else if model.appendError != nil {
                            Button("加载更多失败，点击重试") {
                                Task { await model.loadMore() }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .accessibilityIdentifier("native-thread-load-more-retry")
                        } else if model.startsAfterFirstPage && model.hasMore {
                            Button("加载更多楼层") { Task { await model.loadMore() } }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .accessibilityIdentifier("thread-resumed-load-more")
                        }
                    }
                }
                .listStyle(.plain)
                .readingListAppearance(theme)
                .safeAreaInset(edge: .top, spacing: 0) {
                    if model.isRestoringReadingPosition {
                        ProgressView()
                            .accessibilityLabel("正在定位上次阅读位置")
                            .frame(maxWidth: .infinity)
                            .padding(8)
                            .background(theme.palette.pageBackground)
                    } else if let message = model.readingPositionError {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(theme.palette.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(theme.palette.pageBackground)
                            .accessibilityIdentifier("thread-reading-position-error")
                    }
                }
                .task {
                    guard !didHandleSearchAnchor, let target = initialSearchPostID else { return }
                    didHandleSearchAnchor = true
                    // Only locate a known floor in the already loaded page. No guessed pagination.
                    guard model.posts.contains(where: { $0.id == target }) else { return }
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    model.invalidateAutomaticCapture()
                    proxy.scrollTo(target, anchor: .top)
                }
                .onChange(of: resumeScrollTarget) { _, target in
                    if let target {
                        model.invalidateAutomaticCapture()
                        proxy.scrollTo(target.postID, anchor: .top)
                    }
                }
                .onScrollPhaseChange { _, phase in
                    switch phase {
                    case .interacting: model.automaticUserScrollBegan()
                    case .idle: model.automaticUserScrollEnded()
                    case .animating: model.invalidateAutomaticCapture()
                    case .tracking, .decelerating: break
                    @unknown default: model.invalidateAutomaticCapture()
                    }
                }
                .onScrollGeometryChange(for: ThreadDetailScrollState.self) { geometry in
                    let contentOffset = geometry.contentOffset.y + geometry.contentInsets.top
                    let visibleBottom = geometry.contentOffset.y + geometry.containerSize.height
                    let contentBottom = geometry.contentSize.height - geometry.contentInsets.bottom
                    let nearBottom = visibleBottom >= contentBottom - Self.postPrefetchDistance
                    return ThreadDetailScrollState(
                        hasScrolled: contentOffset > 0,
                        nearBottom: nearBottom,
                        showScrollToTop: contentOffset > Self.scrollToTopThreshold
                    )
                } action: { _, scrollState in
                    isShowingScrollToTop = scrollState.showScrollToTop
                    guard !model.startsAfterFirstPage, scrollState.hasScrolled, scrollState.nearBottom else { return }
                    Task { await model.loadMore() }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("native-thread-detail")

                if isShowingScrollToTop,
                   let firstPostID = model.posts.first?.id {
                    Button {
                        model.invalidateAutomaticCapture()
                        withAnimation(.easeInOut(duration: 0.35)) {
                            proxy.scrollTo(firstPostID, anchor: .top)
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
                    .accessibilityIdentifier("native-thread-scroll-to-top")
                    .accessibilityLabel("回到顶部")
                    .accessibilityHint("返回帖子内容顶部")
                    .padding(.trailing, 16)
                    .padding(.bottom, 76)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: isShowingScrollToTop)
        }
    }
}

private struct ThreadDetailScrollState: Equatable {
    let hasScrolled: Bool
    let nearBottom: Bool
    let showScrollToTop: Bool
}

private struct NativeThreadPostRow: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let post: TiebaPost
    let canOpenComments: Bool
    let openComments: () -> Void
    let onPresentOverlay: () -> Void
    let isReadingMarked: Bool
    let readingMark: (() -> Void)?

    private var palette: ReadingThemePalette { readingThemeStore.theme.palette }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(post.authorName.isEmpty ? "匿名用户" : post.authorName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Text("\(post.floor) 楼")
                    .font(.caption)
                    .foregroundStyle(palette.tertiaryText)
                if let readingMark {
                    Button(action: readingMark) {
                        Image(systemName: isReadingMarked ? "pin.fill" : "pin")
                            .font(.caption)
                            .foregroundStyle(isReadingMarked ? palette.accent : palette.secondaryText)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isReadingMarked ? "第\(post.floor)楼已标记为阅读位置" : "标记第\(post.floor)楼为阅读位置")
                    .accessibilityIdentifier("thread-mark-reading-\(post.floor)")
                }
            }

            ThreadOrderedContentView(fragments: post.fragments, identity: "thread", postID: post.id, onPresentOverlay: onPresentOverlay)

            if canOpenComments {
                Button(action: openComments) {
                    Label("查看 \(post.commentCount) 条楼中楼", systemImage: "bubble.left.and.bubble.right")
                        .font(.subheadline)
                        .foregroundStyle(palette.accent)
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("thread-comments-\(post.id)")
            }

            TiebaTimestampText(date: post.createdAt, kind: post.floor == 1 ? .publication : .reply)
                .font(.caption2)
                .foregroundStyle(palette.tertiaryText)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("native-thread-post-floor-\(post.floor)")
    }
}

/// Classify once, after SwiftUI's minimum drag distance, and keep that axis
/// for the entire touch. Never reinterpret a paging or zoomed pan as dismiss.
enum ThreadGalleryDragPolicy {
    enum Axis: Equatable { case down, horizontal, other, pan }
    static func axis(translation: CGSize, scale: CGFloat) -> Axis {
        if scale > 1.01 { return .pan }
        if translation.height > 0 && translation.height > abs(translation.width) * 1.3 { return .down }
        if abs(translation.width) > abs(translation.height) * 1.3 { return .horizontal }
        return .other
    }
    static func threshold(height: CGFloat) -> CGFloat { max(100, min(180, height * 0.22)) }
    static func shouldDismiss(axis: Axis, translation: CGSize, scale: CGFloat, height: CGFloat) -> Bool {
        axis == .down && scale <= 1.01 && translation.height > abs(translation.width) * 1.3
            && translation.height >= threshold(height: height)
    }
    static func pageDirection(axis: Axis, translation: CGSize, scale: CGFloat, width: CGFloat) -> Int? {
        guard axis == .horizontal, scale <= 1.01,
              abs(translation.width) > abs(translation.height) * 1.3,
              abs(translation.width) >= max(44, width * 0.16) else { return nil }
        return translation.width < 0 ? 1 : -1
    }
    static func clampPan(_ offset: CGSize, viewport: CGSize, scale: CGFloat) -> CGSize {
        let x = max(0, viewport.width * (scale - 1) / 2)
        let y = max(0, viewport.height * (scale - 1) / 2)
        return CGSize(width: min(x, max(-x, offset.width)), height: min(y, max(-y, offset.height)))
    }
}

struct ThreadImageGallery: View {
    let images: [ThreadGalleryImage]
    @State var index: Int
    @Environment(\.dismiss) private var dismiss
    @Environment(\.readingThemeStore) private var readingThemeStore
    @State private var actions = GalleryOriginalActionsModel()
    @State private var actionTask: Task<Void, Never>?
    @State private var originalStatusPage: Int?
    @State private var originalStatus: ThreadGalleryOriginalStatus = .preview
    private var urls: [URL] { images.map(\.preview) }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(Array(urls.enumerated()), id: \.offset) { offset, url in
                    Group {
                        if ThreadGalleryDisplayPolicy.isNear(offset, current: index) {
                            ThreadZoomImage(url: url, originalURL: ThreadGalleryDisplayPolicy.original(for: images[offset],
                                enabled: readingThemeStore.autoLoadOriginalImages, isCurrent: index == offset),
                                index: offset, isActive: index == offset, onOriginalStatus: { status in
                                    guard index == offset else { return }
                                    originalStatusPage = offset
                                    originalStatus = status
                                }, onDismiss: {
                                guard index == offset else { return }
                                dismiss()
                            }, onPage: { delta in
                                let target = offset + delta
                                // The TabView may already have completed its own swipe.
                                guard index == offset, urls.indices.contains(target) else { return }
                                withAnimation(.easeInOut(duration: 0.22)) { index = target }
                            }).contextMenu { originalMenu(for: offset) }
                        } else {
                            Color.black
                        }
                    }.tag(offset).accessibilityHidden(index != offset)
                }
            }.tabViewStyle(.page(indexDisplayMode: .never))
            HStack {
                Button("关闭", systemImage: "xmark") { dismiss() }
                    .accessibilityIdentifier("thread-gallery-close")
                Spacer()
                VStack(spacing: 3) {
                    Text("\(index + 1) / \(urls.count)").accessibilityIdentifier("thread-gallery-index")
                    if originalStatusPage == index, let title = originalStatus.title {
                        Text(title).font(.caption)
                            .accessibilityIdentifier(originalStatus.identifier)
                    }
                }
                Menu {
                    originalMenu(for: index)
                } label: {
                    Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("图片更多操作")
                .accessibilityIdentifier("thread-gallery-original-menu")
            }.foregroundStyle(.white).padding()
            if actions.isBusy {
                VStack(spacing: 12) {
                    ProgressView().tint(.white)
                    Text(actions.progress).foregroundStyle(.white)
                    Button("取消") { actionTask?.cancel() }.frame(minHeight: 44)
                }
                .padding(20)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                .frame(maxHeight: .infinity)
            }
        }
        .sheet(item: Binding(get: { actions.share }, set: { value in
            if value == nil { actions.clearShare() }
        })) { item in
            GalleryOriginalShareView(item: item)
        }
        .alert("原图操作", isPresented: Binding(get: { actions.message != nil },
                                               set: { if !$0 { actions.message = nil } })) {
            Button("好") { actions.message = nil }
        } message: {
            Text(actions.message ?? "")
        }
        .onDisappear { actionTask?.cancel(); actions.clearShare() }
        .accessibilityAction(.escape) { dismiss() }
    }

    @ViewBuilder
    private func originalMenu(for offset: Int) -> some View {
        if images.indices.contains(offset), let original = images[offset].original {
            Button("分享当前原图", systemImage: "square.and.arrow.up") {
                start { await actions.prepareShare(original) }
            }.disabled(actions.isBusy)
            Button("保存当前原图", systemImage: "square.and.arrow.down") {
                start { await actions.save([original]) }
            }.disabled(actions.isBusy)
        } else {
            Button("当前图片没有可确认的原图", systemImage: "info.circle") {
                actions.message = "服务端未提供可确认的原图链接，不会将预览图冒充原图。"
            }
        }
        if images.count > 1 {
            Button("保存全部原图", systemImage: "square.and.arrow.down.on.square") {
                let originals = images.map(\.original)
                start { await actions.save(originals) }
            }
            .disabled(actions.isBusy || !images.contains { $0.original != nil })
        }
    }

    private func start(_ operation: @escaping @MainActor () async -> Void) {
        guard !actions.isBusy, actionTask == nil else { return }
        actionTask = Task {
            await operation()
            actionTask = nil
        }
    }
}

private struct ThreadZoomImage: View {
    let url: URL
    let originalURL: URL?
    let index: Int
    let isActive: Bool
    let onOriginalStatus: (ThreadGalleryOriginalStatus) -> Void
    let onDismiss: () -> Void
    let onPage: (Int) -> Void
    @State private var scale: CGFloat = 1
    @GestureState private var magnification: CGFloat = 1
    @State private var request = UUID()
    @State private var axis: ThreadGalleryDragPolicy.Axis?
    @State private var pull: CGFloat = 0
    @State private var pan = CGSize.zero
    @GestureState private var touching = false
    private var visibleScale: CGFloat { min(4, max(1, scale * magnification)) }

    var body: some View {
        GeometryReader { geometry in
            ThreadGalleryDisplayImage(preview: url, original: originalURL, onStatus: onOriginalStatus) { phase in
                switch phase {
                case .empty: ProgressView().tint(.white)
                case .success(let image):
                    image.resizable().scaledToFit()
                        .scaleEffect(visibleScale)
                        .offset(x: pan.width, y: pan.height + pull)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .clipped()
                        .gesture(MagnifyGesture().updating($magnification) { value, state, _ in
                            state = value.magnification
                        }.onEnded { value in
                            scale = min(4, max(1, scale * value.magnification))
                            pan = ThreadGalleryDragPolicy.clampPan(pan, viewport: geometry.size, scale: scale)
                            resetPull()
                        })
                        .simultaneousGesture(drag(viewport: geometry.size), including: scale <= 1.01 ? .all : .none)
                        .highPriorityGesture(drag(viewport: geometry.size), including: scale > 1.01 ? .all : .none)
                        .onTapGesture(count: 2) {
                            scale = scale <= 1.01 ? 2 : 1
                            pan = .zero
                            resetPull()
                        }
                        .accessibilityIdentifier("thread-gallery-image-\(index)")
                        .accessibilityLabel("查看图片 \(index + 1)")
                        .accessibilityValue("\(Int((visibleScale * 100).rounded()))%")
                case .failure:
                    VStack(spacing: 12) {
                        Text("图片加载失败")
                        Button("重试") { request = UUID() }
                    }.foregroundStyle(.white)
                }
            }
            .id(request).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: touching) { _, active in
            if !active, axis != nil {
                // The gesture state may reset ahead of onEnded in the same
                // update; allow its completion first, then recover cancellation.
                Task { @MainActor in
                    await Task.yield()
                    if !touching && axis != nil { resetPull() }
                }
            }
        }
        .onChange(of: isActive) { _, active in
            if !active { scale = 1; pan = .zero; resetPull() }
        }
    }

    @State private var panStart = CGSize.zero
    private func drag(viewport: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                guard isActive, magnification == 1 else { resetPull(); return }
                if axis == nil {
                    axis = ThreadGalleryDragPolicy.axis(translation: value.translation, scale: scale)
                    panStart = pan
                }
                if axis == .down, scale <= 1.01 {
                    pull = max(0, value.translation.height)
                } else if axis == .pan {
                    pan = ThreadGalleryDragPolicy.clampPan(
                        CGSize(width: panStart.width + value.translation.width,
                               height: panStart.height + value.translation.height),
                        viewport: viewport, scale: scale)
                }
            }
            .onEnded { value in
                let completed = axis ?? .other
                axis = nil
                if isActive, magnification == 1,
                   ThreadGalleryDragPolicy.shouldDismiss(axis: completed, translation: value.translation,
                                                          scale: scale, height: viewport.height) {
                    onDismiss()
                } else if isActive, magnification == 1,
                          let direction = ThreadGalleryDragPolicy.pageDirection(axis: completed,
                              translation: value.translation, scale: scale, width: viewport.width) {
                    resetPull()
                    onPage(direction)
                } else { resetPull() }
            }
    }

    private func resetPull() {
        axis = nil
        withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) { pull = 0 }
    }
}

// AsyncImage can remain in .empty indefinitely (e.g. unsupported file URLs).
// Bound the visible loading state; changing the gallery request recreates it.
enum ThreadImagePhase {
    case empty, success(Image), failure
}

struct ThreadBoundedImage<Content: View>: View {
    let url: URL
    var useInlinePreview = false
    @ViewBuilder let content: (ThreadImagePhase) -> Content
    @State private var timedOut = false
    @State private var useLegacyForAnimation = false

    var body: some View {
        Group {
            #if DEBUG
            if let fixture = Self.fixture(url) { content(.success(Image(uiImage: fixture))) }
            else { networkContent }
            #else
            networkContent
            #endif
        }
        .onChange(of: url) { _, _ in
            timedOut = false
            useLegacyForAnimation = false
        }
    }

    @ViewBuilder private var networkContent: some View {
        if useInlinePreview, !useLegacyForAnimation,
           !["gif", "apng", "webp"].contains(url.pathExtension.lowercased()),
           ThreadListMedia.safeImageURL(url.absoluteString) == url {
            ThreadInlineImagePreview(url: url, onAnimated: { useLegacyForAnimation = true }, content: content)
        } else if timedOut || url.scheme?.lowercased() != "https" ||
            url.host?.isEmpty != false || url.user != nil || url.password != nil {
            content(.failure)
        } else {
            AsyncImage(url: url) { phase in
                switch phase {
                case .empty:
                    content(.empty).task {
                        do {
                            try await Task.sleep(for: .seconds(15))
                            guard !Task.isCancelled else { return }
                            timedOut = true
                        } catch { }
                    }
                case .success(let image): content(.success(image))
                case .failure: content(.failure)
                @unknown default: content(.failure)
                }
            }
        }
    }
    #if DEBUG
    private static func fixture(_ url: URL) -> UIImage? {
        guard ProcessInfo.processInfo.arguments.contains("-ui-testing-gallery-pull") ||
              ProcessInfo.processInfo.arguments.contains("-ui-testing-gallery-originals") ||
              ProcessInfo.processInfo.arguments.contains("-ui-testing-list-media"),
              ProcessInfo.processInfo.arguments.contains("-ui-testing-fixtures"),
              url.host == "fixture.invalid", ["/tieba-gallery-1.png", "/tieba-gallery-2.png", "/tieba-gallery-3.png", "/tieba-gallery-4.png"].contains(url.path) else { return nil }
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 500))
        return renderer.image { context in
            (url.path.hasSuffix("1.png") ? UIColor.systemBlue : UIColor.systemOrange).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 400, height: 500))
            UIColor.white.setFill()
            context.fill(CGRect(x: 80, y: 120, width: 240, height: 260))
        }
    }
    #endif

}


/// Trusted inline CDN images share an explicitly bounded preview cache. The
/// default gallery path retains its original zoom/display fidelity.
private struct ThreadInlineImagePreview<Content: View>: View {
    let url: URL
    let onAnimated: () -> Void
    @ViewBuilder let content: (ThreadImagePhase) -> Content
    @State private var raster: CGImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let raster { content(.success(Image(decorative: raster, scale: 1))) }
            else if failed { content(.failure) }
            else { content(.empty) }
        }
        .task(id: url) {
            raster = nil
            failed = false
            do {
                let value = try await ListMediaThumbnailLoader.inline.image(for: url)
                guard !Task.isCancelled else { return }
                raster = value
            } catch ThreadPreviewImageFailure.animatedImage {
                guard !Task.isCancelled else { return }
                onAnimated()
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
        }
        .onDisappear {
            raster = nil
            failed = false
        }
    }
}
