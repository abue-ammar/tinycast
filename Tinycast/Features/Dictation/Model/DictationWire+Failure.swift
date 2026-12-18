import DictationCore
import Foundation

extension DictationWire {
    enum Failure: LocalizedError {
        case notInstalled, busy, unavailable
        var errorDescription: String? {
            switch self {
            case .notInstalled: String(localized: "Download the selected dictation model first.")
            case .busy: String(localized: "Wait for the current dictation to finish.")
            case .unavailable: String(localized: "The dictation model couldn't process the recording.")
            }
        }
    }
}
