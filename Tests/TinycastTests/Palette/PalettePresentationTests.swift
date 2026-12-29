import CoreGraphics
import Testing

@testable import Tinycast

extension PaletteSuite {
    @Suite("Presentation")
    struct PalettePresentationTests {
        @Test func onlyAnEmptyCompactLauncherCanShowWidgetsAlone() {
            func resolve(
                compact: Bool = true, mode: PaletteMode = .launcher, expanded: Bool = false,
                query: String = "", widgets: Bool = true
            ) -> PalettePresentation {
                .resolve(
                    compactMode: compact, mode: mode, forceExpanded: expanded,
                    query: query, showCompactWidgets: widgets)
            }
            #expect(resolve() == .compactWidgets)
            #expect(resolve(widgets: false) == .compactBar)
            #expect(resolve(compact: false) == .expanded)
            #expect(resolve(mode: .clipboard) == .expanded)
            #expect(resolve(expanded: true) == .expanded)
            #expect(resolve(query: "notes") == .expanded)
            #expect(resolve(query: " ") == .expanded)
            #expect(resolve(query: " ", widgets: false) == .compactBar)
        }

        @Test(arguments: InterfaceSize.allCases)
        func expandedContentStartsAtTheCompactWidgetPosition(_ size: InterfaceSize) {
            let metrics = size.metrics
            let top: CGFloat = metrics.collectionTopInset(includesHeader: true, firstIsSection: false)
            let expandedHeader = metrics.size.headerPadding + metrics.size.headerHeight
            #expect(top == expandedHeader + metrics.spacing.md)
            #expect(
                expandedHeader + metrics.collectionTopInset(includesHeader: false, firstIsSection: false)
                    == top)
            #expect(
                expandedHeader + metrics.collectionTopInset(includesHeader: false, firstIsSection: true)
                    + metrics.spacing.xs == top)
            #expect(
                InterfaceMetrics.standard.collectionTopInset(includesHeader: true, firstIsSection: false)
                    == 54)
        }

        @Test func compactSearchNeverActivatesAnImplicitWidget() {
            var layout = WidgetLayout()
            layout.add(.weather)
            layout.add(.agenda)
            let compact = PalettePresentation.compactWidgets
            #expect(compact.selectedWidget(nil, in: layout.visible) == nil)
            #expect(compact.selectedWidget(.agenda, in: layout.visible) == .agenda)
            #expect(compact.selectedWidget(.notes, in: layout.visible) == nil)
            #expect(PalettePresentation.compactBar.selectedWidget(.agenda, in: layout.visible) == nil)
            #expect(PalettePresentation.expanded.selectedWidget(nil, in: layout.visible) == .weather)
        }

        @Test(arguments: InterfaceSize.allCases)
        func compactWidgetsFitOneRowBelowSearch(_ size: InterfaceSize) {
            let metrics = size.metrics
            let compact = PalettePresentation.compactWidgets
            let rowTop = metrics.collectionTopInset(includesHeader: true, firstIsSection: false)
            let bottom = compact.height(in: metrics) - rowTop - metrics.size.widgetRowHeight
            #expect(bottom == metrics.spacing.md)
            #expect(compact.height(in: .standard) == 126)
            #expect(PalettePresentation.compactBar.height(in: metrics) == metrics.size.compactHeight)
            #expect(compact.renderingOutset == 0)
            #expect(PalettePresentation.compactBar.renderingOutset == Theme.Size.paletteGlassOutset)
            #expect(PalettePresentation.expanded.height(in: metrics) == metrics.size.panelHeight)
        }
    }
}
