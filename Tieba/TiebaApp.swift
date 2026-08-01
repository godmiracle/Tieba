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
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-ui-testing-fixtures") {
                UITestingFixture.makeAppRootView()
            } else {
                AppRootView()
            }
#else
            AppRootView()
#endif
        }
    }
}
