import SwiftUI

struct ExtensionPageFooter: View {
    @Environment(\.metrics) private var metrics
    let session: ExtensionScreenSession

    var body: some View {
        if let failed = session.failedPage {
            HStack(spacing: metrics.spacing.sm) {
                Text(
                    failed.cursor == nil
                        ? String(localized: "Couldn’t load results.")
                        : String(localized: "Couldn’t load more results.")
                )
                .font(metrics.typography.rowTrailing)
                .foregroundStyle(.secondary)
                BarButton(action: { session.retryPage(failed) }) {
                    Text("Retry").font(metrics.typography.bar)
                }
            }
            .frame(maxWidth: .infinity)
        } else if session.isRetryingPage {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity)
                .frame(height: metrics.size.barButtonHeight)
                .accessibilityLabel("Loading…")
        } else if session.reachedPageLimit {
            Text("Narrow your search to see more results.")
                .font(metrics.typography.rowTrailing)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, metrics.spacing.sm)
        } else if let request = session.nextPage {
            Color.clear
                .frame(height: 1)
                .accessibilityHidden(true)
                .onScrollVisibilityChange { visible in
                    if visible { session.loadNextPage(request) }
                }
                .id(request)
        }
    }
}

struct ExtensionScroll: ViewModifier {
    let noteAnchor: (String?) -> Void
    @State private var anchor: String?

    func body(content: Content) -> some View {
        content
            .scrollPosition(id: $anchor, anchor: .top)
            .onChange(of: anchor) { _, id in noteAnchor(id) }
    }
}

struct ExtensionScrollOffset: ViewModifier {
    let restore: CGFloat?
    let noteOffset: (CGFloat) -> Void
    @State private var position = ScrollPosition()

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) {
                max(0, $0.contentOffset.y + $0.contentInsets.top)
            } action: { _, offset in
                noteOffset(offset)
            }
            .onChange(of: restore, initial: true) { _, offset in
                if let offset { position.scrollTo(y: offset) }
            }
    }
}
