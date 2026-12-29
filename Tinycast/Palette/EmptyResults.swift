import SwiftUI

struct LoadingResults: View {
    var body: some View {
        ProgressView()
            .controlSize(.small)
            .scaleEffect(1.25)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel("Loading…")
    }
}

struct EmptyResults<Icon: View>: View {
    let text: String
    var detail: String?
    @ViewBuilder let icon: Icon

    var body: some View {
        VStack(spacing: 8) {
            icon.font(.largeTitle)
                .symbolRenderingMode(.hierarchical).foregroundStyle(.tertiary)
            Text(text).foregroundStyle(.secondary)
            if let detail {
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension EmptyResults where Icon == Image {
    init(text: String, detail: String? = nil, systemImage: String = "magnifyingglass") {
        self.init(text: text, detail: detail) { Image(systemName: systemImage) }
    }
}
