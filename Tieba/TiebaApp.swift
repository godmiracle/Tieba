//
//  TiebaApp.swift
//  Tieba
//
//  Created by vivian on 2026/7/27.
//

import SwiftUI

@main
struct TiebaApp: App {
    var body: some Scene {
        WindowGroup {
#if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ui-testing-fixtures") {
                AppRootView(home: UITestingFixture.makeHomeView())
            } else {
                AppRootView()
            }
#else
            AppRootView()
#endif
        }
    }
}
