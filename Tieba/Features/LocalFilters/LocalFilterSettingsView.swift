import SwiftUI

@MainActor
struct LocalFilterSettingsView: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    @Environment(\.localFilterStore) private var store
    @State private var keyword = ""
    @State private var forumName = ""
    private enum Input: Hashable { case keyword, forum }
    @FocusState private var focusedInput: Input?

    var body: some View {
        Form {
            Section {
                Toggle("启用本机屏蔽", isOn: Binding(get: { store.isEnabled }, set: { store.setEnabled($0) }))
                    .disabled(store.isReadOnly)
                    .accessibilityIdentifier("local-filter-enabled")
                if store.isReadOnly {
                    Label("规则无法读取，已停止写入以保护原有数据。", systemImage: "exclamationmark.shield")
                        .accessibilityIdentifier("local-filter-readonly")
                    Button("重新读取") { store.reload() }
                }
            } footer: {
                Text("仅影响本机首页推荐、热榜和吧内帖子列表。不会修改贴吧账号、收藏、浏览记录，也不隐藏已打开的主楼。随时可暂停或解除规则。")
            }

            Section {
                TextField("添加关键词", text: $keyword)
                    .focused($focusedInput, equals: .keyword)
                    .submitLabel(.done)
                    .onSubmit(addKeyword)
                    .accessibilityIdentifier("local-filter-keyword-input")
                    .disabled(store.isReadOnly)
                Button("添加关键词", action: addKeyword)
                .disabled(!store.canAddKeyword(keyword))
                .accessibilityIdentifier("local-filter-add-keyword")
                rules(of: "关键词")
            } header: {
                Text("关键词")
            } footer: {
                Text("匹配标题和摘要，忽略大小写、全角差异及连续空白。")
            }

            Section {
                rules(of: "用户")
            } header: {
                Text("用户")
            } footer: {
                Text("长按帖子选择屏蔽作者，仅匹配明确的公开用户标识；没有可靠标识的用户不会按相同昵称误屏蔽。")
            }

            Section {
                TextField("贴吧精确名称", text: $forumName)
                    .focused($focusedInput, equals: .forum)
                    .submitLabel(.done)
                    .onSubmit(addForum)
                    .accessibilityIdentifier("local-filter-forum-input")
                    .disabled(store.isReadOnly)
                Button("添加贴吧名称", action: addForum)
                .disabled(!store.canAddForumName(forumName))
                .accessibilityIdentifier("local-filter-add-forum")
                rules(of: "贴吧")
            } header: {
                Text("贴吧")
            } footer: {
                Text("优先通过帖子长按菜单按确切贴吧标识添加；手动名称规则只匹配完全相同的名称，不匹配相似吧名。")
            }
            if !store.isReadOnly && !store.mayAdd {
                Text("已达到本机规则上限（200 条），解除不需要的规则后可继续添加。")
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            LocalFilterFeedback()
        }
        .readingListAppearance(readingThemeStore.theme)
        .navigationTitle("本机屏蔽")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func addKeyword() {
        if store.addKeyword(keyword) { keyword = ""; focusedInput = nil }
    }

    private func addForum() {
        if store.addForumName(forumName) { forumName = ""; focusedInput = nil }
    }

    @ViewBuilder
    private func rules(of kind: String) -> some View {
        let rules = store.rules.filter { $0.kindTitle == kind }
        if rules.isEmpty && !store.isReadOnly {
            Text("暂无规则").foregroundStyle(.secondary)
        }
        ForEach(rules) { rule in
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(rule.label)
                    Text("\(rule.matchDescription) · \(rule.origin.title)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("解除") { _ = store.remove(rule.id) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("解除屏蔽 \(rule.label)")
                    .frame(minHeight: 44)
                    .disabled(store.isReadOnly)
            }
        }
    }
}

/// The same reversible local-only actions are used in all public thread lists.
struct LocalFilterThreadMenu: View {
    @Environment(\.localFilterStore) private var store
    let thread: ThreadSummary
    let origin: LocalFilterOrigin

    var body: some View {
        if store.hasConfirmedAuthor(thread) {
            Button("屏蔽此作者（本机）", systemImage: "person.crop.circle.badge.minus") {
                _ = store.blockAuthor(thread, origin: origin)
            }
            .disabled(!store.canBlockAuthor(thread))
            .accessibilityIdentifier("local-filter-block-author")
        } else {
            Button("缺少可靠用户标识", systemImage: "person.crop.circle.badge.questionmark") {}
                .disabled(true)
        }
        Button("屏蔽此吧（本机）", systemImage: "eye.slash") {
            _ = store.blockForum(thread, origin: origin)
        }
        .disabled(!store.canBlockForum(thread))
        .accessibilityIdentifier("local-filter-block-forum")
    }
}

struct LocalFilterFeedback: View {
    @Environment(\.localFilterStore) private var store
    @Environment(\.readingThemeStore) private var readingThemeStore

    var body: some View {
        if let rule = store.lastAddedRule {
            HStack {
                Text(store.isEnabled ? "已添加本机屏蔽：\(rule.label)" : "已添加规则（屏蔽已暂停）")
                    .font(.footnote)
                    .lineLimit(2)
                    .foregroundStyle(readingThemeStore.theme.palette.primaryText)
                Spacer()
                Button("撤销") { store.undoLastAddition() }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("local-filter-undo")
                Button { store.dismissFeedback() } label: {
                    Image(systemName: "xmark")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("关闭提示")
            }
            .padding(.horizontal, 12)
            .background(readingThemeStore.theme.palette.surface)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("local-filter-added")
        }
    }
}

struct LocalFilteredRowsNotice: View {
    let hiddenCount: Int
    let allHidden: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(allHidden ? "已加载帖子均被本机规则隐藏" : "已按本机规则隐藏 \(hiddenCount) 条帖子",
                  systemImage: "eye.slash")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            NavigationLink("管理本机屏蔽") { LocalFilterSettingsView() }
                .font(.subheadline)
                .frame(minHeight: 44)
                .accessibilityIdentifier("local-filter-manage")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("local-filter-list-notice")
    }
}
