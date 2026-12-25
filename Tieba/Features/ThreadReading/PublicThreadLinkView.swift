import Foundation
import Observation
import SwiftUI

/// Only the established public post route is supported. Query/fragment
/// never become a post/page ID, credential or forwarded network parameter.
struct PublicTiebaThreadRoute: Hashable, Sendable {
    let threadID: Int64
    private init(threadID: Int64) { self.threadID = threadID }

    static func parse(_ input: String) -> Self? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: text),
              components.scheme?.lowercased() == "https",
              components.host?.lowercased() == "tieba.baidu.com",
              components.percentEncodedHost?.lowercased() == "tieba.baidu.com",
              components.user == nil, components.password == nil,
              components.port == nil || components.port == 443,
              components.percentEncodedPath.hasPrefix("/p/") else { return nil }
        let id = String(components.percentEncodedPath.dropFirst(3))
        guard !id.isEmpty, id.utf8.allSatisfy({ (48...57).contains($0) }),
              let value = Int64(id), value > 0, String(value) == id else { return nil }
        return .init(threadID: value)
    }
}

@MainActor @Observable
final class PublicThreadLinkModel {
    enum State: Equatable { case idle, loading, failed(String), ready }
    private(set) var state: State = .idle
    private(set) var revision = 0
    private(set) var reader: NativeThreadDetailModel?
    private var route: PublicTiebaThreadRoute?
    private let service: any TiebaReadOnlyServing
    private let positionStore: LocalReadingPositionStore

    init(service: any TiebaReadOnlyServing, positionStore: LocalReadingPositionStore? = nil) {
        self.service = service
        self.positionStore = positionStore ?? .appStore()
    }

    func submit(_ text: String) {
        revision &+= 1
        reader = nil
        route = PublicTiebaThreadRoute.parse(text)
        state = route == nil
            ? .failed("仅支持可确认的 HTTPS 贴吧帖子链接，如 https://tieba.baidu.com/p/123。")
            : .loading
    }

    func load(revision expected: Int) async {
        guard expected == revision, state == .loading, let route else { return }
        do {
            let page = try await service.fetchPosts(.init(threadID: route.threadID, page: 1, pageSize: 30,
                                                          onlyThreadAuthor: false))
            try Task.checkCancellation()
            guard expected == revision else { return }
            guard let model = NativeThreadDetailModel(publicRoute: route, firstPage: page,
                    service: service, positionStore: positionStore) else {
                state = .failed("无法确认该链接对应的帖子，未打开或记录历史。")
                return
            }
            reader = model
            state = .ready
        } catch is CancellationError {
            if expected == revision { state = .idle }
        } catch {
            guard expected == revision, !Task.isCancelled else {
                if expected == revision { state = .idle }
                return
            }
            state = .failed("链接读取失败，请核对地址并重试。")
        }
    }

    func cancel() {
        revision &+= 1
        route = nil
        reader = nil
        state = .idle
    }

    func closeReader() { cancel() }
}

@MainActor
struct PublicThreadLinkView: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    @State private var input = ""
    @State private var model: PublicThreadLinkModel
    @FocusState private var focused: Bool
    @Bindable var library: LocalProfileLibraryModel
    let loginModel: AccountLoginModel
    let favoritesModel: AuthenticatedFavoritesModel?
    let accountGeneration: Int?

    init(library: LocalProfileLibraryModel, service: any TiebaReadOnlyServing,
         loginModel: AccountLoginModel, favoritesModel: AuthenticatedFavoritesModel?, accountGeneration: Int?) {
        self.library = library
        self.loginModel = loginModel
        self.favoritesModel = favoritesModel
        self.accountGeneration = accountGeneration
        _model = State(initialValue: PublicThreadLinkModel(service: service))
    }

    var body: some View {
        Form {
            Section {
                TextField("https://tieba.baidu.com/p/…", text: $input)
                    .textContentType(.URL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .submitLabel(.go)
                    .onSubmit(submit)
                    .accessibilityIdentifier("public-thread-link-input")
                    .disabled(model.state == .loading)
                Button("打开帖子", action: submit)
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.state == .loading)
                    .accessibilityIdentifier("public-thread-link-open")
                if model.state == .loading {
                    ProgressView("正在读取帖子…")
                    Button("取消读取") { model.cancel() }
                        .accessibilityIdentifier("public-thread-link-cancel")
                }
                if case let .failed(message) = model.state {
                    Text(message).foregroundStyle(.secondary)
                        .accessibilityIdentifier("public-thread-link-error")
                }
            } footer: {
                Text("请主动粘贴完整公开帖子链接。只打开已确认的帖子首页，忽略分享参数与楼层定位；不支持短链或其他网站，不自动读取剪贴板。")
            }
        }
        .readingListAppearance(readingThemeStore.theme)
        .navigationTitle("打开帖子链接")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: model.revision) {
            let revision = model.revision
            await model.load(revision: revision)
        }
        .navigationDestination(isPresented: Binding(
            get: { model.reader != nil },
            set: { if !$0 { model.closeReader() } }
        )) {
            if let reader = model.reader {
                NativeThreadDetailView(model: reader, library: library, loginModel: loginModel,
                    favoritesModel: favoritesModel, accountGeneration: accountGeneration)
            }
        }
    }

    private func submit() {
        guard model.state != .loading else { return }
        focused = false
        model.submit(input)
    }
}
