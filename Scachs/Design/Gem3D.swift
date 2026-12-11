import Metal
import QuartzCore
import SwiftUI
import simd

/// One stone or figure in a scene. The world is the one the stills were rendered in: feet at zero,
/// 3.04 units from the bottom of its square to the top.
struct GemItem {
    var mesh: String
    var mineral: Mineral
    var at = SIMD3<Float>.zero
    var turn: Float = 0
    var tip: Float = 0
    var scale: Float = 1
    /// How much of it has its colour, from the foot up.
    var fill: Float = 1
    var charge: Float = 0
    var fade: Float = 1
    /// For a mesh in pieces: how each has moved (and shrunk) and turned.
    var shards: (move: [SIMD4<Float>], turn: [SIMD4<Float>])?
    /// For a gem beyond the twelve minerals, what it is made of instead.
    var matter: GemMatter?
}

struct GemScene {
    var items: [GemItem]
    /// Where the 3.04-unit square sits in the view, in points; the whole view if nil.
    var square: CGRect?
    var flash: Float = 0
    var flashAt: CGPoint?
    var light: Float = 1
}

extension Subject {
    var mesh: String {
        if case .figure(let f) = self { f.piece.artCode } else { "x" }
    }
    var matter: GemMatter? {
        switch self {
        case .figure(let f): f.wonder?.matter
        case .rough: nil
        case .raw(let w): w.matter
        }
    }
    /// The height of the fill line, in the mesh's own units.
    func line(_ forged: Double) -> Float {
        let (foot, head): (Double, Double) = switch self {
        case .figure(let f): (0, [1.66, 2.0, 2.22, 1.72, 2.38, 2.74][Int(f.piece.rawValue)])
        case .rough, .raw: (-0.05, 1.9)
        }
        return Float(foot + (head - foot) * forged)
    }
}

private extension Mineral {
    var matter: GemMatter {
        let (absorb, glow, ior, kind): (SIMD4<Float>, SIMD4<Float>, Float, Float) = switch self {
        case .aquamarine: ([0.22, 0.82, 0.95, 0.95], [0.10, 0.65, 0.90, 0.16], 1.62, 0)
        case .amethyst: ([0.55, 0.18, 0.92, 1.15], [0.45, 0.10, 0.85, 0.18], 1.62, 0)
        case .sapphire: ([0.07, 0.26, 0.95, 1.25], [0.03, 0.18, 0.90, 0.20], 1.76, 0)
        case .emerald: ([0.05, 0.80, 0.38, 1.15], [0.02, 0.70, 0.30, 0.16], 1.62, 0)
        case .ruby: ([0.95, 0.04, 0.17, 1.20], [0.90, 0.02, 0.12, 0.18], 1.76, 0)
        case .topaz: ([1.00, 0.62, 0.10, 0.95], [1.00, 0.45, 0.05, 0.14], 1.72, 0)
        case .rose: ([1.00, 0.52, 0.66, 0.75], [0.95, 0.35, 0.55, 0.14], 1.55, 0)
        case .citrine: ([1.00, 0.86, 0.12, 0.90], [1.00, 0.72, 0.02, 0.14], 1.55, 0)
        case .jade: ([0.20, 0.62, 0.38, 1.0], [0.18, 0.75, 0.42, 0.10], 1.60, 1)
        case .lapis: ([0.05, 0.09, 0.55, 1.0], [0.15, 0.25, 0.95, 0.08], 1.60, 2)
        case .opal: ([0.92, 0.94, 1.00, 0.20], [0.60, 0.75, 1.00, 0.10], 1.45, 3)
        case .obsidian: ([0.10, 0.07, 0.22, 2.4], [0.30, 0.18, 0.70, 0.08], 1.75, 4)
        }
        return GemMatter(absorb: absorb, glow: glow, ior: ior, kind: kind)
    }
}

struct GemMesh {
    let buffer: MTLBuffer
    let count: Int
    /// The middle of each piece, for a mesh that comes apart.
    let centres: [SIMD3<Float>]
}

