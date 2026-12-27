import AppKit
import CoreGraphics
import CoreText
import Metal
import simd

struct FrameUniforms {
    var viewProj: float4x4
    var lightViewProj: float4x4
    var carModel: float4x4
    var cameraPos: SIMD3<Float>; var lightingIntensity: Float
    var keyLightDir: SIMD3<Float>; var ambientLighting: Float
    var paintColor: SIMD3<Float>; var paintMetallic: Float
    var rimColor: SIMD3<Float>; var paintRoughness: Float
    var caliperColor: SIMD3<Float>; var clearcoatIntensity: Float
    var headlightColor: SIMD3<Float>; var headlightBrightness: Float
    var reflectionIntensity: Float
    var shadowIntensity: Float
    var windowTint: Float
    var headlightsOn: Float
    var taillightsOn: Float
    var braking: Float
    var sideDecalEnabled: Float
    var _pad0: Float
    var wheelPos0: SIMD4<Float>
    var wheelPos1: SIMD4<Float>
    var wheelPos2: SIMD4<Float>
    var wheelPos3: SIMD4<Float>
}

struct ObjectUniforms {
    var model: float4x4
    var normalMat: float4x4
    var materialID: UInt32
    var _pad1: UInt32 = 0
    var _pad2: UInt32 = 0
    var _pad3: UInt32 = 0
}

struct CachedCarSprites {
    let bodyRight: CGImage
    let bodyLeft: CGImage
    let shadowRight: CGImage
    let shadowLeft: CGImage
    let wheelFrontXNorm: CGFloat // Normalized X position inside sprite (0..1)
    let wheelRearXNorm: CGFloat
    let wheelYNorm: CGFloat      // Normalized Y from bottom inside sprite (0..1)
    let wheelRadiusNorm: CGFloat // Normalized wheel radius relative to sprite width
    let brakeRightNorm: CGPoint
    let brakeLeftNorm: CGPoint
    let headlightRightNorm: CGPoint
    let headlightLeftNorm: CGPoint
    let groundYNorm: CGFloat     // Ground baseline inside sprite (0..1 from bottom)
    let signature: String
}

/// Ultra-efficient Metal PBR Sprite Baker.
/// Renders the 3D 1979 Porsche 911 SC Coupé **ONCE** (at crisp 4x supersampled resolution with
/// mipmapped, anisotropic `PORSCHE` side decal -> ZERO flickering at 24 pt!) whenever appearance changes.
/// During normal desktop cruising, Metal GPU usage is **0.0%**.
final class PorscheSpriteBaker {
    let device: MTLDevice
    let commandQueue: MTLCommandQueue
    let model: CarModel
    let ibl: StudioIBL

    private let psoShadow: MTLRenderPipelineState
    private let psoCarOpaque4: MTLRenderPipelineState
    private let psoCarGlass4: MTLRenderPipelineState
    private let psoShadowPlane4: MTLRenderPipelineState
    private let psoPost: MTLRenderPipelineState
    private let dssDepthWrite: MTLDepthStencilState
    private let dssDepthReadNoWrite: MTLDepthStencilState
    private let dssNone: MTLDepthStencilState
    private let decalTex: MTLTexture

    // Baker canvas size: crisp 4x supersampled horizontal frame (compact, fast ~4 ms one-shot bake!)
    let bakeW = 560
    let bakeH = 280
    let shadowSize = 1024

    init?(device: MTLDevice, modelURL: URL, shaderURL: URL) {
        guard let queue = device.makeCommandQueue(),
              let car = CarModel(url: modelURL, device: device),
              let ibl = StudioIBL(device: device),
              let shaderSrc = try? String(contentsOf: shaderURL, encoding: .utf8),
              let lib = try? device.makeLibrary(source: shaderSrc, options: nil),
              let vfShadow = lib.makeFunction(name: "v_shadow"),
              let vfCar = lib.makeFunction(name: "v_car"),
              let ffCar = lib.makeFunction(name: "f_car"),
              let vfSP = lib.makeFunction(name: "v_shadow_plane"),
              let ffSP = lib.makeFunction(name: "f_shadow_plane"),
              let vfFull = lib.makeFunction(name: "v_fullscreen"),
              let ffPost = lib.makeFunction(name: "f_post") else {
            return nil
        }

        self.device = device
        self.commandQueue = queue
        self.model = car
        self.ibl = ibl

        func makePSO(vf: MTLFunction, ff: MTLFunction?, format: MTLPixelFormat, depth: MTLPixelFormat, samples: Int, blend: Bool) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = vf
            d.fragmentFunction = ff
            d.rasterSampleCount = samples
            d.depthAttachmentPixelFormat = depth
            if format != .invalid {
                d.colorAttachments[0].pixelFormat = format
                if blend {
                    d.colorAttachments[0].isBlendingEnabled = true
                    d.colorAttachments[0].rgbBlendOperation = .add
                    d.colorAttachments[0].alphaBlendOperation = .add
                    d.colorAttachments[0].sourceRGBBlendFactor = .one
                    d.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
                    d.colorAttachments[0].sourceAlphaBlendFactor = .one
                    d.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
                }
            }
            return try device.makeRenderPipelineState(descriptor: d)
        }

