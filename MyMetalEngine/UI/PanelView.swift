import SwiftUI

struct PanelView: View {
    @ObservedObject var state: GameState
    
    @State private var isExpanded: Bool = true
    @State private var selectedTab: Int = 0
    @State private var offset: CGSize = CGSize(width: 16, height: 60)
    @State private var dragStartOffset: CGSize = .zero
    
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "slider.horizontal.3")
                    .foregroundStyle(.cyan)
                Text("Motor 3D — Panel")
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                Spacer()
                Text(String(format: "%.0f FPS", state.currentFPS))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.green)
                Button {
                    withAnimation(.spring(response: 0.25)) {
                        isExpanded.toggle()
                    }
                } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.bold())
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(4)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.black.opacity(0.85))
            .gesture(
                DragGesture()
                    .onChanged { value in
                        offset = CGSize(
                            width: dragStartOffset.width + value.translation.width,
                            height: dragStartOffset.height + value.translation.height
                        )
                    }
                    .onEnded { _ in
                        dragStartOffset = offset
                    }
            )
            
            if isExpanded {
                Picker("Módulo", selection: $selectedTab) {
                    Text("Precisión").tag(0)
                    Text("Visual").tag(1)
                    Text("Fijado").tag(2)
                    Text("Rend.").tag(3)
                }
                .pickerStyle(.segmented)
                .padding(8)
                
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        switch selectedTab {
                        case 0: aimAssistTab
                        case 1: visualTab
                        case 2: softLockTab
                        default: performanceTab
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                }
                .frame(maxHeight: 280)
            }
        }
        .frame(width: 300)
        .background(.ultraThinMaterial.opacity(0.95))
        .environment(\.colorScheme, .dark)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.white.opacity(0.15), lineWidth: 1)
        )
        .shadow(radius: 10)
        .offset(offset)
        .onAppear { dragStartOffset = offset }
    }
    
    private var aimAssistTab: some View {
        Group {
            Toggle("Precisión Asistida", isOn: $state.aimEnabled)
            Toggle("Estado Activo (Aim)", isOn: $state.aimAssistActive)
                .tint(.cyan)
            
            sliderRow("Suavizado (Lerp)", value: $state.aimSmoothing, range: 0...1)
            sliderRow("Cono FOV (°)", value: $state.aimConeAngle, range: 5...45)
            sliderRow("Rango Máx (m)", value: $state.aimMaxRange, range: 5...100)
            sliderRow("Intensidad", value: $state.aimIntensity, range: 0...1)
            
            Picker("Falloff", selection: Binding(
                get: { state.aimFalloff },
                set: { state.aimFalloff = $0 }
            )) {
                ForEach(FalloffType.allCases) { type in
                    Text(type.label).tag(type)
                }
            }
            .pickerStyle(.segmented)
        }
        .font(.caption)
    }
    
    private var visualTab: some View {
        Group {
            Toggle("Contornos (Outline)", isOn: $state.outlineEnabled)
            sliderRow("Grosor", value: $state.outlineThickness, range: 0.5...5.0)
            sliderRow("Opacidad", value: $state.outlineOpacity, range: 0...1)
            sliderRow("Color R", value: $state.outlineR, range: 0...1)
            sliderRow("Color G", value: $state.outlineG, range: 0...1)
            sliderRow("Color B", value: $state.outlineB, range: 0...1)
            
            Divider()
            Toggle("Etiquetas de Distancia", isOn: $state.showDistanceLabels)
            
            Divider()
            Picker("Daltonismo", selection: Binding(
                get: { state.colorblindMode },
                set: { state.colorblindMode = $0 }
            )) {
                ForEach(ColorblindMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.menu)
            sliderRow("Intensidad Filtro", value: $state.colorblindIntensity, range: 0...1)
            
            Divider()
            Toggle("Alto Contraste (LUT)", isOn: $state.highContrastEnabled)
            sliderRow("Curva Contraste", value: $state.contrastCurve, range: 0.5...2.5)
        }
        .font(.caption)
    }
    
    private var softLockTab: some View {
        Group {
            Toggle("Fijado Suave (Cámara)", isOn: $state.softLockEnabled)
            sliderRow("FOV Fijado (°)", value: $state.softLockFOV, range: 5...45)
            sliderRow("Máx Corrección (°)", value: $state.softLockMaxDeg, range: 0.5...10)
            sliderRow("Suavidad", value: $state.softLockSmoothness, range: 1...15)
            
            Text(String(format: "Yaw: %.1f° | Pitch: %.1f°",
                        state.camYaw * 180 / .pi,
                        state.camPitch * 180 / .pi))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .font(.caption)
    }
    
    private var performanceTab: some View {
        Group {
            HStack {
                Text("FPS (Promedio móvil):")
                Spacer()
                Text(String(format: "%.1f", state.currentFPS))
                    .monospacedDigit().bold()
            }
            HStack {
                Text("Memoria (Footprint):")
                Spacer()
                Text(String(format: "%.1f MB", state.memoryUsageMB))
                    .monospacedDigit().bold()
            }
            
            Divider()
            sliderRow("Sensibilidad Global", value: $state.globalSensitivity, range: 0.2...3.0)
            
            Button(role: .destructive) {
                state.onPurgeTextureCache?()
            } label: {
                Label("Liberar Memoria (Caché)", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
        }
        .font(.caption)
    }
    
    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: "%.2f", value.wrappedValue))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range)
        }
    }
}
