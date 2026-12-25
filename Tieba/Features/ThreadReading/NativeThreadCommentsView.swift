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
                } else if model.comments.isEmpty && model.errorMessage == nil {
                    ContentUnavailableView("暂无楼中楼回复", systemImage: "bubble.left.and.bubble.right")
                } else {
                    List {
                        ForEach(model.comments) { comment in
                            NativeThreadCommentRow(comment: comment)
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
    @State private var selectedImage: ImageSelection?
    private struct ImageSelection: Identifiable { let id: Int }
    private var images: [ThreadGalleryImage] {
        comment.fragments.compactMap(ThreadGalleryImage.from)
            .filter { $0.preview.scheme?.lowercased() == "https" }
    }
    var body: some View {
        let palette = readingThemeStore.theme.palette
        VStack(alignment: .leading, spacing: 6) {
            Text(comment.authorName.isEmpty ? "匿名用户" : comment.authorName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.primaryText)
            ForEach(Array(comment.fragments.enumerated()), id: \.offset) { _, fragment in
                switch fragment {
                case .text(let text), .emoji(let text), .link(let text, _):
                    Text(text).font(.body).foregroundStyle(palette.primaryText)
                        .textSelection(.enabled)
                case .image, .imageWithOriginal:
                    if let media = ThreadGalleryImage.from(fragment), let index = images.firstIndex(of: media) {
                        Button { selectedImage = .init(id: index) } label: {
                            ThreadBoundedImage(url: media.preview) { phase in
                                switch phase {
                                case .empty: ProgressView()
                                case .success(let image): image.resizable().scaledToFit()
                                case .failure: Label("图片加载失败，点击重试", systemImage: "photo.badge.exclamationmark")
                                }
                            }.frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("查看楼中楼图片")
                    }
                case .unknown:
                    EmptyView()
                }
            }
            if let time = comment.createdAt {
                Text(time, style: .relative).font(.caption).foregroundStyle(palette.tertiaryText)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("thread-comment-\(comment.id)")
        .fullScreenCover(item: $selectedImage) { item in
            ThreadImageGallery(images: images, index: item.id)
        }
    }
}