/// Pipelines and meshes, made once.
@MainActor final class GemGPU {
    static let shared = GemGPU()
    let device: MTLDevice, queue: MTLCommandQueue
    private let library: MTLLibrary
    let far, near: MTLRenderPipelineState
    let deeper, closer: MTLDepthStencilState
    private var grades: [MTLPixelFormat: MTLRenderPipelineState] = [:]
    private var meshes: [String: GemMesh] = [:]

    private init() {
        device = BoardGPU.shared.device
        queue = BoardGPU.shared.queue
        library = BoardGPU.shared.library
        func pipeline(_ fragment: String, samples: Int) -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = BoardGPU.shared.library.makeFunction(name: "gemVertex")
            d.fragmentFunction = BoardGPU.shared.library.makeFunction(name: fragment)
            d.colorAttachments[0].pixelFormat = .rgba16Float
            d.depthAttachmentPixelFormat = .depth32Float
            d.rasterSampleCount = samples
            return try! BoardGPU.shared.device.makeRenderPipelineState(descriptor: d)
        }
        far = pipeline("gemFar", samples: 1)
        near = pipeline("gemNear", samples: 4)
        func depth(_ compare: MTLCompareFunction) -> MTLDepthStencilState {
            let d = MTLDepthStencilDescriptor()
            d.depthCompareFunction = compare
            d.isDepthWriteEnabled = true
            return BoardGPU.shared.device.makeDepthStencilState(descriptor: d)!
        }
        deeper = depth(.greater)
        closer = depth(.less)
    }

    func grade(_ format: MTLPixelFormat) -> MTLRenderPipelineState {
        if let p = grades[format] { return p }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "gemQuad")
        d.fragmentFunction = library.makeFunction(name: "gemGrade")
        d.colorAttachments[0].pixelFormat = format
        let p = try! device.makeRenderPipelineState(descriptor: d)
        grades[format] = p
        return p
    }

    func mesh(_ name: String) -> GemMesh? {
        if let m = meshes[name] { return m }
        guard let url = Bundle.main.url(forResource: name, withExtension: "mesh"), let data = try? Data(contentsOf: url) else { return nil }
        let (count, shards) = data.withUnsafeBytes { (Int($0.loadUnaligned(as: UInt32.self)), Int($0.loadUnaligned(fromByteOffset: 4, as: UInt32.self))) }
        let start = 8 + shards * 12
        guard count > 0, data.count == start + count * 32 else { return nil }
        let centres = data.withUnsafeBytes { raw in
            (0..<shards).map { i in
                SIMD3<Float>((0..<3).map { raw.loadUnaligned(fromByteOffset: 8 + (i * 3 + $0) * 4, as: Float.self) })
            }
        }
        let buffer = data.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress! + start, length: count * 32)! }
        let m = GemMesh(buffer: buffer, count: count, centres: centres)
        meshes[name] = m
        return m
    }
}

private struct GemUniforms {
    var viewProj: float4x4, model: float4x4
    var cam, absorb, glow, look, extra, second: SIMD4<Float>
}

private struct GemGrade { var tint, flash, screen: SIMD4<Float> }