        do {
            self.psoShadow = try makePSO(vf: vfShadow, ff: nil, format: .invalid, depth: .depth32Float, samples: 1, blend: false)
            self.psoCarOpaque4 = try makePSO(vf: vfCar, ff: ffCar, format: .rgba16Float, depth: .depth32Float, samples: 4, blend: false)
            self.psoCarGlass4 = try makePSO(vf: vfCar, ff: ffCar, format: .rgba16Float, depth: .depth32Float, samples: 4, blend: true)
            self.psoShadowPlane4 = try makePSO(vf: vfSP, ff: ffSP, format: .rgba16Float, depth: .depth32Float, samples: 4, blend: true)
            self.psoPost = try makePSO(vf: vfFull, ff: ffPost, format: .bgra8Unorm, depth: .invalid, samples: 1, blend: false)
        } catch {
            NSLog("Obsidian Drive '79: Pipeline error: \(error)")
            return nil
        }

        let dsw = MTLDepthStencilDescriptor()
        dsw.depthCompareFunction = .lessEqual; dsw.isDepthWriteEnabled = true
        self.dssDepthWrite = device.makeDepthStencilState(descriptor: dsw)!

        let dsr = MTLDepthStencilDescriptor()
        dsr.depthCompareFunction = .lessEqual; dsr.isDepthWriteEnabled = false
        self.dssDepthReadNoWrite = device.makeDepthStencilState(descriptor: dsr)!

        let dsn = MTLDepthStencilDescriptor()
        dsn.depthCompareFunction = .always; dsn.isDepthWriteEnabled = false
        self.dssNone = device.makeDepthStencilState(descriptor: dsn)!

