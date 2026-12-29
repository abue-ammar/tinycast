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
        func expandingKeepsWidgetsInPlaceAndHeadingsAlignedWithRows(_ size: InterfaceSize) {
            let metrics = size.metrics
            let header = metrics.size.headerPadding + metrics.size.headerHeight
            let compactTop = metrics.widgetTopInset(includesHeader: true)
            #expect(header + metrics.widgetTopInset(includesHeader: false) == compactTop)
            let row = metrics.collectionTopInset(firstIsSection: false)
            let heading = metrics.collectionTopInset(firstIsSection: true) + metrics.spacing.xs
            #expect(heading == row)
            #expect(row == metrics.spacing.md)
        }

        @Test func standardWidgetsAlignVisuallyWithHeadingText() {
            let metrics = InterfaceMetrics.standard
            let header = metrics.size.headerPadding + metrics.size.headerHeight
            let heading = metrics.collectionTopInset(firstIsSection: true) + metrics.spacing.xs
            #expect(header + heading == 54)
            #expect(metrics.widgetTopInset(includesHeader: true) == 56)
            #expect(PalettePresentation.compactWidgets.height(in: metrics) == 128)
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
            let rowTop = metrics.widgetTopInset(includesHeader: true)
            let bottom = compact.height(in: metrics) - rowTop - metrics.size.widgetRowHeight
            #expect(bottom == metrics.spacing.md)
            #expect(PalettePresentation.compactBar.height(in: metrics) == metrics.size.compactHeight)
            #expect(compact.renderingOutset == 0)
            #expect(PalettePresentation.compactBar.renderingOutset == Theme.Size.paletteGlassOutset)
            #expect(PalettePresentation.expanded.height(in: metrics) == metrics.size.panelHeight)
        }
    }
}
