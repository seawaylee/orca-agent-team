import Cocoa

// Evaluate every baked frame without opening a window. All geometry must fit the
// transparent canvas, including the antenna, orbit, waving paw and bouncing tail.
@main
enum Verify {
    static func main() throws {
        let dir = URL(fileURLWithPath: CommandLine.arguments[1])
        precondition(Motion.choose(state:"waiting", age:100, idle:100, hello:false) == .calling)
        precondition(Motion.choose(state:"working", age:100, idle:100, hello:true) == .typing)
        precondition(Motion.choose(state:"done", age:1, idle:100, hello:false) == .cheer)
        precondition(Motion.choose(state:"idle", age:1, idle:100, hello:false) == .sleep)
        precondition(Motion.choose(state:"unknown", age:1, idle:100, hello:false) == .quiet)
        let size = Atlas.pixels
        var count = 0, clipped = 0
        precondition(Atlas.models.map(\.fromRight).sorted() == Array(Atlas.models.indices))
        for id in Atlas.models.indices {
            for action in Motion.allCases {
                try autoreleasepool {
                    let atlas = try Atlas(folder:dir, pet:id, motion:action)
                    precondition(atlas.images.count == action.frames)
                    let packed = try NSData(contentsOf:action.path(in:dir,pet:id),options:[])
                    let data = try packed.decompressed(using:.lzfse)
                    let bytes = data.bytes.assumingMemoryBound(to:UInt8.self)
                    var changing = false
                    var cuts = 0
                    for i in 0..<action.frames {
                        let frame = bytes.advanced(by:i*Atlas.stride)
                        func alpha(_ x:Int,_ y:Int) -> UInt8 {frame[(y*size+x)*4+3]}
                        var covered = 0
                        var edge: UInt8 = 0
                        for x in 0..<size {
                            edge = max(edge,alpha(x,0),alpha(x,size-1),alpha(0,x),alpha(size-1,x))
                            for y in 0..<size where alpha(x,y)>180 {covered += 1}
                        }
                        if edge > 110 { cuts += 1 }
                        precondition(covered > size*size/6)
                        // The figure sits above the NSView drawing the task count at (91,15) pt.
                        if Atlas.models[id].name == "DSH" {
                            for y in 16..<44 {
                                for x in 168..<196 {
                                    precondition(alpha(x,y) == 0, "DSH covers badge in \(action) frame \(i)")
                                }
                            }
                        }
                        if memcmp(bytes,frame,Atlas.stride) != 0 {changing=true}
                        count+=1
                    }
                    if cuts>0 {print("clipped",id,action,cuts)}
                    clipped+=cuts
                    precondition(changing || action.frames==1)
                }
            }
        }
        print("Validated \(count) frames, \(clipped) clipped.")
        if clipped != 0 {exit(1)}
    }
}