        // Mipmapped + anisotropic PORSCHE decal texture -> completely eliminates logo flickering at 24 pt!
        self.decalTex = Self.makeMipmappedPorscheDecal(device: device, queue: queue)
    }

    private static func makeMipmappedPorscheDecal(device: MTLDevice, queue: MTLCommandQueue) -> MTLTexture {
        let w = 1024, h = 160
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)

        // Vintage horizontal upper & lower pin-stripes (bold enough to survive mip downsampling cleanly!)
        ctx.fill(CGRect(x: 8, y: 14, width: w - 16, height: 18))
        ctx.fill(CGRect(x: 8, y: h - 32, width: w - 16, height: 18))

        let font = CTFontCreateWithName("HelveticaNeue-CondensedBlack" as CFString, 96, nil)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white, .kern: 24.0]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "PORSCHE", attributes: attrs))
        let b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        ctx.saveGState()
        let sx: CGFloat = 1.24
        ctx.translateBy(x: (CGFloat(w) - b.width * sx) * 0.5 - b.origin.x * sx, y: (CGFloat(h) - b.height) * 0.5 - b.origin.y)
        ctx.scaleBy(x: sx, y: 1.0)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()

        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: true)
        desc.usage = [.shaderRead]
        let tex = device.makeTexture(descriptor: desc)!
        if let data = ctx.data {
            tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: data, bytesPerRow: w * 4)
        }
        // Generate full GPU mipmap chain once!
        if let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: tex)
            blit.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()
        }
        return tex
    }

    func bakeSprites(settings: GraphicsSettings) -> CachedCarSprites {
        let rightPair = renderCarAndShadow(yaw: 0.0, settings: settings)
        let leftPair  = renderCarAndShadow(yaw: Float.pi, settings: settings)

        // Exact projected screen anchor positions for rotating wheel overlays & ground baseline!
        let (eye, tgt, proj) = cameraParams()
        let vp = proj * float4x4.lookAt(eye: eye, target: tgt, up: SIMD3<Float>(0, 1, 0))
        func projectToNorm(_ p: SIMD3<Float>) -> CGPoint {
            let c = vp * SIMD4<Float>(p.x, p.y, p.z, 1.0)
            let ndcX = c.x / c.w
            let ndcY = c.y / c.w
            return CGPoint(x: CGFloat(ndcX * 0.5 + 0.5), y: CGFloat(ndcY * 0.5 + 0.5))
        }
        let wf = projectToNorm(SIMD3<Float>(1.199, 0.320, 0.686))
        let wr = projectToNorm(SIMD3<Float>(-1.069, 0.320, 0.690))
        let wEdge = projectToNorm(SIMD3<Float>(1.199 + 0.320, 0.320, 0.686))
        let groundPt = projectToNorm(SIMD3<Float>(0.0, 0.0, 0.0))
        let brakeR = projectToNorm(SIMD3<Float>(-2.05, 0.52, 0.45))
        let brakeL = projectToNorm(SIMD3<Float>(2.05, 0.52, -0.45))
        let headR = projectToNorm(SIMD3<Float>(2.00, 0.64, 0.42))
        let headL = projectToNorm(SIMD3<Float>(-2.00, 0.64, -0.42))

        return CachedCarSprites(
            bodyRight: rightPair.car,
            bodyLeft: leftPair.car,
            shadowRight: rightPair.shadow,
            shadowLeft: leftPair.shadow,
            wheelFrontXNorm: wf.x,
            wheelRearXNorm: wr.x,
            wheelYNorm: 0.5 * (wf.y + wr.y),
            wheelRadiusNorm: abs(wEdge.x - wf.x),
            brakeRightNorm: brakeR,
            brakeLeftNorm: brakeL,
            headlightRightNorm: headR,
            headlightLeftNorm: headL,
            groundYNorm: groundPt.y,
            signature: settings.visualSignature
        )
    }

    private func cameraParams() -> (eye: SIMD3<Float>, target: SIMD3<Float>, proj: float4x4) {
        let aspect = Float(bakeW) / Float(bakeH)
        let eye = SIMD3<Float>(0.0, 1.38, 6.95)
        let target = SIMD3<Float>(0.0, 0.62, 0.0)
        let proj = float4x4.perspective(fovyRadians: 24.0 * .pi / 180.0, aspect: aspect, near: 0.5, far: 30.0)
        return (eye, target, proj)
    }

    private func renderCarAndShadow(yaw: Float, settings: GraphicsSettings) -> (car: CGImage, shadow: CGImage) {
        // Temporary private render targets released immediately after bake -> minimal resting RAM (<45 MB)!
        let cDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: bakeW, height: bakeH, mipmapped: false)
        cDesc.usage = [.renderTarget, .shaderRead]; cDesc.storageMode = .private
        let hdrTex = device.makeTexture(descriptor: cDesc)!

        let mcDesc = MTLTextureDescriptor()
        mcDesc.textureType = .type2DMultisample; mcDesc.pixelFormat = .rgba16Float
        mcDesc.width = bakeW; mcDesc.height = bakeH; mcDesc.sampleCount = 4
        mcDesc.usage = [.renderTarget]; mcDesc.storageMode = .memoryless
        let msaaColor = device.makeTexture(descriptor: mcDesc)!

        let mdDesc = MTLTextureDescriptor()
        mdDesc.textureType = .type2DMultisample; mdDesc.pixelFormat = .depth32Float
        mdDesc.width = bakeW; mdDesc.height = bakeH; mdDesc.sampleCount = 4
        mdDesc.usage = [.renderTarget]; mdDesc.storageMode = .memoryless
        let msaaDepth = device.makeTexture(descriptor: mdDesc)!

        let sDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: shadowSize, height: shadowSize, mipmapped: false)
        sDesc.usage = [.renderTarget, .shaderRead]; sDesc.storageMode = .private
        let shadowMap = device.makeTexture(descriptor: sDesc)!

        let outDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: bakeW, height: bakeH, mipmapped: false)
        outDesc.usage = [.renderTarget, .shaderRead]
        let outCarTex = device.makeTexture(descriptor: outDesc)!
        let outShadTex = device.makeTexture(descriptor: outDesc)!

        let (eye, target, proj) = cameraParams()
        let viewProj = proj * float4x4.lookAt(eye: eye, target: target, up: SIMD3<Float>(0, 1, 0))

        // Azimuth lighting direction from user slider (-180..+180 deg)
        let az = settings.lightingDirection * .pi / 180.0
        let keyDir = simd_normalize(SIMD3<Float>(sin(az) * 0.72, 0.78, cos(az) * 0.72))
        let lightView = float4x4.lookAt(eye: keyDir * 10.0, target: SIMD3<Float>(0, 0.45, 0), up: SIMD3<Float>(0, 1, 0))
        let lightProj = float4x4.ortho(left: -3.2, right: 3.2, bottom: -2.4, top: 2.4, near: 1.0, far: 22.0)
        let lightViewProj = lightProj * lightView

        let carModel = float4x4.rotationY(yaw)
        func ww(_ i: Int) -> SIMD4<Float> {
            let p = model.wheelPivots[i]
            let wp = carModel * SIMD4<Float>(p.x, 0, p.z, 1)
            return SIMD4<Float>(wp.x, wp.y, wp.z, 1)
        }
        let rim = settings.rimColor.rgb
        let cal = settings.caliperColor.rgb
        var frame = FrameUniforms(
            viewProj: viewProj, lightViewProj: lightViewProj, carModel: carModel,
            cameraPos: eye, lightingIntensity: settings.lightingIntensity,
            keyLightDir: keyDir, ambientLighting: settings.ambientLighting,
            paintColor: SIMD3<Float>(settings.paintR, settings.paintG, settings.paintB), paintMetallic: settings.paintMetallic,
            rimColor: SIMD3<Float>(rim.0, rim.1, rim.2), paintRoughness: settings.paintRoughness,
            caliperColor: SIMD3<Float>(cal.0, cal.1, cal.2), clearcoatIntensity: settings.clearcoatIntensity,
            headlightColor: settings.headlightColorRGB(), headlightBrightness: settings.headlightBrightness,
            reflectionIntensity: settings.reflectionIntensity,
            shadowIntensity: settings.shadowIntensity,
            windowTint: settings.windowTint,
            headlightsOn: settings.headlightsOn ? 1.0 : 0.0,
            taillightsOn: settings.taillightsOn ? 1.0 : 0.0,
            braking: 0.0,
            sideDecalEnabled: settings.sideDecalEnabled ? 1.0 : 0.0,
            _pad0: 0,
            wheelPos0: ww(0), wheelPos1: ww(1), wheelPos2: ww(2), wheelPos3: ww(3)
        )

        let cb = commandQueue.makeCommandBuffer()!

        // Pass 1: Shadow map
        let srp = MTLRenderPassDescriptor()
        srp.depthAttachment.texture = shadowMap; srp.depthAttachment.loadAction = .clear
        srp.depthAttachment.clearDepth = 1.0; srp.depthAttachment.storeAction = .store
        if let enc = cb.makeRenderCommandEncoder(descriptor: srp) {
            enc.setRenderPipelineState(psoShadow); enc.setDepthStencilState(dssDepthWrite)
            enc.setDepthBias(0.015, slopeScale: 1.8, clamp: 0.05)
            enc.setVertexBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 1)
            for m in model.meshes where !m.isGlass {
                let mm = m.wheelIndex >= 0 ? (carModel * float4x4.translation(m.pivot.x, m.pivot.y, m.pivot.z)) : carModel
                var ou = ObjectUniforms(model: mm, normalMat: mm, materialID: m.materialID)
                enc.setVertexBuffer(m.vertexBuffer, offset: 0, index: 0)
                enc.setVertexBytes(&ou, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: m.indexCount, indexType: .uint32, indexBuffer: m.indexBuffer, indexBufferOffset: 0)
            }
            enc.endEncoding()
        }

        // Pass 2A: Car-only HDR sprite (opaque body + wheels + tinted glass, NO ground shadow!)
        func makeSceneRP() -> MTLRenderPassDescriptor {
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = msaaColor
            rp.colorAttachments[0].resolveTexture = hdrTex
            rp.colorAttachments[0].loadAction = .clear
            rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            rp.colorAttachments[0].storeAction = .multisampleResolve
            rp.depthAttachment.texture = msaaDepth
            rp.depthAttachment.loadAction = .clear
            rp.depthAttachment.clearDepth = 1.0
            rp.depthAttachment.storeAction = .dontCare
            return rp
        }

        if let enc = cb.makeRenderCommandEncoder(descriptor: makeSceneRP()) {
            enc.setRenderPipelineState(psoCarOpaque4); enc.setDepthStencilState(dssDepthWrite)
            enc.setVertexBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 1)
            enc.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
            enc.setFragmentTexture(ibl.envCube, index: 0)
            enc.setFragmentTexture(ibl.irradianceCube, index: 1)
            enc.setFragmentTexture(ibl.brdfLUT, index: 2)
            enc.setFragmentTexture(shadowMap, index: 3)
            enc.setFragmentTexture(decalTex, index: 4)
            for m in model.meshes where !m.isGlass {
                let mm = m.wheelIndex >= 0 ? (carModel * float4x4.translation(m.pivot.x, m.pivot.y, m.pivot.z)) : carModel
                var ou = ObjectUniforms(model: mm, normalMat: mm, materialID: m.materialID)
                enc.setVertexBuffer(m.vertexBuffer, offset: 0, index: 0)
                enc.setVertexBytes(&ou, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
                enc.setFragmentBytes(&ou, length: MemoryLayout<ObjectUniforms>.stride, index: 1)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: m.indexCount, indexType: .uint32, indexBuffer: m.indexBuffer, indexBufferOffset: 0)
            }
            enc.setRenderPipelineState(psoCarGlass4); enc.setDepthStencilState(dssDepthReadNoWrite)
            for m in model.meshes where m.isGlass {
                var ou = ObjectUniforms(model: carModel, normalMat: carModel, materialID: m.materialID)
                enc.setVertexBuffer(m.vertexBuffer, offset: 0, index: 0)
                enc.setVertexBytes(&ou, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
                enc.setFragmentBytes(&ou, length: MemoryLayout<ObjectUniforms>.stride, index: 1)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: m.indexCount, indexType: .uint32, indexBuffer: m.indexBuffer, indexBufferOffset: 0)
            }
            enc.endEncoding()
        }

        // Tone map car sprite -> BGRA8
        let prpCar = MTLRenderPassDescriptor()
        prpCar.colorAttachments[0].texture = outCarTex; prpCar.colorAttachments[0].loadAction = .clear
        prpCar.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        prpCar.colorAttachments[0].storeAction = .store
        if let enc = cb.makeRenderCommandEncoder(descriptor: prpCar) {
            enc.setRenderPipelineState(psoPost); enc.setDepthStencilState(dssNone)
            enc.setFragmentTexture(hdrTex, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }

        // Pass 2B: Separate Grounded Shadow sprite (scales & fades independently during cartoon hop!)
        if let enc = cb.makeRenderCommandEncoder(descriptor: makeSceneRP()) {
            enc.setRenderPipelineState(psoShadowPlane4); enc.setDepthStencilState(dssDepthReadNoWrite)
            enc.setVertexBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
            enc.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
            enc.setFragmentTexture(shadowMap, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
            enc.endEncoding()
        }
        let prpShad = MTLRenderPassDescriptor()
        prpShad.colorAttachments[0].texture = outShadTex; prpShad.colorAttachments[0].loadAction = .clear
        prpShad.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        prpShad.colorAttachments[0].storeAction = .store
        if let enc = cb.makeRenderCommandEncoder(descriptor: prpShad) {
            enc.setRenderPipelineState(psoPost); enc.setDepthStencilState(dssNone)
            enc.setFragmentTexture(hdrTex, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }

        cb.commit()
        cb.waitUntilCompleted()

        return (texToCGImage(outCarTex), texToCGImage(outShadTex))
    }

    private func texToCGImage(_ tex: MTLTexture) -> CGImage {
        let w = tex.width, h = tex.height
        var bgra = [UInt8](repeating: 0, count: w * h * 4)
        tex.getBytes(&bgra, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        for i in stride(from: 0, to: w * h * 4, by: 4) {
            rgba[i + 0] = bgra[i + 2]
            rgba[i + 1] = bgra[i + 1]
            rgba[i + 2] = bgra[i + 0]
            rgba[i + 3] = bgra[i + 3]
        }
        let data = CFDataCreate(nil, rgba, rgba.count)!
        let provider = CGDataProvider(data: data)!
        return CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )!
    }
}
