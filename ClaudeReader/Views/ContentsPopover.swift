import SwiftUI

/// Table of contents for a local Markdown doc, built from its headings.
struct ContentsPopover: View {
    var onSelect: () -> Void

    @Environment(ReaderModel.self) private var model
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let headings = model.currentHeadings
        let minLevel = headings.map(\.level).min() ?? 1
        Group {
            if headings.isEmpty {
                Text(settings.t("markdown.contents.empty"))
                    .foregroundStyle(.secondary)
                    .padding()
            } else {
                List(headings) { heading in
                    Button {
                        model.scrollToHeading(heading)
                        onSelect()
                    } label: {
                        Text(heading.title)
                            .font(heading.level == minLevel ? .body.weight(.semibold) : .body)
                            .lineLimit(2)
                            .padding(.leading, CGFloat(heading.level - minLevel) * 14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                .listStyle(.plain)
            }
        }
        .frame(width: 320, height: min(480, CGFloat(max(headings.count, 2)) * 28 + 24))
    }
}
