import Foundation
import QuartzCore
import Metal
import Darwin.Mach

final class PerformanceMonitor {
    private var frameTimes: [Double] = Array(repeating: 1.0 / 60.0, count: 30)
    private var frameIndex: Int = 0
    private var lastTimestamp: CFTimeInterval = CACurrentMediaTime()
    
    func tick() -> (dt: Float, fps: Double) {
        let now = CACurrentMediaTime()
        let dt = max(0.0001, min(0.1, now - lastTimestamp))
        lastTimestamp = now
        
        frameTimes[frameIndex] = dt
        frameIndex = (frameIndex + 1) % frameTimes.count
        
        let avgDt = frameTimes.reduce(0, +) / Double(frameTimes.count)
        let fps = avgDt > 0 ? (1.0 / avgDt) : 60.0
        return (Float(dt), fps)
    }
    
    func currentMemoryFootprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size) / 4
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0.0 }
        return Double(info.phys_footprint) / (1024.0 * 1024.0)
    }
}

final class TextureCache {
    private var cache: [String: MTLTexture] = [:]
    private var activeKeys: Set<String> = []
    
    func store(_ texture: MTLTexture, forKey key: String) {
        cache[key] = texture
        activeKeys.insert(key)
    }
    
    func markUnused(key: String) {
        activeKeys.remove(key)
    }
    
    func purgeUnused() {
        cache = cache.filter { activeKeys.contains($0.key) }
    }
}
