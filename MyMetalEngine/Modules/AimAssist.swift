import Foundation
import simd

struct AimAssistConfig {
    var enabled: Bool
    var smoothing: Float
    var coneAngleDeg: Float
    var maxRange: Float
    var intensity: Float
    var falloff: FalloffType
    var globalSensitivity: Float
}

final class InputSystem {
    private var smoothedDelta: SIMD2<Float> = .zero
    
    func applyAimAssist(
        rawDelta: SIMD2<Float>,
        camPosition: SIMD3<Float>,
        camForward: SIMD3<Float>,
        camYaw: Float,
        camPitch: Float,
        entities: [Entity],
        aimActive: Bool,
        config: AimAssistConfig
    ) -> SIMD2<Float> {
        let scaledDelta = rawDelta * config.globalSensitivity
        let alpha = max(0.01, min(1.0, 1.0 - config.smoothing))
        smoothedDelta = simd_mix(smoothedDelta, scaledDelta, SIMD2<Float>(repeating: alpha))
        
        guard config.enabled && aimActive else {
            return smoothedDelta
        }
        
        let minCos = cos(config.coneAngleDeg * .pi / 180.0)
        var bestWeight: Float = 0.0
        var bestDir: SIMD3<Float>? = nil
        
        for entity in entities where entity.isTargetable {
            let toTarget = entity.worldPosition - camPosition
            let dist = simd_length(toTarget)
            guard dist > 0.001 && dist <= config.maxRange else { continue }
            
            let dir = toTarget / dist
            let cosAngle = simd_dot(camForward, dir)
            guard cosAngle >= minCos else { continue }
            
            let normDist = max(0.0, min(1.0, 1.0 - (dist / config.maxRange)))
            let falloffFactor: Float = (config.falloff == .linear) ? normDist : (normDist * normDist)
            let weight = config.intensity * falloffFactor * cosAngle
            
            if weight > bestWeight {
                bestWeight = weight
                bestDir = dir
            }
        }
        
        guard let targetDir = bestDir else {
            return smoothedDelta
        }
        
        let targetYaw = atan2(targetDir.x, -targetDir.z)
        let targetPitch = asin(max(-1.0, min(1.0, targetDir.y)))
        
        let yawDiff = normalizeAngle(targetYaw - camYaw)
        let pitchDiff = targetPitch - camPitch
        
        let pullDelta = SIMD2<Float>(yawDiff, pitchDiff) * bestWeight * 0.15
        return smoothedDelta + pullDelta
    }
    
    private func normalizeAngle(_ angle: Float) -> Float {
        var a = angle
        while a > .pi { a -= 2 * .pi }
        while a < -.pi { a += 2 * .pi }
        return a
    }
}
