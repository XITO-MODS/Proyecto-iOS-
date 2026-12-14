import SwiftUI
import MetalKit

struct MetalViewport: UIViewRepresentable {
    @ObservedObject var state: GameState
    @Binding var renderer: Renderer?
    
    func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        let newRenderer = Renderer(mtkView: view, state: state)
        DispatchQueue.main.async {
            self.renderer = newRenderer
        }
        return view
    }
    
    func updateUIView(_ uiView: MTKView, context: Context) {}
}

struct ContentView: View {
    @StateObject private var gameState = GameState()
    @State private var renderer: Renderer?
    @State private var lastDrag: CGPoint? = nil
    
    var body: some View {
        ZStack(alignment: .topLeading) {
            MetalViewport(state: gameState, renderer: $renderer)
                .ignoresSafeArea()
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if let prev = lastDrag {
                                let dx = Float(value.location.x - prev.x) * 0.005
                                let dy = Float(prev.y - value.location.y) * 0.005
                                renderer?.handleLookInput(rawDelta: SIMD2<Float>(dx, dy))
                            }
                            lastDrag = value.location
                        }
                        .onEnded { _ in
                            lastDrag = nil
                        }
                )
            
            Circle()
                .stroke(gameState.aimAssistActive ? Color.cyan : Color.white.opacity(0.6), lineWidth: 1.5)
                .frame(width: 14, height: 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
            
            if gameState.showDistanceLabels {
                ForEach(gameState.entities) { entity in
                    if entity.isVisible {
                        VStack(spacing: 2) {
                            Text(entity.name)
                                .font(.caption2.bold())
                            Text(String(format: "%.1f m", entity.distance))
                                .font(.caption2.monospacedDigit())
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.65))
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .position(x: entity.screenPosition.x, y: entity.screenPosition.y - 28)
                        .allowsHitTesting(false)
                    }
                }
            }
            
            PanelView(state: gameState)
        }
    }
}
