import Foundation

/// Coalesces unload requests received while the vision engine owns active buffers.
/// The engine consumes this request from analyze()'s defer after the operation exits.
struct DeferredVisionUnloadRequest {
    private(set) var isPending = false

    mutating func requestIfBusy(_ isBusy: Bool) -> Bool {
        guard isBusy else { return false }
        isPending = true
        return true
    }

    mutating func consume() -> Bool {
        let wasPending = isPending
        isPending = false
        return wasPending
    }
}
