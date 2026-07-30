import SwiftUI

@MainActor
struct ProfileLibraryView: View {
    @Bindable var library: LocalProfileLibraryModel
    private let detailService: any TiebaReadOnlyServing
    @State private var clearConfirmation: ClearConfirmation?

    init(library: LocalProfileLibraryModel, detailService: any TiebaReadOnlyServing) {
        self.library = library
        self.detailService = detailService
    }

    var body: some View {
        NavigationStack {
            List {
                Section("浏览记录") {
                    if library.browsingRecords.isEmpty {
                        ContentUnavailableView("暂无浏览记录", systemImage: "clock", description: Text("成功打开的帖子会保存在本机。"))
                            .accessibilityIdentifier("profile-browsing-empty")
                    } else {
                        ForEach(library.browsingRecords) { record in
                            NavigationLink {
                                NativeThreadDetailView(thread: record.snapshot.threadSummary, library: library, service: detailService)
                            } label: {
                                ProfileLibraryThreadRow(thread: record.snapshot.threadSummary, timestamp: record.lastViewedAt)
                            }
                            .accessibilityIdentifier("profile-browsing-row-\(record.id)")
                        }
                    }
                }

                Section("我的收藏") {
                    if library.favoriteRecords.isEmpty {
                        ContentUnavailableView("暂无本机收藏", systemImage: "bookmark", description: Text("在原生帖子详情中可收藏帖子。"))
                            .accessibilityIdentifier("profile-favorites-empty")
                    } else {
                        ForEach(library.favoriteRecords) { record in
                            NavigationLink {
                                NativeThreadDetailView(thread: record.snapshot.threadSummary, library: library, service: detailService)
                            } label: {
                                ProfileLibraryThreadRow(thread: record.snapshot.threadSummary, timestamp: record.favoritedAt)
                            }
                            .accessibilityIdentifier("profile-favorite-row-\(record.id)")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("我的")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("本机资料", systemImage: "ellipsis.circle") {
                        Button("清空浏览记录", role: .destructive) { clearConfirmation = .browsing }
                            .disabled(library.browsingRecords.isEmpty)
                        Button("清空全部本机资料", role: .destructive) { clearConfirmation = .all }
                            .disabled(library.browsingRecords.isEmpty && library.favoriteRecords.isEmpty)
                    }
                    .accessibilityIdentifier("profile-library-actions")
                }
            }
            .confirmationDialog(
                clearConfirmation?.title ?? "",
                isPresented: Binding(get: { clearConfirmation != nil }, set: { if !$0 { clearConfirmation = nil } }),
                titleVisibility: .visible
            ) {
                if let clearConfirmation {
                    Button(clearConfirmation.actionTitle, role: .destructive) {
                        switch clearConfirmation {
                        case .browsing: library.clearBrowsingRecords()
                        case .all: library.clearAllLocalData()
                        }
                        self.clearConfirmation = nil
                    }
                    .accessibilityIdentifier(clearConfirmation.accessibilityIdentifier)
                }
                Button("取消", role: .cancel) { clearConfirmation = nil }
            }
        }
        .accessibilityIdentifier("profile-library")
    }

    private enum ClearConfirmation: Equatable {
        case browsing
        case all

        var title: String {
            switch self {
            case .browsing: "清空全部浏览记录？"
            case .all: "清空全部本机资料？"
            }
        }
        var actionTitle: String { self == .browsing ? "清空浏览记录" : "清空全部资料" }
        var accessibilityIdentifier: String { self == .browsing ? "confirm-clear-browsing" : "confirm-clear-all-local-data" }
    }
}

private struct ProfileLibraryThreadRow: View {
    let thread: ThreadSummary
    let timestamp: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(thread.title).font(.headline).lineLimit(2)
            if !thread.summary.isEmpty { Text(thread.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
            HStack {
                Text(thread.forumName + "吧")
                Spacer()
                Text(timestamp, style: .relative)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}
