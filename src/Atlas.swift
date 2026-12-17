import Cocoa

// Order also used by the Metal kernel. Store only one active animation per character in RAM.
enum Motion: UInt32, CaseIterable {
    case idle, typing, calling, cheer, sleep, hello, quiet

    var frames: Int {
        switch self {
        case .idle, .typing: return 48
        case .calling: return 36
        case .cheer, .hello: return 24
        case .sleep: return 32
        case .quiet: return 1
        }
    }

    var fps: Double {
        switch self {
        case .typing, .cheer, .hello: return 20
        case .calling: return 15
        case .idle: return 12
        case .sleep, .quiet: return 8
        }
    }

    func path(in folder: URL, pet: Int) -> URL {
        folder.appendingPathComponent("\(pet)-\(rawValue).lzfse")
    }

    static func choose(state: String, age: TimeInterval, idle: TimeInterval, hello: Bool) -> Self {
        switch state {
        case "working": return .typing
        case "waiting", "blocked": return .calling
        case "done" where age >= 0 && age < 6: return .cheer
        case "done": return age > 70 ? .sleep : .idle
        case "idle": return hello ? .hello : (idle > 60 ? .sleep : .idle)
        default: return .quiet
        }
    }
}

struct Atlas {
    // The array index is the persisted provider slot in sessions.ts and the Metal model ID.
    // Keep the existing pets in place by adding the whale to the left of the row.
    static let models: [(name: String, phase: Int, fromRight: Int)] = [
        ("Codex", 0, 3), ("Antigravity", 9, 2), ("ZCode", 19, 1),
        ("Claude Code", 28, 0), ("DSH", 38, 4)
    ]
    static let pixels = 208
    static let stride = pixels * pixels * 4
    let motion: Motion
    let images: [CGImage]

    enum Failure: Error { case invalidSheet }

    init(folder: URL, pet: Int, motion: Motion) throws {
        let compressed = try NSData(contentsOf: motion.path(in: folder, pet: pet), options: .mappedIfSafe)
        let rgba = try compressed.decompressed(using: .lzfse)
        let size = Self.pixels
        guard rgba.length == Self.stride * motion.frames,
              let provider = CGDataProvider(data: rgba as CFData),
              let sheet = CGImage(width: size, height: size * motion.frames,
                                  bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size*4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw Failure.invalidSheet }
        self.motion = motion
        images = try (0..<motion.frames).map { frame in
            guard let image = sheet.cropping(to: CGRect(x: 0, y: frame*size, width: size, height: size)) else {
                throw Failure.invalidSheet
            }
            return image
        }
    }
}
