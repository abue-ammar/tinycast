import Foundation

@testable import Tinycast

func derivativeQueueDrained() async {
    await withCheckedContinuation { continuation in
        ImageDerivative.queue.async { continuation.resume() }
    }
}
