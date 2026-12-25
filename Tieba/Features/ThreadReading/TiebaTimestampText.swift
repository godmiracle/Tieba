import SwiftUI

/// Relative labels are recalculated when SwiftUI presents a row, not by a
/// separate timer for every visible item. Absolute source date remains readable.
struct TiebaTimestampText: View {
    let date: Date?
    let kind: TiebaTimestampKind

    var body: some View {
        if let date = TiebaReadingTime.validDate(date),
           let text = TiebaReadingTime.display(date) {
            Text("\(kind.label) \(text)")
                .accessibilityLabel("\(kind.label) \(text)")
                .accessibilityHint(TiebaReadingTime.absolute(date))
        }
    }
}