final class GemMetalView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    private var metal: CAMetalLayer { layer as! CAMetalLayer }
    private var link: CADisplayLink?
    var scene: ((CFTimeInterval) -> GemScene)?
    /// Still, it draws once for each change.
    var running = true
    /// Only a ceremony is worth 120 frames; a stone at rest is not.
    var fast = false {
        didSet { if fast != oldValue { pace() } }
    }
    private let hdr = UIScreen.main.potentialEDRHeadroom > 1.2
    private let painter = GemPainter()

    override init(frame: CGRect) {
        super.init(frame: frame)
        metal.device = GemGPU.shared.device
        metal.isOpaque = false
        metal.framebufferOnly = true
        if hdr {
            metal.pixelFormat = .rgba16Float
            metal.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
            metal.wantsExtendedDynamicRangeContent = true
        } else {
            metal.pixelFormat = .bgra8Unorm
        }
        // Two pixels a point is all a moving stone shows, and under half the work of three.
        contentScaleFactor = min(2, UIScreen.main.scale)
        isUserInteractionEnabled = false
        isOpaque = false
    }
    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            TiltSource.shared.start()
            let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
            l.add(to: .main, forMode: .common)
            link = l
            pace()
        } else if link != nil {
            TiltSource.shared.stop()
            link?.invalidate(); link = nil
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        metal.drawableSize = CGSize(width: bounds.width * contentScaleFactor, height: bounds.height * contentScaleFactor)
        wake()
    }

    func wake() { link?.isPaused = false }

    private func pace() {
        link?.preferredFrameRateRange = fast ? CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120) : CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
    }

    @objc private func tick(_ l: CADisplayLink) {
        _ = TiltSource.shared.step()
        draw(at: l.targetTimestamp)
        if !running { l.isPaused = true }
    }

    private func draw(at time: CFTimeInterval) {
        let w = Int(metal.drawableSize.width), h = Int(metal.drawableSize.height)
        guard w > 0, h > 0, let scene = scene?(time), let drawable = metal.nextDrawable(), let commands = GemGPU.shared.queue.makeCommandBuffer() else { return }
        let headroom = hdr ? Float(max(1.01, min(window?.screen.currentEDRHeadroom ?? 1, 3))) - 1 : 0
        painter.paint(scene, width: w, height: h, bounds: bounds.size, into: drawable.texture, format: metal.pixelFormat, headroom: headroom, commands: commands)
        commands.present(drawable)
        commands.commit()
    }
}

/// The three passes that make a stone, into whatever texture is asked: a view's, or a still's.
@MainActor final class GemPainter {
    private var targets: (width: Int, height: Int, far: MTLTexture, farDepth: MTLTexture, many: MTLTexture, manyDepth: MTLTexture, colour: MTLTexture)?

