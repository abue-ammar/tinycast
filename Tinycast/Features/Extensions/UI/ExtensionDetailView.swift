import SwiftUI

struct ExtensionDetailView: View {
    @Environment(\.metrics) private var metrics
    let markdown: String
    let restoredOffset: CGFloat?
    let noteScroll: (CGFloat) -> Void

    var body: some View {
        ScrollView {
            MarkdownView(blocks: MarkdownBlock.parse(markdown))
                .font(metrics.typography.rowTitle)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, metrics.spacing.xxl)
                .padding(.top, metrics.spacing.md)
                .padding(.bottom, metrics.spacing.xxl)
                .hideNativeScrollers()
        }
        .edgeDissolve()
        .thinScrollbar()
        .modifier(ExtensionScrollOffset(restore: restoredOffset, noteOffset: noteScroll))
        // The same limit as an extension's own `open` call.
        .environment(
            \.openURL,
            OpenURLAction { $0.scheme?.lowercased() == "https" ? .systemAction : .discarded })
    }
}
