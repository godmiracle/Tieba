import SwiftUI

struct PlaceholderTabView: View {
    let title: String
    let symbol: String
    let message: String

    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                title,
                systemImage: symbol,
                description: Text(message)
            )
            .navigationTitle(title)
        }
    }
}
