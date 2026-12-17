import Cocoa
import Metal

struct Scene {
    var who: UInt32
    var action: UInt32
    var phase: Float
    var samples: UInt32
}

final class Renderer {
    let queue: MTLCommandQueue
    let pipeline: MTLComputePipelineState
    let buffer: MTLBuffer
    let size: Int
    enum Failure: Error { case unavailable, render, image }
    init(path: String, size: Int) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let buffer = device.makeBuffer(length: size*size*4, options: .storageModeShared) else { throw Failure.unavailable }
        let source = try String(contentsOfFile:path, encoding:.utf8)
        let library = try device.makeLibrary(source:source, options:nil)
        guard let fn = library.makeFunction(name:"renderToy") else { throw Failure.unavailable }
        self.queue = queue
        self.pipeline = try device.makeComputePipelineState(function:fn)
        self.buffer = buffer
        self.size = size
    }
    func draw(_ scene: Scene) throws -> Data {
        guard let cmd=queue.makeCommandBuffer(), let enc=cmd.makeComputeCommandEncoder() else { throw Failure.render }
        var uniforms=scene
        enc.setComputePipelineState(pipeline)
        enc.setBuffer(buffer,offset:0,index:0)
        enc.setBytes(&uniforms,length:MemoryLayout<Scene>.stride,index:1)
        enc.dispatchThreads(MTLSize(width:size,height:size,depth:1),threadsPerThreadgroup:MTLSize(width:8,height:8,depth:1))
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        if let error=cmd.error {throw error}
        return Data(bytes: buffer.contents(), count: buffer.length)
    }

    // Called in a separate, short-lived process once per version of the models.
    static func bake(shader: String, into folder: URL) throws {
        let ready = folder.appendingPathComponent("ready")
        if FileManager.default.fileExists(atPath: ready.path),
           Atlas.models.indices.allSatisfy({ pet in
               Motion.allCases.allSatisfy { motion in
                   let url = motion.path(in: folder, pet: pet)
                   return (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 > 0
               }
           }) { return }
        let renderer = try Renderer(path: shader, size: Atlas.pixels)
        for pet in Atlas.models.indices {
            for motion in Motion.allCases {
                try autoreleasepool {
                    let destination = motion.path(in: folder, pet: pet)
                    var strip = Data(capacity: Atlas.stride * motion.frames)
                    for f in 0..<motion.frames {
                        let scene = Scene(who: UInt32(pet), action: motion.rawValue,
                                          phase: Float(f)/Float(motion.frames), samples: 2)
                        strip.append(try renderer.draw(scene))
                    }
                    let encoded = try (strip as NSData).compressed(using: .lzfse)
                    try encoded.write(to: destination, options: .atomic)
                }
            }
        }
        try Data().write(to: ready, options: .atomic)
    }
}
