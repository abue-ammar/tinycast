import SwiftUI

struct ResultRowSymbol: View {
    @Environment(\.metrics) private var metrics
    let name: String

    var body: some View {
        IconCache.observeStyle()
        return Image(nsImage: IconCache.symbolIcon(named: name))
            .resizable()
            .frame(width: metrics.size.resultRowIcon, height: metrics.size.resultRowIcon)
            .accessibilityHidden(true)
    }
}
