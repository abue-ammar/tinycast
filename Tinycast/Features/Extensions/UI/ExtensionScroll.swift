import SwiftUI

struct ExtensionPageTrigger: View {
    let request: ExtensionWire.PageRequest
    let load: (ExtensionWire.PageRequest) -> Void

    var body: some View {
        Color.clear
            .frame(height: 1)
            .accessibilityHidden(true)
            .onScrollVisibilityChange { visible in
                if visible { load(request) }
            }
            .id(request)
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
