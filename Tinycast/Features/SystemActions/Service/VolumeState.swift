import Foundation

@MainActor
@Observable
final class VolumeState {
    var level: Double

    init(level: Double) {
        self.level = level
    }
}
