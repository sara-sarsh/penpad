import Foundation

final class LowPassFilter {
    private(set) var hasLast = false
    private(set) var s: Double = 0

    func reset() {
        hasLast = false
        s = 0
    }

    func filter(_ x: Double, alpha: Double) -> Double {
        if !hasLast {
            hasLast = true
            s = x
            return x
        }
        s = alpha * x + (1.0 - alpha) * s
        return s
    }
}

final class OneEuroFilter {
    var minCutoff: Double
    var beta: Double
    var dCutoff: Double

    private let xFilter = LowPassFilter()
    private let dxFilter = LowPassFilter()
    private var lastTimeMs: Double?

    init(minCutoff: Double = 6.5, beta: Double = 0.18, dCutoff: Double = 5.0) {
        self.minCutoff = minCutoff
        self.beta = beta
        self.dCutoff = dCutoff
    }

    func setParams(minCutoff: Double, beta: Double, dCutoff: Double = 5.0) {
        self.minCutoff = minCutoff
        self.beta = beta
        self.dCutoff = dCutoff
    }

    func reset() {
        xFilter.reset()
        dxFilter.reset()
        lastTimeMs = nil
    }

    private func alpha(cutoff: Double, dt: Double) -> Double {
        let tau = 1.0 / (2.0 * Double.pi * max(cutoff, 0.0001))
        return 1.0 / (1.0 + tau / max(dt, 0.0001))
    }

    func filter(_ x: Double, timestampMs: Double) -> Double {
        guard let prevTime = lastTimeMs else {
            lastTimeMs = timestampMs
            _ = xFilter.filter(x, alpha: 1.0)
            _ = dxFilter.filter(0.0, alpha: 1.0)
            return x
        }
        let dt = max(0.001, (timestampMs - prevTime) / 1000.0)
        lastTimeMs = timestampMs
        let prev = xFilter.hasLast ? xFilter.s : x
        let dx = (x - prev) / dt
        let edx = dxFilter.filter(dx, alpha: alpha(cutoff: dCutoff, dt: dt))
        let cutoff = minCutoff + beta * abs(edx)
        return xFilter.filter(x, alpha: alpha(cutoff: cutoff, dt: dt))
    }
}
