import SwiftUI

struct TiebaVersionRow: View {
    var body: some View {
        let version = TiebaAppVersion()
        LabeledContent("当前版本", value: version.display)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("当前版本")
            .accessibilityValue(version.display)
            .accessibilityIdentifier("tieba-current-version")
    }
}
