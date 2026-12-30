import SwiftUI

@MainActor
struct NativeThreadCommentsView: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    @Environment(\.dismiss) private var dismiss
    let model: NativeThreadCommentsModel
    @State private var requestRevision = 0
    private var theme: ReadingTheme { readingThemeStore.theme }

    var body: some View {
        NavigationStack {
            Group {
                if !model.hasLoaded && model.errorMessage == nil {
                    ProgressView()
                        .accessibilityLabel("正在加载楼中楼")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if model.comments.isEmpty && model.errorMessage == nil && !model.hasMore && model.paginationNotice == nil {
                    ContentUnavailableView("暂无楼中楼回复", systemImage: "bubble.left.and.bubble.right")
                } else {
                    List {
                        ForEach(model.comments) { comment in
                            NativeThreadCommentRow(comment: comment)
                        }
                        if model.comments.isEmpty && model.hasMore && model.errorMessage == nil && !model.isLoading {
                            Text("本页没有回复，可继续加载下一页。")
                                .foregroundStyle(theme.palette.secondaryText)
                        }
                        if let notice = model.paginationNotice {
                            Label(notice, systemImage: "info.circle")
                                .font(.footnote).foregroundStyle(theme.palette.secondaryText)
                        }
                        if let errorMessage = model.errorMessage {
                            Text(errorMessage).foregroundStyle(theme.palette.secondaryText)
                            Button("重试") { requestRevision += 1 }
                                .buttonStyle(.plain)
                                .frame(minHeight: 44)
                                .accessibilityIdentifier("thread-comments-retry")
                        } else if model.isLoading {
                            ProgressView().frame(maxWidth: .infinity)
                                .accessibilityLabel("正在加载更多楼中楼")
                        } else if model.hasMore {
                            Button("加载更多") { requestRevision += 1 }
                                .buttonStyle(.plain)
                                .frame(minHeight: 44)
                                .accessibilityIdentifier("thread-comments-more")
                        }
                    }
                    .listStyle(.plain)
                    .readingListAppearance(theme)
                }
            }
            .background(theme.palette.pageBackground)
            .navigationTitle("\(model.floor) 楼 · 楼中楼")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .accessibilityIdentifier("thread-comments-close")
                }
            }
            .task(id: requestRevision) { await model.loadNext() }
            .tint(theme.palette.accent)
            .preferredColorScheme(theme.preferredColorScheme)
        }
    }
}

private struct NativeThreadCommentRow: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let comment: TiebaComment
    var body: some View {
        let palette = readingThemeStore.theme.palette
        VStack(alignment: .leading, spacing: 6) {
            Text(comment.authorName.isEmpty ? "匿名用户" : comment.authorName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.primaryText)
            ThreadOrderedContentView(fragments: comment.fragments, identity: "comment", postID: comment.id)
            TiebaTimestampText(date: comment.createdAt, kind: .reply)
                .font(.caption).foregroundStyle(palette.tertiaryText)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("thread-comment-\(comment.id)")
    }
}
