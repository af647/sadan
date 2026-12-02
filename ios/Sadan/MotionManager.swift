import SwiftUI
import Combine
import CoreMotion

@MainActor
final class MotionManager: ObservableObject {
    @Published private(set) var tiltX: Double = 0
    @Published private(set) var tiltY: Double = 0

    private let manager = CMMotionManager()
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.af647.sadan.motion"
        queue.qualityOfService = .userInteractive
        queue.maxConcurrentOperationCount = 1
        return queue
    }()

    func start() {
        guard !manager.isDeviceMotionActive, manager.isDeviceMotionAvailable else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 30.0
        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: queue) { [weak self] motion, _ in
            guard let motion else { return }
            let x = min(max(motion.gravity.x, -1), 1)
            let y = min(max(motion.gravity.y, -1), 1)
            Task { @MainActor [weak self] in
                self?.tiltX = x
                self?.tiltY = y
            }
        }
    }

    func stop() {
        if manager.isDeviceMotionActive {
            manager.stopDeviceMotionUpdates()
        }
        // Reset even if Core Motion has already stopped (for example after an interruption).
        tiltX = 0
        tiltY = 0
    }
}

struct LiquidGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tiltX: Double
    let tiltY: Double

    func body(content: Content) -> some View {
        let x = min(max(tiltX, -1), 1) * 0.18
        let y = min(max(tiltY, -1), 1) * 0.18

        content
            .overlay {
                shape.fill(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.30), location: 0),
                            .init(color: .white.opacity(0.07), location: 0.28),
                            .init(color: .clear, location: 0.56),
                            .init(color: .black.opacity(0.13), location: 1)
                        ],
                        startPoint: UnitPoint(x: 0.04 + x, y: 0.02 + y),
                        endPoint: UnitPoint(x: 0.96 + x, y: 0.98 + y)
                    )
                )
                .blendMode(.screen)
                .allowsHitTesting(false)
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            .white.opacity(0.66),
                            .white.opacity(0.18),
                            .white.opacity(0.05),
                            .white.opacity(0.30)
                        ],
                        startPoint: UnitPoint(x: 0.02 + x, y: 0.02 + y),
                        endPoint: UnitPoint(x: 0.98 + x, y: 0.98 + y)
                    ),
                    lineWidth: 0.65
                )
                .allowsHitTesting(false)
            }
            .animation(.easeOut(duration: 0.18), value: tiltX)
            .animation(.easeOut(duration: 0.18), value: tiltY)
    }
}
