import Foundation
import SwiftUI
import Combine
import simd

// MARK: - Modelos de Entidad y Configuración

struct Entity: Identifiable, Hashable {
    let id: UUID
    var name: String
    var worldPosition: SIMD3<Float>
    var radius: Float
    var isTargetable: Bool
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
    
    static func == (lhs: Entity, rhs: Entity) -> Bool {
        lhs.id == rhs.id
    }
}

struct EntitySnapshot: Identifiable {
    let id: UUID
    let name: String
    let worldPosition: SIMD3<Float>
    let screenPosition: CGPoint
    let distance: Float
    let isVisible: Bool
}

enum FalloffType: Int, CaseIterable, Identifiable {
    case linear = 0
    case quadratic = 1
    var id: Int { rawValue }
    var label: String { self == .linear ? "Lineal" : "Cuadrático" }
}

enum ColorblindMode: Int, CaseIterable, Identifiable {
    case none = 0
    case protanopia = 1
    case deuteranopia = 2
    case tritanopia = 3
    
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .none: return "Ninguno"
        case .protanopia: return "Protanopía"
        case .deuteranopia: return "Deuteranopía"
        case .tritanopia: return "Tritanopía"
        }
    }
}

// MARK: - GameState (Puente Motor <-> UI)

final class GameState: ObservableObject {
    @Published var camPosition: SIMD3<Float> = SIMD3<Float>(0, 1.6, 5)
    @Published var camYaw: Float = 0.0
    @Published var camPitch: Float = 0.0
    @Published var aimAssistActive: Bool = false
    
    @Published var entities: [EntitySnapshot] = []
    
    @Published var currentFPS: Double = 60.0
    @Published var memoryUsageMB: Double = 0.0
    
    var onPurgeTextureCache: (() -> Void)?
    
    // Módulo A: Precisión Asistida
    @AppStorage("aim_enabled") var aimEnabled: Bool = true
    @AppStorage("aim_smoothing") var aimSmoothing: Double = 0.25
    @AppStorage("aim_coneAngle") var aimConeAngle: Double = 15.0
    @AppStorage("aim_maxRange") var aimMaxRange: Double = 40.0
    @AppStorage("aim_intensity") var aimIntensity: Double = 0.45
    @AppStorage("aim_falloffType") var aimFalloffRaw: Int = 1
    
    var aimFalloff: FalloffType {
        get { FalloffType(rawValue: aimFalloffRaw) ?? .quadratic }
        set { aimFalloffRaw = newValue.rawValue; objectWillChange.send() }
    }
    
    // Módulo B: Realce Visual
    @AppStorage("vis_outlineEnabled") var outlineEnabled: Bool = true
    @AppStorage("vis_outlineThickness") var outlineThickness: Double = 1.5
    @AppStorage("vis_outlineOpacity") var outlineOpacity: Double = 0.9
    @AppStorage("vis_outlineR") var outlineR: Double = 0.0
    @AppStorage("vis_outlineG") var outlineG: Double = 1.0
    @AppStorage("vis_outlineB") var outlineB: Double = 0.6
    @AppStorage("vis_showDistance") var showDistanceLabels: Bool = true
    @AppStorage("vis_colorblindMode") var colorblindModeRaw: Int = 0
    @AppStorage("vis_colorblindIntensity") var colorblindIntensity: Double = 1.0
    @AppStorage("vis_highContrast") var highContrastEnabled: Bool = false
    @AppStorage("vis_contrastCurve") var contrastCurve: Double = 1.25
    
    var colorblindMode: ColorblindMode {
        get { ColorblindMode(rawValue: colorblindModeRaw) ?? .none }
        set { colorblindModeRaw = newValue.rawValue; objectWillChange.send() }
    }
    
    // Módulo C: Fijado Suave
    @AppStorage("lock_enabled") var softLockEnabled: Bool = true
    @AppStorage("lock_fovDegrees") var softLockFOV: Double = 20.0
    @AppStorage("lock_maxCorrectionDeg") var softLockMaxDeg: Double = 3.5
    @AppStorage("lock_smoothness") var softLockSmoothness: Double = 6.0
    
    // Módulo D: Rendimiento e Input
    @AppStorage("perf_globalSensitivity") var globalSensitivity: Double = 1.0
    
    var camForward: SIMD3<Float> {
        let cosPitch = cos(camPitch)
        return simd_normalize(SIMD3<Float>(
            sin(camYaw) * cosPitch,
            sin(camPitch),
            -cos(camYaw) * cosPitch
        ))
    }
}
