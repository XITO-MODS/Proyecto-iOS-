import Foundation
import Metal
import MetalKit
import simd

struct SceneUniforms {
    var viewProjection: simd_float4x4
    var modelMatrix: simd_float4x4
    var baseColor: SIMD4<Float>
}

final class Renderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let state: GameState
    
    private var scenePipeline: MTLRenderPipelineState!
    private var postPipeline: MTLRenderPipelineState!
    private var depthState: MTLDepthStencilState!
    
    private var cubeVertexBuffer: MTLBuffer!
    private var cubeVertexCount: Int = 0
    
    private let maxFramesInFlight = 3
    private let inflightSemaphore: DispatchSemaphore
    private var frameBufferIndex: Int = 0
    private var postUniformBuffers: [MTLBuffer] = []
    
    private var offscreenColorTex: MTLTexture?
    private var offscreenDepthTex: MTLTexture?
    private var viewportSize: CGSize = .zero
    
    private let inputSystem = InputSystem()
    private let cameraSystem = CameraSystem()
    private let perfMonitor = PerformanceMonitor()
    private let textureCache = TextureCache()
    
    private var worldEntities: [Entity] = [
        Entity(id: UUID(), name: "Objetivo Alpha", worldPosition: SIMD3<Float>(-2.5, 1.5, -6.0), radius: 0.7, isTargetable: true),
        Entity(id: UUID(), name: "Objetivo Beta",  worldPosition: SIMD3<Float>( 0.0, 1.8, -10.0), radius: 0.7, isTargetable: true),
        Entity(id: UUID(), name: "Objetivo Gamma", worldPosition: SIMD3<Float>( 3.0, 1.4, -7.5), radius: 0.7, isTargetable: true)
    ]
    private var visibleEntitySet: Set<Entity> = []
    private var snapshotScratch: [EntitySnapshot] = []
    private var uiPublishCounter: Int = 0
    
    init?(mtkView: MTKView, state: GameState) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.commandQueue = queue
        self.state = state
        self.inflightSemaphore = DispatchSemaphore(value: maxFramesInFlight)
        super.init()
        
        mtkView.device = device
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.clearColor = MTLClearColor(red: 0.08, green: 0.1, blue: 0.14, alpha: 1.0)
        mtkView.delegate = self
        
        setupPipelines(view: mtkView)
        setupCubeMesh()
        setupUniformBuffers()
        
        state.onPurgeTextureCache = { [weak self] in
            self?.textureCache.purgeUnused()
        }
    }
    
    func handleLookInput(rawDelta: SIMD2<Float>) {
        let config = AimAssistConfig(
            enabled: state.aimEnabled,
            smoothing: Float(state.aimSmoothing),
            coneAngleDeg: Float(state.aimConeAngle),
            maxRange: Float(state.aimMaxRange),
            intensity: Float(state.aimIntensity),
            falloff: state.aimFalloff,
            globalSensitivity: Float(state.globalSensitivity)
        )
        let adjusted = inputSystem.applyAimAssist(
            rawDelta: rawDelta,
            camPosition: state.camPosition,
            camForward: state.camForward,
            camYaw: state.camYaw,
            camPitch: state.camPitch,
            entities: worldEntities,
            aimActive: state.aimAssistActive,
            config: config
        )
        state.camYaw += adjusted.x
        state.camPitch = max(-1.45, min(1.45, state.camPitch + adjusted.y))
    }
    
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        viewportSize = view.bounds.size
        rebuildOffscreenTextures(size: size)
    }
    
    func draw(in view: MTKView) {
        _ = inflightSemaphore.wait(timeout: .distantFuture)
        
        let (dt, fps) = perfMonitor.tick()
        frameBufferIndex = (frameBufferIndex + 1) % maxFramesInFlight
        
        var yaw = state.camYaw
        var pitch = state.camPitch
        cameraSystem.update(
            dt: dt,
            camPosition: state.camPosition,
            camYaw: &yaw,
            camPitch: &pitch,
            entities: worldEntities,
            aimAssistActive: state.aimAssistActive,
            config: SoftLockConfig(
                enabled: state.softLockEnabled,
                fovDegrees: Float(state.softLockFOV),
                maxCorrectionDeg: Float(state.softLockMaxDeg),
                smoothness: Float(state.softLockSmoothness)
            )
        )
        state.camYaw = yaw
        state.camPitch = pitch
        
        let aspect = Float(max(1.0, view.drawableSize.width / max(1.0, view.drawableSize.height)))
        let nearZ: Float = 0.1
        let farZ: Float = 100.0
        let proj = perspectiveMatrix(fovY: 60.0 * .pi / 180.0, aspect: aspect, nearZ: nearZ, farZ: farZ)
        let viewMat = lookAtMatrix(eye: state.camPosition, target: state.camPosition + state.camForward, up: SIMD3<Float>(0, 1, 0))
        let viewProj = proj * viewMat
        
        visibleEntitySet.removeAll(keepingCapacity: true)
        snapshotScratch.removeAll(keepingCapacity: true)
        let boundsSize = view.bounds.size
        
        for entity in worldEntities {
            let (pt, vis) = VisualEnhance.projectToScreen(worldPos: entity.worldPosition, viewProjection: viewProj, viewportSize: boundsSize)
            if vis { visibleEntitySet.insert(entity) }
            let dist = simd_distance(state.camPosition, entity.worldPosition)
            snapshotScratch.append(EntitySnapshot(
                id: entity.id,
                name: entity.name,
                worldPosition: entity.worldPosition,
                screenPosition: pt,
                distance: dist,
                isVisible: vis
            ))
        }
        
        uiPublishCounter += 1
        if uiPublishCounter >= 3 {
            uiPublishCounter = 0
            let snapshots = snapshotScratch
            let memMB = perfMonitor.currentMemoryFootprintMB()
            DispatchQueue.main.async { [weak self] in
                self?.state.entities = snapshots
                self?.state.currentFPS = fps
                self?.state.memoryUsageMB = memMB
            }
        }
        
        guard let drawable = view.currentDrawable,
              let finalPassDesc = view.currentRenderPassDescriptor,
              let colorTex = offscreenColorTex,
              let depthTex = offscreenDepthTex,
              let cmdBuffer = commandQueue.makeCommandBuffer() else {
            inflightSemaphore.signal()
            return
        }
        
        cmdBuffer.addCompletedHandler { [weak self] _ in
            self?.inflightSemaphore.signal()
        }
        
        let scenePass = MTLRenderPassDescriptor()
        scenePass.colorAttachments[0].texture = colorTex
        scenePass.colorAttachments[0].loadAction = .clear
        scenePass.colorAttachments[0].storeAction = .store
        scenePass.colorAttachments[0].clearColor = view.clearColor
        scenePass.depthAttachment.texture = depthTex
        scenePass.depthAttachment.loadAction = .clear
        scenePass.depthAttachment.storeAction = .store
        scenePass.depthAttachment.clearDepth = 1.0
        
        if let enc = cmdBuffer.makeRenderCommandEncoder(descriptor: scenePass) {
            enc.setRenderPipelineState(scenePipeline)
            enc.setDepthStencilState(depthState)
            enc.setVertexBuffer(cubeVertexBuffer, offset: 0, index: 0)
            
            for entity in worldEntities {
                var model = matrix_identity_float4x4
                model.columns.3 = SIMD4<Float>(entity.worldPosition, 1.0)
                var uniforms = SceneUniforms(
                    viewProjection: viewProj,
                    modelMatrix: model,
                    baseColor: SIMD4<Float>(0.85, 0.3, 0.25, 1.0)
                )
                enc.setVertexBytes(&uniforms, length: MemoryLayout<SceneUniforms>.stride, index: 1)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: cubeVertexCount)
            }
            enc.endEncoding()
        }
        
        var postUniforms = VisualEnhance.buildUniforms(from: state, nearZ: nearZ, farZ: farZ)
        let uBuf = postUniformBuffers[frameBufferIndex]
        memcpy(uBuf.contents(), &postUniforms, MemoryLayout<PostProcessUniforms>.stride)
        
        if let enc = cmdBuffer.makeRenderCommandEncoder(descriptor: finalPassDesc) {
            enc.setRenderPipelineState(postPipeline)
            enc.setFragmentTexture(colorTex, index: 0)
            enc.setFragmentTexture(depthTex, index: 1)
            enc.setFragmentBuffer(uBuf, offset: 0, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }
        
        cmdBuffer.present(drawable)
        cmdBuffer.commit()
    }
    
    private func setupPipelines(view: MTKView) {
        let library = device.makeDefaultLibrary()!
        
        let vDesc = MTLVertexDescriptor()
        vDesc.attributes[0].format = .float3; vDesc.attributes[0].offset = 0; vDesc.attributes[0].bufferIndex = 0
        vDesc.attributes[1].format = .float3; vDesc.attributes[1].offset = 16; vDesc.attributes[1].bufferIndex = 0
        vDesc.layouts[0].stride = 32
        
        let sDesc = MTLRenderPipelineDescriptor()
        sDesc.vertexFunction = library.makeFunction(name: "scene_vertex")
        sDesc.fragmentFunction = library.makeFunction(name: "scene_fragment")
        sDesc.vertexDescriptor = vDesc
        sDesc.colorAttachments[0].pixelFormat = view.colorPixelFormat
        sDesc.depthAttachmentPixelFormat = .depth32Float
        scenePipeline = try! device.makeRenderPipelineState(descriptor: sDesc)
        
        let pDesc = MTLRenderPipelineDescriptor()
        pDesc.vertexFunction = library.makeFunction(name: "post_vertex")
        pDesc.fragmentFunction = library.makeFunction(name: "post_fragment")
        pDesc.colorAttachments[0].pixelFormat = view.colorPixelFormat
        postPipeline = try! device.makeRenderPipelineState(descriptor: pDesc)
        
        let dDesc = MTLDepthStencilDescriptor()
        dDesc.depthCompareFunction = .less
        dDesc.isDepthWriteEnabled = true
        depthState = device.makeDepthStencilState(descriptor: dDesc)
    }
    
    private func setupUniformBuffers() {
        for _ in 0..<maxFramesInFlight {
            let buf = device.makeBuffer(length: MemoryLayout<PostProcessUniforms>.stride, options: .storageModeShared)!
            postUniformBuffers.append(buf)
        }
    }
    
    private func rebuildOffscreenTextures(size: CGSize) {
        let w = max(1, Int(size.width))
        let h = max(1, Int(size.height))
        
        let cDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        cDesc.usage = [.renderTarget, .shaderRead]
        cDesc.storageMode = .private
        offscreenColorTex = device.makeTexture(descriptor: cDesc)
        
        let dDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
        dDesc.usage = [.renderTarget, .shaderRead]
        dDesc.storageMode = .private
        offscreenDepthTex = device.makeTexture(descriptor: dDesc)
    }
    
    private func setupCubeMesh() {
        struct V { var p: SIMD3<Float>; var n: SIMD3<Float> }
        let s: Float = 0.5
        let faces: [(SIMD3<Float>, [SIMD3<Float>])] = [
            (SIMD3(0,0,1),  [SIMD3(-s,-s,s), SIMD3(s,-s,s), SIMD3(s,s,s), SIMD3(-s,-s,s), SIMD3(s,s,s), SIMD3(-s,s,s)]),
            (SIMD3(0,0,-1), [SIMD3(s,-s,-s), SIMD3(-s,-s,-s), SIMD3(-s,s,-s), SIMD3(s,-s,-s), SIMD3(-s,s,-s), SIMD3(s,s,-s)]),
            (SIMD3(1,0,0),  [SIMD3(s,-s,s), SIMD3(s,-s,-s), SIMD3(s,s,-s), SIMD3(s,-s,s), SIMD3(s,s,-s), SIMD3(s,s,s)]),
            (SIMD3(-1,0,0), [SIMD3(-s,-s,-s), SIMD3(-s,-s,s), SIMD3(-s,s,s), SIMD3(-s,-s,-s), SIMD3(-s,s,s), SIMD3(-s,s,-s)]),
            (SIMD3(0,1,0),  [SIMD3(-s,s,s), SIMD3(s,s,s), SIMD3(s,s,-s), SIMD3(-s,s,s), SIMD3(s,s,-s), SIMD3(-s,s,-s)]),
            (SIMD3(0,-1,0), [SIMD3(-s,-s,-s), SIMD3(s,-s,-s), SIMD3(s,-s,s), SIMD3(-s,-s,-s), SIMD3(s,-s,s), SIMD3(-s,-s,s)])
        ]
        var verts: [V] = []
        for (n, pts) in faces { for p in pts { verts.append(V(p: p, n: n)) } }
        cubeVertexCount = verts.count
        cubeVertexBuffer = device.makeBuffer(bytes: verts, length: verts.count * MemoryLayout<V>.stride, options: .storageModeShared)
    }
    
    private func perspectiveMatrix(fovY: Float, aspect: Float, nearZ: Float, farZ: Float) -> simd_float4x4 {
        let y = 1 / tan(fovY * 0.5)
        let x = y / aspect
        let z = farZ / (nearZ - farZ)
        return simd_float4x4(columns: (
            SIMD4<Float>(x, 0, 0, 0),
            SIMD4<Float>(0, y, 0, 0),
            SIMD4<Float>(0, 0, z, -1),
            SIMD4<Float>(0, 0, z * nearZ, 0)
        ))
    }
    
    private func lookAtMatrix(eye: SIMD3<Float>, target: SIMD3<Float>, up: SIMD3<Float>) -> simd_float4x4 {
        let z = simd_normalize(eye - target)
        let x = simd_normalize(simd_cross(up, z))
        let y = simd_cross(z, x)
        return simd_float4x4(columns: (
            SIMD4<Float>(x.x, y.x, z.x, 0),
            SIMD4<Float>(x.y, y.y, z.y, 0),
            SIMD4<Float>(x.z, y.z, z.z, 0),
            SIMD4<Float>(-simd_dot(x, eye), -simd_dot(y, eye), -simd_dot(z, eye), 1)
        ))
    }
}
