import AppKit
import Metal
import MetalKit
import simd

struct FrameUniforms {
    var viewProj: float4x4
    var lightViewProj: float4x4
    var carModel: float4x4
    var prevViewProj: float4x4
    var cameraPos: SIMD3<Float>; var time: Float
    var keyLightDir: SIMD3<Float>; var lightingIntensity: Float
    var paintColor: SIMD3<Float>; var paintMetallic: Float
    var clearcoatIntensity: Float
    var reflectionQuality: Float
    var aoIntensity: Float
    var shadowIntensity: Float
    var textureQuality: Float
    var exposure: Float
    var headlightsOn: Float
    var braking: Float
    var aoEnabled: Float
    var shadowEnabled: Float
    var contactShadows: Float
    var ssaoEnabled: Float
    var bloomEnabled: Float
    var motionBlurEnabled: Float
    var aaMode: Float
    var sideDecalEnabled: Float
    var stylizedLook: Float
    var windowTint: Float
    var hopHeight: Float
    var _pad0: Float
    var _pad1: Float
    var _pad2: Float
    var invResolution: SIMD2<Float>
    var carVelocityScreen: SIMD2<Float>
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

/// Complete real-time native Metal PBR renderer for Obsidian Drive '79.
/// Features:
///  - HDR neutral studio IBL + prefiltered specular cubemap + Split-Sum BRDF LUT
///  - Soft 9-tap PCF directional shadow map (off / 512 / 1024 / 2048)
///  - True transparent shadow catcher (RGB=0 premultiplied, soft shadow + tire contact AO only!)
///  - Dual-lobe clearcoat automotive paint + micro-metallic flakes + angle flop
///  - Fresnel glass transmission approximation (IOR 1.52)
///  - Optional MSAA 4x / FXAA antialiasing, SSAO, subtle Bloom, Motion Blur, Exposure & ACES Filmic tone mapping
///  - Soft wispy exhaust vapor particle pass
///  - Clean premultiplied alpha output over transparent macOS overlay window
final class PorscheRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    let commandQueue: MTLCommandQueue
    let model: CarModel
    let ibl: StudioIBL
    let settings: GraphicsSettings
    let rig: VehicleRig

    // Pipelines
    private let psoShadow: MTLRenderPipelineState
    private let psoCarOpaque1: MTLRenderPipelineState
    private let psoCarOpaque4: MTLRenderPipelineState
    private let psoCarGlass1: MTLRenderPipelineState
    private let psoCarGlass4: MTLRenderPipelineState
    private let psoShadowPlane1: MTLRenderPipelineState
    private let psoShadowPlane4: MTLRenderPipelineState
    private let psoParticle1: MTLRenderPipelineState
    private let psoParticle4: MTLRenderPipelineState
    private let psoPost: MTLRenderPipelineState

    // Depth states
    private let dssDepthWrite: MTLDepthStencilState
    private let dssDepthReadNoWrite: MTLDepthStencilState
    private let dssNone: MTLDepthStencilState

    // Dynamic render targets
    private var hdrColorTex: MTLTexture?
    private var hdrMsaaTex: MTLTexture?
    private var depthTex: MTLTexture?
    private var depthMsaaTex: MTLTexture?
    private var shadowTex: MTLTexture?
    private var dummyShadowTex: MTLTexture
    private var currentRTWidth: Int = 0
    private var currentRTHeight: Int = 0
    private var currentShadowSize: Int = 0
    private var currentMSAA: Int = 1

    private var particleBuffer: MTLBuffer
    private var decalTex: MTLTexture
    private var prevViewProj = matrix_identity_float4x4

    // Generate crisp high-res vintage Porsche factory side-stripe + "PORSCHE" lettering decal via CoreGraphics
    private static func makePorscheSideDecal(device: MTLDevice) -> MTLTexture {
        let w = 1024, h = 160
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        // Crisp opaque white alpha mask; Shader tints it to vintage silver-cream on dark paint / obsidian on light paint!
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)

        // Iconic vintage 1970s upper & lower thin Carrera/SC horizontal pin-stripes
        ctx.fill(CGRect(x: 10, y: 18, width: w - 20, height: 14))
        ctx.fill(CGRect(x: 10, y: h - 32, width: w - 20, height: 14))

