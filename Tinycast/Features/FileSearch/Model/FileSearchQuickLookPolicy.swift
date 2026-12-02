import AVFoundation
import UniformTypeIdentifiers

/// macOS has no public query for this, so it follows what the system's own plug-ins declare.
enum FileSearchQuickLookPolicy {
    static func supports(_ result: FileSearchResult) -> Bool {
        guard !result.isDirectory,
            let type = UTType(filenameExtension: result.url.pathExtension), !type.isDynamic
        else { return false }
        if exactTypes.contains(type) { return true }
        // `.ts` is declared as MPEG-TS video, though it is usually TypeScript.
        if type.conforms(to: .mpeg2TransportStream) || type.conforms(to: .threeDContent) { return false }
        if type.conforms(to: .movie) || type.conforms(to: .audio) {
            return AVURLAsset.audiovisualContentTypes.contains { type.conforms(to: $0) }
        }
        return families.contains { type.conforms(to: $0) }
    }

    /// A subtype of any of these previews as its parent does.
    private static let families: [UTType] = [
        .image, .pdf, .plainText, .json, .rtf, .html, .propertyList, .font
    ]

    /// An `.rss` or `.xib` conforms to XML, yet Quick Look draws only its icon.
    private static let exactTypes: Set<UTType> = Set(
        [
            .xml, .webArchive, .usd, .usdz, .realityFile, .sceneKitScene, .x509Certificate, .pkcs12
        ]
            + [
                "public.xhtml",
                "com.pixar.universal-scene-description-binary",
                "com.pixar.universal-scene-description-utf8",
                "public.geometry-definition-format",
                "public.standard-tesselated-geometry-format",
                "public.polygon-file-format",
                "org.khronos.collada.digital-asset-exchange",
                "com.apple.ical.ics",
                "com.apple.mail.email",
                "com.apple.mail.emlx",
                "org.oasis-open.opendocument.text",
                "com.microsoft.word.doc",
                "com.microsoft.word.dot",
                "com.microsoft.excel.xls",
                "com.microsoft.excel.xlt",
                "com.microsoft.powerpoint.ppt",
                "com.microsoft.powerpoint.pot",
                "com.microsoft.powerpoint.pps",
                "org.openxmlformats.wordprocessingml.document",
                "org.openxmlformats.wordprocessingml.document.macroenabled",
                "org.openxmlformats.wordprocessingml.template",
                "org.openxmlformats.wordprocessingml.template.macroenabled",
                "org.openxmlformats.spreadsheetml.sheet",
                "org.openxmlformats.spreadsheetml.sheet.macroenabled",
                "org.openxmlformats.spreadsheetml.template",
                "org.openxmlformats.spreadsheetml.template.macroenabled",
                "org.openxmlformats.presentationml.presentation",
                "org.openxmlformats.presentationml.presentation.macroenabled",
                "org.openxmlformats.presentationml.slideshow",
                "org.openxmlformats.presentationml.slideshow.macroenabled",
                "org.openxmlformats.presentationml.template",
                "org.openxmlformats.presentationml.template.macroenabled",
                "com.apple.iwork.pages.sffpages",
                "com.apple.iwork.pages.sfftemplate",
                "com.apple.iwork.numbers.sffnumbers",
                "com.apple.iwork.numbers.sfftemplate",
                "com.apple.iwork.keynote.sffkey",
                "com.apple.iwork.keynote.sffkth"
            ].compactMap { UTType($0) })
}
