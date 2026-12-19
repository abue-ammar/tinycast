import Foundation
import Testing

@testable import Tinycast

extension PlatformSuite {
    @Suite("Localized Resources")
    struct LocalizedResourceTests {
        static let languages = ["en", "de", "es", "fr", "ja", "ko", "pt", "ru", "zh-Hans"]

        /// Built per language, since a resource's bundle and locale are fixed when it is made.
        struct Resource: CustomTestStringConvertible, Sendable {
            let testDescription: String
            var key: StaticString?
            let value: String.LocalizationValue

            func resource(
                bundle: LocalizedStringResource.BundleDescription, locale: Locale
            ) -> LocalizedStringResource {
                guard let key else { return LocalizedStringResource(value, locale: locale, bundle: bundle) }
                return LocalizedStringResource(key, defaultValue: value, locale: locale, bundle: bundle)
            }
        }

        static let resources: [Resource] = {
            let name = "Notes"
            return [
                Resource(testDescription: "a translated key", value: "Cancel"),
                Resource(testDescription: "a key the catalog lacks", value: "Tinycast missing key"),
                Resource(
                    testDescription: "a contextual key", key: "apple-shortcuts-section", value: "Shortcuts"),
                Resource(
                    testDescription: "a contextual key the catalog lacks", key: "tinycast-missing-key",
                    value: "Cancel"),
                Resource(testDescription: "an interpolated key", value: "Customize \(name)"),
                Resource(testDescription: "a literal percent sign", value: "Set Volume to 25%")
            ] + [1, 2, 5].map { Resource(testDescription: "a plural of \($0)", value: "\($0) hidden items") }
        }()

        @Test(arguments: languages)
        func theAppBundleLocalizesEachLanguage(_ language: String) {
            #expect(Bundle.tinycast.localizations.contains(language))
            #expect(Bundle.tinycast.url(forResource: language, withExtension: "lproj") != nil)
        }

        /// Each language's own table stands in for a process running in that language.
        @Test(arguments: languages, resources)
        func resolvingMatchesStringLocalized(_ language: String, _ resource: Resource) throws {
            let table = try #require(Bundle.tinycast.url(forResource: language, withExtension: "lproj"))
            let value = resource.resource(bundle: .atURL(table), locale: Locale(identifier: language))
            #expect(value.resolved() == String(localized: value))
        }

        @Test(arguments: resources)
        func resolvingTheAppBundleMatchesStringLocalized(_ resource: Resource) {
            let value = resource.resource(bundle: .main, locale: .current)
            #expect(value.resolved() == String(localized: value))
        }
    }
}
