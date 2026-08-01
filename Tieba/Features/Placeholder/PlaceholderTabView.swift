import SwiftUI

struct PlaceholderTabView: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let title: String
    let symbol: String
    let message: String

    private var palette: ReadingThemePalette { readingThemeStore.theme.palette }

    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                title,
                systemImage: symbol,
                description: Text(message)
            )
            .background(palette.pageBackground.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
