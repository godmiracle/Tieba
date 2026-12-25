import SwiftUI

struct ThreadOrderedContentView: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let fragments: [TiebaContentFragment]
    let identity: String
    let postID: Int64
    @State private var presentation: Presentation?

    private enum Presentation: Identifiable {
        case images(Int)
        case video(URL)
        var id: String {
            switch self {
            case .images(let index): "image-\(index)"
            case .video: "video"
            }
        }
    }

    private var images: [ThreadGalleryImage] { fragments.compactMap(ThreadGalleryImage.from) }

    var body: some View {
        let palette = readingThemeStore.theme.palette
        let images = self.images
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(ThreadReadingBlock.build(fragments).enumerated()), id: \.offset) { offset, block in
                switch block {
                case .text(let text):
                    Text(text)
                        .font(.body)
                        .foregroundStyle(palette.primaryText)
                        .lineSpacing(6)
                        .textSelection(.enabled)
                case .image(let index):
                    if images.indices.contains(index) {
                        Button { presentation = .images(index) } label: {
                            ThreadBoundedImage(url: images[index].preview) { phase in
                                switch phase {
                                case .empty: ProgressView().tint(palette.accent)
                                case .success(let image): image.resizable().scaledToFit()
                                case .failure:
                                    Label("图片加载失败，点击重试", systemImage: "photo.badge.exclamationmark")
                                        .foregroundStyle(palette.secondaryText)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .clipShape(.rect(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(identity == "thread" ? "查看楼层图片 \(index + 1)" : "查看楼中楼图片 \(index + 1)")
                        .accessibilityIdentifier("\(identity)-image-\(postID)-\(index)")
                    }
                case .video(let url):
                    if let url {
                        Button { presentation = .video(url) } label: {
                            Label("播放视频", systemImage: "play.circle.fill")
                                .foregroundStyle(palette.accent)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("\(identity)-video-\(postID)-\(offset)")
                    } else {
                        Label("暂无法播放此视频", systemImage: "video.slash")
                            .font(.subheadline)
                            .foregroundStyle(palette.secondaryText)
                    }
                }
            }
        }
        .fullScreenCover(item: $presentation) { item in
            switch item {
            case .images(let index): ThreadImageGallery(images: images, index: index)
            case .video(let url): ThreadVideoPlayerView(url: url)
            }
        }
    }
}