    private func allocate(_ w: Int, _ h: Int) {
        if targets?.width == w, targets?.height == h { return }
        let device = GemGPU.shared.device
        func texture(_ format: MTLPixelFormat, samples: Int = 1, mips: Bool = false, kept: Bool) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: mips)
            // What is never read back lives only in the tile, where a shader cannot be promised it.
            d.usage = kept ? [.renderTarget, .shaderRead] : .renderTarget
            if samples > 1 { d.textureType = .type2DMultisample; d.sampleCount = samples }
            #if targetEnvironment(simulator)
            d.storageMode = .private
            #else
            d.storageMode = kept ? .private : .memoryless
            #endif
            return device.makeTexture(descriptor: d)!
        }
        targets = (w, h,
                   texture(.rgba16Float, kept: true), texture(.depth32Float, kept: false),
                   texture(.rgba16Float, samples: 4, kept: false), texture(.depth32Float, samples: 4, kept: false),
                   texture(.rgba16Float, mips: true, kept: true))
    }

    func paint(_ scene: GemScene, width w: Int, height h: Int, bounds: CGSize, into output: MTLTexture, format: MTLPixelFormat,
               headroom: Float, commands: MTLCommandBuffer) {
        allocate(w, h)
        guard let t = targets else { return }
        let gpu = GemGPU.shared

        let square = scene.square ?? CGRect(x: (bounds.width - bounds.height) / 2, y: 0, width: bounds.height, height: bounds.height)
        let distance: Float = 11.4, target = SIMD3<Float>(0, 1.36, 0), elevation: Float = 12 * .pi / 180
        let eye = target + SIMD3<Float>(0, sin(elevation), cos(elevation)) * distance
        // The camera of the stills, then moved and scaled so its square lands where it is asked to.
        let place = float4x4(columns: (
            [Float(square.width / bounds.width), 0, 0, 0],
            [0, Float(square.height / bounds.height), 0, 0],
            [0, 0, 1, 0],
            [Float(2 * square.midX / bounds.width - 1), Float(1 - 2 * square.midY / bounds.height), 0, 1]))
        let viewProj = place * Self.lens(distance: distance) * Self.look(from: eye, at: target)

        func encode(_ pass: MTLRenderPassDescriptor, _ pipeline: MTLRenderPipelineState, _ depth: MTLDepthStencilState, cull: MTLCullMode, far: MTLTexture?) {
            guard let enc = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
            enc.setRenderPipelineState(pipeline)
            enc.setDepthStencilState(depth)
            enc.setFrontFacing(.counterClockwise)
            enc.setCullMode(cull)
            if let far { enc.setFragmentTexture(far, index: 0) }
            for item in scene.items where item.fade > 0 {
                guard let mesh = gpu.mesh(item.mesh) else { continue }
                var shards = [SIMD4<Float>](repeating: .zero, count: 78)
                if let broken = item.shards {
                    for i in 0..<min(26, mesh.centres.count) {
                        shards[i] = SIMD4(mesh.centres[i], 0)
                        shards[26 + i] = broken.move[i]
                        shards[52 + i] = broken.turn[i]
                    }
                }
                let matter = item.matter ?? item.mineral.matter
                var u = GemUniforms(
                    viewProj: viewProj, model: Self.model(item), cam: SIMD4(eye, 0), absorb: matter.absorb, glow: matter.glow,
                    look: [matter.ior, matter.kind, item.charge, item.fade],
                    extra: [item.fill, Self.line(item), scene.light, item.shards == nil ? 0 : 1], second: matter.second)
                enc.setVertexBuffer(mesh.buffer, offset: 0, index: 0)
                enc.setVertexBytes(&u, length: MemoryLayout<GemUniforms>.stride, index: 1)
                enc.setVertexBytes(&shards, length: MemoryLayout<SIMD4<Float>>.stride * 78, index: 2)
                enc.setFragmentBytes(&u, length: MemoryLayout<GemUniforms>.stride, index: 1)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: mesh.count)
            }
            enc.endEncoding()
        }

        let back = MTLRenderPassDescriptor()
        back.colorAttachments[0].texture = t.far
        back.colorAttachments[0].loadAction = .clear
        back.colorAttachments[0].storeAction = .store
        back.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        back.depthAttachment.texture = t.farDepth
        back.depthAttachment.loadAction = .clear
        back.depthAttachment.clearDepth = 0
        back.depthAttachment.storeAction = .dontCare
        encode(back, gpu.far, gpu.deeper, cull: .front, far: nil)

        let front = MTLRenderPassDescriptor()
        front.colorAttachments[0].texture = t.many
        front.colorAttachments[0].resolveTexture = t.colour
        front.colorAttachments[0].loadAction = .clear
        front.colorAttachments[0].storeAction = .multisampleResolve
        front.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        front.depthAttachment.texture = t.manyDepth
        front.depthAttachment.loadAction = .clear
        front.depthAttachment.clearDepth = 1
        front.depthAttachment.storeAction = .dontCare
        encode(front, gpu.near, gpu.closer, cull: .none, far: t.far)

        if let blit = commands.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: t.colour)
            blit.endEncoding()
        }

        let out = MTLRenderPassDescriptor()
        out.colorAttachments[0].texture = output
        out.colorAttachments[0].loadAction = .dontCare
        out.colorAttachments[0].storeAction = .store
        if let enc = commands.makeRenderCommandEncoder(descriptor: out) {
            let flashAt = scene.flashAt ?? CGPoint(x: square.midX, y: square.midY)
            var grade = GemGrade(
                tint: scene.items.first.map { ($0.matter ?? $0.mineral.matter).glow } ?? [1, 1, 1, 1],
                flash: [scene.flash, Float(flashAt.x / bounds.width), Float(flashAt.y / bounds.height), Float(bounds.width / bounds.height)],
                screen: [headroom, 1, 0, 0])
            enc.setRenderPipelineState(gpu.grade(format))
            enc.setFragmentBytes(&grade, length: MemoryLayout<GemGrade>.stride, index: 0)
            enc.setFragmentTexture(t.colour, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }
    }

    private static func line(_ item: GemItem) -> Float {
        let subject: Subject = PieceKind.allCases.first { $0.artCode == item.mesh }.map { .figure(Figure(piece: $0, mineral: item.mineral)) } ?? .rough(item.mineral)
        return subject.line(Double(item.fill))
    }

    /// Turned and tipped about its own middle, with its feet where `at` says.
    private static func model(_ item: GemItem) -> float4x4 {
        let middle: Float = 1.1, s = item.scale
        let (c, n) = (cos(item.turn), sin(item.turn)), (ct, nt) = (cos(item.tip), sin(item.tip))
        let down = float4x4(columns: ([1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, -middle, 0, 1]))
        let around = float4x4(columns: ([c, 0, -n, 0], [0, 1, 0, 0], [n, 0, c, 0], [0, 0, 0, 1]))
        let over = float4x4(columns: ([1, 0, 0, 0], [0, ct, nt, 0], [0, -nt, ct, 0], [0, 0, 0, 1]))
        let up = float4x4(columns: ([s, 0, 0, 0], [0, s, 0, 0], [0, 0, s, 0], [item.at.x, item.at.y + middle * s, item.at.z, 1]))
        return up * over * around * down
    }

    private static func lens(distance: Float) -> float4x4 {
        let f = distance / 1.52, near: Float = 1, far: Float = 60
        return float4x4(columns: ([f, 0, 0, 0], [0, f, 0, 0], [0, 0, far / (near - far), -1], [0, 0, near * far / (near - far), 0]))
    }

    private static func look(from eye: SIMD3<Float>, at target: SIMD3<Float>) -> float4x4 {
        let z = normalize(eye - target), x = normalize(cross([0, 1, 0], z)), y = cross(z, x)
        return float4x4(columns: ([x.x, y.x, z.x, 0], [x.y, y.y, z.y, 0], [x.z, y.z, z.z, 0], [-dot(x, eye), -dot(y, eye), -dot(z, eye), 1]))
    }
    /// A still of a scene, for gems that have no picture in the bundle.
    static func picture(_ scene: GemScene, side: Int = 384) -> UIImage? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: false)
        d.usage = .renderTarget
        d.storageMode = .shared
        guard let texture = GemGPU.shared.device.makeTexture(descriptor: d), let commands = GemGPU.shared.queue.makeCommandBuffer() else { return nil }
        GemPainter().paint(scene, width: side, height: side, bounds: CGSize(width: side, height: side), into: texture, format: .bgra8Unorm, headroom: 0, commands: commands)
        commands.commit()
        commands.waitUntilCompleted()
        // Refused in the background: better nothing than a blank picture kept for good.
        guard commands.status == .completed else { return nil }
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        texture.getBytes(&bytes, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: info),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: image)
    }
}

