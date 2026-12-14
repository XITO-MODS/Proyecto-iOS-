import Foundation
import CoreGraphics
import simd

struct PostProcessUniforms {
    var outlineColor: SIMD4<Float>
    var outlineParams: SIMD4<Float>
    var colorblindRow0: SIMD4<Float>
    var colorblindRow1: SIMD4<Float>
    var colorblindRow2: SIMD4<Float>
    var filterParams: SIMD4<Float>
}

enum VisualEnhance {
    static func buildUniforms(from state: GameState, nearZ: Float, farZ: Float) -> PostProcessUniforms {
        let cbMatrix = colorblindMatrix(for: state.colorblindMode)
        return PostProcessUniforms(
            outlineColor: SIMD4<Float>(
                Float(state.outlineR),
                Float(state.outlineG),
                Float(state.outlineB),
                Float(state.outlineOpacity)
            ),
            outlineParams: SIMD4<Float>(
                state.outlineEnabled ? 1.0 : 0.0,
                Float(state.outlineThickness),
                nearZ,
                farZ
            ),
            colorblindRow0: SIMD4<Float>(cbMatrix.columns.0, 0),
            colorblindRow1: SIMD4<Float>(cbMatrix.columns.1, 0),
            colorblindRow2: SIMD4<Float>(cbMatrix.columns.2, 0),
            filterParams: SIMD4<Float>(
                Float(state.colorblindIntensity),
                state.highContrastEnabled ? 1.0 : 0.0,
                Float(state.contrastCurve),
                0.0
            )
        )
    }
    
    static func colorblindMatrix(for mode: ColorblindMode) -> simd_float3x3 {
        switch mode {
        case .none:
            return matrix_identity_float3x3
        case .protanopia:
            return simd_float3x3(rows: [
                SIMD3<Float>(0.567, 0.433, 0.000),
                SIMD3<Float>(0.558, 0.442, 0.000),
                SIMD3<Float>(0.000, 0.242, 0.758)
            ])
        case .deuteranopia:
            return simd_float3x3(rows: [
                SIMD3<Float>(0.625, 0.375, 0.000),
                SIMD3<Float>(0.700, 0.300, 0.000),
                SIMD3<Float>(0.000, 0.300, 0.700)
            ])
        case .tritanopia:
            return simd_float3x3(rows: [
                SIMD3<Float>(0.950, 0.050, 0.000),
                SIMD3<Float>(0.000, 0.433, 0.567),
                SIMD3<Float>(0.000, 0.475, 0.525)
            ])
        }
    }
    
    static func projectToScreen(
        worldPos: SIMD3<Float>,
        viewProjection: simd_float4x4,
        viewportSize: CGSize
    ) -> (point: CGPoint, isVisible: Bool) {
        let clip = viewProjection * SIMD4<Float>(worldPos, 1.0)
        guard clip.w > 0.001 else {
            return (.zero, false)
        }
        let ndc = SIMD3<Float>(clip.x / clip.w, clip.y / clip.w, clip.z / clip.w)
        let visible = (ndc.x >= -1.0 && ndc.x <= 1.0 && ndc.y >= -1.0 && ndc.y <= 1.0 && ndc.z >= 0.0 && ndc.z <= 1.0)
        
        let x = CGFloat((ndc.x + 1.0) * 0.5) * viewportSize.width
        let y = CGFloat((1.0 - ndc.y) * 0.5) * viewportSize.height
        return (CGPoint(x: x, y: y), visible)
    }
}
