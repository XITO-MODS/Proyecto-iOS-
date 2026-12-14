import Foundation
import simd

struct SoftLockConfig {
    var enabled: Bool
    var fovDegrees: Float
    var maxCorrectionDeg: Float
    var smoothness: Float
}

final class CameraSystem {
    func update(
        dt: Float,
        camPosition: SIMD3<Float>,
        camYaw: inout Float,
        camPitch: inout Float,
        entities: [Entity],
        aimAssistActive: Bool,
        config: SoftLockConfig
    ) {
        guard config.enabled && aimAssistActive && dt > 0 else { return }
        
        let cosPitch = cos(camPitch)
        let forward = simd_normalize(SIMD3<Float>(
            sin(camYaw) * cosPitch,
            sin(camPitch),
            -cos(camYaw) * cosPitch
        ))
        
        let minDot = cos(config.fovDegrees * .pi / 180.0)
        var bestScore: Float = 0.0
        var bestDir: SIMD3<Float>? = nil
        
        for entity in entities where entity.isTargetable {
            let vec = entity.worldPosition - camPosition
            let dist = simd_length(vec)
            guard dist > 0.1 else { continue }
            
            let dir = vec / dist
            let dotVal = simd_dot(forward, dir)
            guard dotVal >= minDot else { continue }
            
            let distWeight = 1.0 / (1.0 + dist * 0.05)
            let score = dotVal * distWeight
            if score > bestScore {
                bestScore = score
                bestDir = dir
            }
        }
        
        guard let targetDir = bestDir else { return }
        
        let targetYaw = atan2(targetDir.x, -targetDir.z)
        let targetPitch = asin(max(-1.0, min(1.0, targetDir.y)))
        
        let yawDiff = normalizeAngle(targetYaw - camYaw)
        let pitchDiff = targetPitch - camPitch
        
        let maxRad = config.maxCorrectionDeg * .pi / 180.0
        let clampedYaw = max(-maxRad, min(maxRad, yawDiff))
        let clampedPitch = max(-maxRad, min(maxRad, pitchDiff))
        
        let factor = min(1.0, config.smoothness * dt)
        camYaw += clampedYaw * factor
        camPitch = max(-1.45, min(1.45, camPitch + clampedPitch * factor))
    }
    
    private func normalizeAngle(_ angle: Float) -> Float {
        var a = angle
        while a > .pi { a -= 2 * .pi }
        while a < -.pi { a += 2 * .pi }
        return a
    }
}
