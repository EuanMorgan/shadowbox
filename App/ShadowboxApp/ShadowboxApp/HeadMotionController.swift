import CoreMotion
import QuartzCore
import ShadowboxCore

/// Optional AirPods tracking. Off until a bout asks for it.
/// Right ear toward the shoulder slips right. Chin down ducks.
/// The first moments of the introduction are the neutral pose.
final class HeadMotionController: NSObject, CMHeadphoneMotionManagerDelegate {
    var onAction: ((PlayerAction) -> Void)?
    private(set) var yawDelta = 0.0

    private let manager = CMHeadphoneMotionManager()
    private var neutralRoll = 0.0
    private var neutralPitch = 0.0
    private var neutralYaw = 0.0
    private var rollSum = 0.0
    private var pitchSum = 0.0
    private var yawSum = 0.0
    private var ignored = 0
    private var samples = 0
    private var calibrated = false
    private var armed = true
    private var lastAction = 0.0
    private var enabled = false

    func setEnabled(_ on: Bool) {
        enabled = on
        yawDelta = 0
        guard on else {
            manager.stopDeviceMotionUpdates()
            calibrated = false
            samples = 0
            return
        }
        guard manager.isDeviceMotionAvailable else { return }
        manager.delegate = self
        resetCalibration()
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let attitude = motion?.attitude else { return }
            self.ingest(roll: attitude.roll, pitch: attitude.pitch, yaw: attitude.yaw)
        }
    }

    func headphoneMotionManagerDidConnect(_ manager: CMHeadphoneMotionManager) {
        guard enabled else { return }
        resetCalibration()
    }

    func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        calibrated = false
        yawDelta = 0
        armed = true
    }

    private func resetCalibration() {
        calibrated = false
        ignored = 0
        samples = 0
        rollSum = 0
        pitchSum = 0
        yawSum = 0
        armed = true
        yawDelta = 0
    }

    private func ingest(roll: Double, pitch: Double, yaw: Double) {
        guard abs(roll) < 2.8, abs(pitch) < 2.8 else { return }
        if !calibrated {
            // The tap that starts the bout is aimed at the phone. Skip that pose
            // so neutral is "looking forward" during the spoken introduction.
            if ignored < 36 {
                ignored += 1
                return
            }
            rollSum += roll
            pitchSum += pitch
            yawSum += yaw
            samples += 1
            if samples >= 24 {
                let count = Double(samples)
                neutralRoll = rollSum / count
                neutralPitch = pitchSum / count
                neutralYaw = yawSum / count
                calibrated = true
            }
            return
        }

        let dRoll = roll - neutralRoll
        let dPitch = pitch - neutralPitch
        yawDelta = wrap(yaw - neutralYaw)

        if abs(dRoll) < 0.1 && dPitch > -0.1 {
            armed = true
        }
        guard armed else { return }
        let now = CACurrentMediaTime()
        guard now - lastAction > 0.28 else { return }

        if dPitch < -0.20 {
            fire(.duck, at: now)
        } else if dRoll > 0.22 {
            fire(.slipRight, at: now)
        } else if dRoll < -0.22 {
            fire(.slipLeft, at: now)
        }
    }

    private func fire(_ action: PlayerAction, at time: Double) {
        armed = false
        lastAction = time
        onAction?(action)
    }

    private func wrap(_ angle: Double) -> Double {
        var value = angle
        while value > .pi { value -= 2 * .pi }
        while value < -.pi { value += 2 * .pi }
        return value
    }
}