        // Bold wide geometric spaced "P O R S C H E" factory block lettering
        let text = "PORSCHE"
        let font = CTFontCreateWithName("HelveticaNeue-CondensedBlack" as CFString, 96, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white,
            .kern: 24.0
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let line = CTLineCreateWithAttributedString(attrStr)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)

        ctx.saveGState()
        // Slightly widen horizontally to capture the classic unmistakable Porsche stretched logotype!
        let scaleX: CGFloat = 1.24
        let drawW = bounds.width * scaleX
        let startX = (CGFloat(w) - drawW) * 0.5 - bounds.origin.x * scaleX
        let startY = (CGFloat(h) - bounds.height) * 0.5 - bounds.origin.y
        ctx.translateBy(x: startX, y: startY)
        ctx.scaleBy(x: scaleX, y: 1.0)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()

        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = [.shaderRead]
        let tex = device.makeTexture(descriptor: desc)!
        if let data = ctx.data {
            tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: data, bytesPerRow: w * 4)
        }
        return tex
    }

    // Optional camera override for multi-angle inspection & verification renders
    var overrideCameraEye: SIMD3<Float>?
    var overrideCameraTarget: SIMD3<Float>?
    var overrideCarYaw: Float?

    // Frame timing stats for benchmarking
    var lastFrameGPUTimeMs: Double = 0
    var renderedFrameCount: Int = 0

    init?(device: MTLDevice, modelURL: URL, shaderURL: URL, settings: GraphicsSettings, rig: VehicleRig) {
        guard let queue = device.makeCommandQueue(),
              let car = CarModel(url: modelURL, device: device),
              let ibl = StudioIBL(device: device),
              let shaderSrc = try? String(contentsOf: shaderURL, encoding: .utf8),
              let lib = try? device.makeLibrary(source: shaderSrc, options: nil) else {
            return nil
        }

        self.device = device
        self.commandQueue = queue
        self.model = car
        self.ibl = ibl
        self.settings = settings
        self.rig = rig

        guard let vfShadow = lib.makeFunction(name: "v_shadow"),
              let vfCar = lib.makeFunction(name: "v_car"),
              let ffCar = lib.makeFunction(name: "f_car"),
              let vfSP = lib.makeFunction(name: "v_shadow_plane"),
              let ffSP = lib.makeFunction(name: "f_shadow_plane"),
              let vfPart = lib.makeFunction(name: "v_particle"),
              let ffPart = lib.makeFunction(name: "f_particle"),
              let vfFull = lib.makeFunction(name: "v_fullscreen"),
              let ffPost = lib.makeFunction(name: "f_post") else {
            return nil
        }

        func makePSO(vf: MTLFunction, ff: MTLFunction?, format: MTLPixelFormat, depth: MTLPixelFormat, samples: Int, blendPremul: Bool) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = vf
            d.fragmentFunction = ff
            d.rasterSampleCount = samples
            d.depthAttachmentPixelFormat = depth
            if let ff = ff, format != .invalid {
                _ = ff
                d.colorAttachments[0].pixelFormat = format
                if blendPremul {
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
            self.psoShadow = try makePSO(vf: vfShadow, ff: nil, format: .invalid, depth: .depth32Float, samples: 1, blendPremul: false)
            self.psoCarOpaque1 = try makePSO(vf: vfCar, ff: ffCar, format: .rgba16Float, depth: .depth32Float, samples: 1, blendPremul: false)
            self.psoCarOpaque4 = try makePSO(vf: vfCar, ff: ffCar, format: .rgba16Float, depth: .depth32Float, samples: 4, blendPremul: false)
            self.psoCarGlass1 = try makePSO(vf: vfCar, ff: ffCar, format: .rgba16Float, depth: .depth32Float, samples: 1, blendPremul: true)
            self.psoCarGlass4 = try makePSO(vf: vfCar, ff: ffCar, format: .rgba16Float, depth: .depth32Float, samples: 4, blendPremul: true)
            self.psoShadowPlane1 = try makePSO(vf: vfSP, ff: ffSP, format: .rgba16Float, depth: .depth32Float, samples: 1, blendPremul: true)
            self.psoShadowPlane4 = try makePSO(vf: vfSP, ff: ffSP, format: .rgba16Float, depth: .depth32Float, samples: 4, blendPremul: true)
            self.psoParticle1 = try makePSO(vf: vfPart, ff: ffPart, format: .rgba16Float, depth: .depth32Float, samples: 1, blendPremul: true)
            self.psoParticle4 = try makePSO(vf: vfPart, ff: ffPart, format: .rgba16Float, depth: .depth32Float, samples: 4, blendPremul: true)
            self.psoPost = try makePSO(vf: vfFull, ff: ffPost, format: .bgra8Unorm, depth: .invalid, samples: 1, blendPremul: false)
        } catch {
            print("Pipeline creation error: \(error)")
            return nil
        }

        let dsWrite = MTLDepthStencilDescriptor()
        dsWrite.depthCompareFunction = .lessEqual
        dsWrite.isDepthWriteEnabled = true
        self.dssDepthWrite = device.makeDepthStencilState(descriptor: dsWrite)!

        let dsRead = MTLDepthStencilDescriptor()
        dsRead.depthCompareFunction = .lessEqual
        dsRead.isDepthWriteEnabled = false
        self.dssDepthReadNoWrite = device.makeDepthStencilState(descriptor: dsRead)!

        let dsNone = MTLDepthStencilDescriptor()
        dsNone.depthCompareFunction = .always
        dsNone.isDepthWriteEnabled = false
        self.dssNone = device.makeDepthStencilState(descriptor: dsNone)!

        // 1x1 dummy shadow texture when shadows are disabled
        let dDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: 1, height: 1, mipmapped: false)
        dDesc.usage = [.shaderRead, .renderTarget]
        self.dummyShadowTex = device.makeTexture(descriptor: dDesc)!

        self.particleBuffer = device.makeBuffer(length: MemoryLayout<ParticleInstance>.stride * 64, options: .storageModeShared)!
        self.decalTex = Self.makePorscheSideDecal(device: device)
        super.init()
    }

    private func ensureTargets(width: Int, height: Int, samples: Int, shadowSize: Int) {
        let w = max(64, width)
        let h = max(64, height)

        if w != currentRTWidth || h != currentRTHeight || samples != currentMSAA {
            currentRTWidth = w
            currentRTHeight = h
            currentMSAA = samples

            let cDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: w, height: h, mipmapped: false)
            cDesc.usage = [.renderTarget, .shaderRead]
            cDesc.storageMode = .private
            hdrColorTex = device.makeTexture(descriptor: cDesc)

            let dDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
            dDesc.usage = [.renderTarget, .shaderRead]
            dDesc.storageMode = .private
            depthTex = device.makeTexture(descriptor: dDesc)

            if samples > 1 {
                let mcDesc = MTLTextureDescriptor()
                mcDesc.textureType = .type2DMultisample
                mcDesc.pixelFormat = .rgba16Float
                mcDesc.width = w
                mcDesc.height = h
                mcDesc.sampleCount = samples
                mcDesc.usage = [.renderTarget]
                mcDesc.storageMode = .memoryless
                hdrMsaaTex = device.makeTexture(descriptor: mcDesc)

                let mdDesc = MTLTextureDescriptor()
                mdDesc.textureType = .type2DMultisample
                mdDesc.pixelFormat = .depth32Float
                mdDesc.width = w
                mdDesc.height = h
                mdDesc.sampleCount = samples
                mdDesc.usage = [.renderTarget]
                mdDesc.storageMode = .memoryless
                depthMsaaTex = device.makeTexture(descriptor: mdDesc)
            } else {
                hdrMsaaTex = nil
                depthMsaaTex = nil
            }
        }

        if shadowSize != currentShadowSize {
            currentShadowSize = shadowSize
            if shadowSize > 0 {
                let sDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: shadowSize, height: shadowSize, mipmapped: false)
                sDesc.usage = [.renderTarget, .shaderRead]
                sDesc.storageMode = .private
                shadowTex = device.makeTexture(descriptor: sDesc)
            } else {
                shadowTex = nil
            }
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable else { return }
        let baseW = Int(view.drawableSize.width)
        let baseH = Int(view.drawableSize.height)
        guard baseW > 0 && baseH > 0 else { return }

        guard let cb = commandQueue.makeCommandBuffer() else { return }
        renderFrame(commandBuffer: cb, outputTexture: drawable.texture, baseWidth: baseW, baseHeight: baseH)
        cb.present(drawable)
        cb.commit()
    }

    /// Core render method reusable for BOTH live overlay MTKView AND headless multi-angle screenshot/benchmark testing!
    func renderFrame(commandBuffer cb: MTLCommandBuffer, outputTexture: MTLTexture, baseWidth: Int, baseHeight: Int) {
        let scale = max(0.5, min(1.5, settings.renderScale))
        let rtW = Int(Float(baseWidth) * scale)
        let rtH = Int(Float(baseHeight) * scale)
        let useMSAA = (settings.antiAliasing == .msaa4x && device.supportsTextureSampleCount(4))
        let samples = useMSAA ? 4 : 1
        let shadowSize = settings.effectiveShadowMapSize()

        ensureTargets(width: rtW, height: rtH, samples: samples, shadowSize: shadowSize)
        guard let hdrColorTex = hdrColorTex, let depthTex = depthTex else { return }

        let aspect = Float(rtW) / Float(rtH)

        // Camera selection: balanced low-perspective 3D shot shows iconic 1979 911 SC roofline, fenders, Fuchs wheels & rear!
        let eye: SIMD3<Float>
        let target: SIMD3<Float>
        if let ovEye = overrideCameraEye, let ovTgt = overrideCameraTarget {
            eye = ovEye
            target = ovTgt
        } else {
            // Roomy framed camera so the Porsche sits grounded near bottom and has clean sky headroom for cartoon hop!
            eye = SIMD3<Float>(0.0, 2.35, 10.6)
            target = SIMD3<Float>(0.0, 1.08, 0.0)
        }
        let viewM = float4x4.lookAt(eye: eye, target: target, up: SIMD3<Float>(0, 1, 0))
        let projM: float4x4
        if settings.cameraMode == .orthographic && overrideCameraEye == nil {
            let halfH: Float = 2.15
            projM = float4x4.ortho(left: -halfH * aspect, right: halfH * aspect, bottom: -halfH, top: halfH, near: 0.5, far: 30.0)
        } else {
            projM = float4x4.perspective(fovyRadians: 28.0 * .pi / 180.0, aspect: aspect, near: 0.5, far: 40.0)
        }
        let viewProj = projM * viewM

        // Neutral studio key light angle (high front-right-side raking light carves curves & shadows naturally!)
        let keyDir = simd_normalize(SIMD3<Float>(0.46, 0.78, 0.42))
        let lightView = float4x4.lookAt(eye: keyDir * 10.0, target: SIMD3<Float>(0, 0.45, 0), up: SIMD3<Float>(0, 1, 0))
        let lightProj = float4x4.ortho(left: -3.2, right: 3.2, bottom: -2.4, top: 2.4, near: 1.0, far: 22.0)
        let lightViewProj = lightProj * lightView

        let carModel = (overrideCarYaw != nil) ? float4x4.rotationY(overrideCarYaw!) : rig.carModelMatrix()

        // World wheel positions for analytical tire contact shadows
        func worldWheel(_ idx: Int) -> SIMD4<Float> {
            let p = model.wheelPivots[idx]
            let wp = carModel * SIMD4<Float>(p.x, 0.0, p.z, 1.0)
            return SIMD4<Float>(wp.x, wp.y, wp.z, 1.0)
        }

        var frame = FrameUniforms(
            viewProj: viewProj,
            lightViewProj: lightViewProj,
            carModel: carModel,
            prevViewProj: prevViewProj,
            cameraPos: eye,
            time: rig.simTime,
            keyLightDir: keyDir,
            lightingIntensity: settings.lightingIntensity,
            paintColor: SIMD3<Float>(settings.paintR, settings.paintG, settings.paintB),
            paintMetallic: settings.paintMetallic,
            clearcoatIntensity: settings.clearcoatIntensity,
            reflectionQuality: settings.reflectionQuality,
            aoIntensity: settings.aoIntensity,
            shadowIntensity: settings.shadowIntensity,
            textureQuality: settings.textureQuality,
            exposure: settings.exposure,
            headlightsOn: settings.headlightsOn ? 1.0 : 0.0,
            braking: rig.brakingAmount,
            aoEnabled: settings.ambientOcclusion ? 1.0 : 0.0,
            shadowEnabled: shadowSize > 0 ? 1.0 : 0.0,
            contactShadows: settings.contactShadows ? 1.0 : 0.0,
            ssaoEnabled: settings.ssaoEnabled ? 1.0 : 0.0,
            bloomEnabled: settings.bloomEnabled ? 1.0 : 0.0,
            motionBlurEnabled: settings.motionBlurEnabled ? 1.0 : 0.0,
            aaMode: settings.antiAliasing == .fxaa ? 1.0 : (useMSAA ? 2.0 : 0.0),
            sideDecalEnabled: settings.sideDecalEnabled ? 1.0 : 0.0,
            stylizedLook: settings.stylizedLook ? 1.0 : 0.0,
            windowTint: settings.windowTint,
            hopHeight: rig.hopHeight,
            _pad0: 0, _pad1: 0, _pad2: 0,
            invResolution: SIMD2<Float>(1.0 / Float(rtW), 1.0 / Float(rtH)),
            carVelocityScreen: rig.screenVelocity,
            wheelPos0: worldWheel(0),
            wheelPos1: worldWheel(1),
            wheelPos2: worldWheel(2),
            wheelPos3: worldWheel(3)
        )
        prevViewProj = viewProj

        // Precompute object transforms (body + 4 articulated wheels)
        var objUniformsList: [ObjectUniforms] = []
        objUniformsList.reserveCapacity(model.meshes.count)
        for m in model.meshes {
            let mm: float4x4
            if m.wheelIndex >= 0 {
                mm = rig.wheelModelMatrix(carModel: carModel, pivot: m.pivot, isFront: m.isFrontWheel)
            } else {
                mm = carModel
            }
            // Pure rigid transforms: normalMat == upper 3x3 of model
            objUniformsList.append(ObjectUniforms(model: mm, normalMat: mm, materialID: m.materialID))
        }

        // ---- PASS 1: Directional Shadow Map ----
        let activeShadowTex: MTLTexture
        if let sTex = shadowTex, shadowSize > 0 {
            let srp = MTLRenderPassDescriptor()
            srp.depthAttachment.texture = sTex
            srp.depthAttachment.loadAction = .clear
            srp.depthAttachment.clearDepth = 1.0
            srp.depthAttachment.storeAction = .store
            if let enc = cb.makeRenderCommandEncoder(descriptor: srp) {
                enc.setRenderPipelineState(psoShadow)
                enc.setDepthStencilState(dssDepthWrite)
                enc.setDepthBias(0.015, slopeScale: 1.8, clamp: 0.05)
                enc.setVertexBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 1)
                for (i, m) in model.meshes.enumerated() where !m.isGlass {
                    var ou = objUniformsList[i]
                    enc.setVertexBuffer(m.vertexBuffer, offset: 0, index: 0)
                    enc.setVertexBytes(&ou, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
                    enc.drawIndexedPrimitives(type: .triangle, indexCount: m.indexCount, indexType: .uint32, indexBuffer: m.indexBuffer, indexBufferOffset: 0)
                }
                enc.endEncoding()
            }
            activeShadowTex = sTex
        } else {
            activeShadowTex = dummyShadowTex
        }

        // ---- PASS 2: Main Transparent HDR Scene (Shadow Catcher + Opaque Car + Glass + Exhaust Vapor) ----
        let rp = MTLRenderPassDescriptor()
        if useMSAA, let msaaC = hdrMsaaTex, let msaaD = depthMsaaTex {
            rp.colorAttachments[0].texture = msaaC
            rp.colorAttachments[0].resolveTexture = hdrColorTex
            rp.colorAttachments[0].storeAction = .multisampleResolve
            rp.depthAttachment.texture = msaaD
            rp.depthAttachment.resolveTexture = depthTex
            rp.depthAttachment.storeAction = .multisampleResolve
        } else {
            rp.colorAttachments[0].texture = hdrColorTex
            rp.colorAttachments[0].storeAction = .store
            rp.depthAttachment.texture = depthTex
            rp.depthAttachment.storeAction = .store
        }
        rp.colorAttachments[0].loadAction = .clear
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        rp.depthAttachment.loadAction = .clear
        rp.depthAttachment.clearDepth = 1.0

        if let enc = cb.makeRenderCommandEncoder(descriptor: rp) {
            // 2a. Transparent Shadow Catcher (ground shadows + tire contact AO, zero opaque plane!)
            enc.setRenderPipelineState(useMSAA ? psoShadowPlane4 : psoShadowPlane1)
            enc.setDepthStencilState(dssDepthReadNoWrite)
            enc.setVertexBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
            enc.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
            enc.setFragmentTexture(activeShadowTex, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)

            // 2b. Opaque PBR Vehicle Submeshes
            enc.setRenderPipelineState(useMSAA ? psoCarOpaque4 : psoCarOpaque1)
            enc.setDepthStencilState(dssDepthWrite)
            enc.setVertexBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 1)
            enc.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
            enc.setFragmentTexture(ibl.envCube, index: 0)
            enc.setFragmentTexture(ibl.irradianceCube, index: 1)
            enc.setFragmentTexture(ibl.brdfLUT, index: 2)
            enc.setFragmentTexture(activeShadowTex, index: 3)
            enc.setFragmentTexture(decalTex, index: 4)

            for (i, m) in model.meshes.enumerated() where !m.isGlass {
                var ou = objUniformsList[i]
                enc.setVertexBuffer(m.vertexBuffer, offset: 0, index: 0)
                enc.setVertexBytes(&ou, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
                enc.setFragmentBytes(&ou, length: MemoryLayout<ObjectUniforms>.stride, index: 1)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: m.indexCount, indexType: .uint32, indexBuffer: m.indexBuffer, indexBufferOffset: 0)
            }

            // 2c. Translucent Fresnel Automotive Glass
            enc.setRenderPipelineState(useMSAA ? psoCarGlass4 : psoCarGlass1)
            enc.setDepthStencilState(dssDepthReadNoWrite)
            for (i, m) in model.meshes.enumerated() where m.isGlass {
                var ou = objUniformsList[i]
                enc.setVertexBuffer(m.vertexBuffer, offset: 0, index: 0)
                enc.setVertexBytes(&ou, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
                enc.setFragmentBytes(&ou, length: MemoryLayout<ObjectUniforms>.stride, index: 1)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: m.indexCount, indexType: .uint32, indexBuffer: m.indexBuffer, indexBufferOffset: 0)
            }

            // 2d. Subtle Exhaust Vapor Particles
            let parts = rig.activeParticleInstances()
            if !parts.isEmpty {
                let count = min(parts.count, 64)
                let bytesLen = count * MemoryLayout<ParticleInstance>.stride
                _ = parts.withUnsafeBytes { ptr in
                    memcpy(particleBuffer.contents(), ptr.baseAddress!, bytesLen)
                }
                enc.setRenderPipelineState(useMSAA ? psoParticle4 : psoParticle1)
                enc.setDepthStencilState(dssDepthReadNoWrite)
                enc.setVertexBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
                enc.setVertexBuffer(particleBuffer, offset: 0, index: 1)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: count)
            }

            enc.endEncoding()
        }

        // ---- PASS 3: Fullscreen Post-Processing (Motion Blur, FXAA, SSAO, Bloom, Exposure, ACES, sRGB) ----
        let prp = MTLRenderPassDescriptor()
        prp.colorAttachments[0].texture = outputTexture
        prp.colorAttachments[0].loadAction = .clear
        prp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        prp.colorAttachments[0].storeAction = .store
        if let enc = cb.makeRenderCommandEncoder(descriptor: prp) {
            enc.setRenderPipelineState(psoPost)
            enc.setDepthStencilState(dssNone)
            enc.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
            enc.setFragmentTexture(hdrColorTex, index: 0)
            enc.setFragmentTexture(depthTex, index: 1)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }

        renderedFrameCount += 1
        cb.addCompletedHandler { [weak self] buf in
            let gpuMs = (buf.gpuEndTime - buf.gpuStartTime) * 1000.0
            if gpuMs > 0 {
                self?.lastFrameGPUTimeMs = gpuMs
            }
        }
    }
}