/// Stones drawn live at the screen's own pace. `scene` is asked again for every frame.
struct GemCanvas: UIViewRepresentable {
    var running = true
    var fast = false
    let scene: (CFTimeInterval) -> GemScene

    func makeUIView(context: Context) -> GemMetalView { let v = GemMetalView(); update(v); return v }
    func updateUIView(_ v: GemMetalView, context: Context) { update(v) }
    private func update(_ v: GemMetalView) {
        v.scene = scene
        v.running = running
        v.fast = fast
        v.wake()
    }
}

/// A turn given by a finger, which carries on and slows by itself.
@MainActor final class Spin {
    private(set) var angle = 0.0
    private var speed = 0.0
    private var last: CFTimeInterval = 0
    private var dragged: CGFloat = 0
    private var held = false
    private var notch = 0

    func drag(_ x: CGFloat) {
        held = true
        angle += Double(x - dragged) * 0.012
        dragged = x
        click()
    }
    /// The system took the touch: no throw, and the next drag starts from nothing.
    func cancel() {
        if held { release(0) }
    }
    func release(_ velocity: CGFloat) {
        held = false
        dragged = 0
        speed = Double(velocity) * 0.012
    }
    func step(_ now: CFTimeInterval) -> Double {
        let dt = min(0.05, max(0, now - last))
        last = now
        if !held, abs(speed) > 0.02 {
            angle += speed * dt
            speed *= exp(-2.2 * dt)
            click()
        }
        return angle
    }
    /// A detent every sixth of a turn.
    private func click() {
        let at = Int((angle / (.pi / 3)).rounded(.down))
        if at != notch { notch = at; Haptics.step() }
    }
}
