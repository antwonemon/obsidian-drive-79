import Metal
import simd
import Foundation

/// Procedural HDR neutral studio environment cubemap (specular prefiltered mip chain + irradiance + BRDF LUT).
/// Zero external HDR file dependencies, crisp automotive softbox reflections!
final class StudioIBL {
    let envCube: MTLTexture
    let irradianceCube: MTLTexture
    let brdfLUT: MTLTexture
    let mipCount: Int = 6

    init?(device: MTLDevice) {
        let baseSize = 128
        let cubeDesc = MTLTextureDescriptor.textureCubeDescriptor(
            pixelFormat: .rgba16Float, size: baseSize, mipmapped: true
        )
        cubeDesc.usage = [.shaderRead]
        guard let cube = device.makeTexture(descriptor: cubeDesc) else { return nil }
        self.envCube = cube

        let irrSize = 32
        let irrDesc = MTLTextureDescriptor.textureCubeDescriptor(
            pixelFormat: .rgba16Float, size: irrSize, mipmapped: false
        )
        irrDesc.usage = [.shaderRead]
        guard let irr = device.makeTexture(descriptor: irrDesc) else { return nil }
        self.irradianceCube = irr

        let lutSize = 128
        let lutDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rg16Float, width: lutSize, height: lutSize, mipmapped: false
        )
        lutDesc.usage = [.shaderRead]
        guard let lut = device.makeTexture(descriptor: lutDesc) else { return nil }
        self.brdfLUT = lut

        buildEnvironmentCube(baseSize: baseSize)
        buildIrradianceCube(size: irrSize)
        buildBRDFLUT(size: lutSize)
    }

    private func cubeDir(face: Int, u: Float, v: Float) -> SIMD3<Float> {
        let uc = 2.0 * u - 1.0
        let vc = 2.0 * v - 1.0
        let d: SIMD3<Float>
        switch face {
        case 0: d = SIMD3<Float>( 1, -vc, -uc) // +X
        case 1: d = SIMD3<Float>(-1, -vc,  uc) // -X
        case 2: d = SIMD3<Float>( uc,  1,  vc) // +Y
        case 3: d = SIMD3<Float>( uc, -1, -vc) // -Y
        case 4: d = SIMD3<Float>( uc, -vc,  1) // +Z
        default: d = SIMD3<Float>(-uc, -vc, -1) // -Z
        }
        return simd_normalize(d)
    }

    /// Neutral automotive cyclorama studio with crisp overhead softbox strips, cool fill, warm rim & horizon gradient.
    private func sampleStudioHDR(_ d: SIMD3<Float>, blur: Float) -> SIMD3<Float> {
        let y = d.y
        // Base studio cyclorama gradient (soft cool-neutral sky -> light horizon -> grounded dark floor)
        let sky = SIMD3<Float>(0.50, 0.56, 0.65)
        let horizon = SIMD3<Float>(0.78, 0.81, 0.86)
        let ground = SIMD3<Float>(0.10, 0.11, 0.13)

        var col: SIMD3<Float>
        if y >= 0 {
            let t = pow(min(y, 1.0), 0.55)
            col = horizon * (1 - t) + sky * t
        } else {
            let t = pow(min(-y, 1.0), 0.40)
            col = horizon * (1 - t) + ground * t
        }

        // Sharpness falls off smoothly across mip levels
        let sharp = max(1.5, 28.0 * (1.0 - blur * 0.90))

        // 1. Primary overhead long automotive softbox strip (creates unmistakable sleek Porsche roof/fender highlights!)
        let keyDir = simd_normalize(SIMD3<Float>(0.42, 0.82, 0.38))
        let kDot = max(0.0, simd_dot(d, keyDir))
        col += SIMD3<Float>(3.8, 3.65, 3.45) * pow(kDot, sharp * 0.7)

        // 2. Overhead narrow light bar running along car axis (gives iconic curved panel reflection ribbon!)
        if y > 0.35 {
            let barX = exp(-pow(d.x / (0.68 + blur * 0.4), 2.0))
            let barZ = exp(-pow((d.z - 0.10) / (0.13 + blur * 0.35), 2.0))
            let barY = smoothstep(0.35, 0.82, y)
            col += SIMD3<Float>(3.4, 3.5, 3.7) * (barX * barZ * barY) * (1.0 - blur * 0.55)
        }

        // 3. Cool left fill softbox
        let fillDir = simd_normalize(SIMD3<Float>(-0.55, 0.42, 0.72))
        col += SIMD3<Float>(1.45, 1.65, 1.98) * pow(max(0.0, simd_dot(d, fillDir)), sharp * 0.45)

        // 4. Warm-neutral rear rim softbox (carves the 911 SC rear haunches & fastback!)
        let rimDir = simd_normalize(SIMD3<Float>(-0.78, 0.38, -0.48))
        col += SIMD3<Float>(2.2, 2.05, 1.90) * pow(max(0.0, simd_dot(d, rimDir)), sharp * 0.6)

        // 5. Crisp studio horizon reflection ribbon (carves door waist & curved fenders!)
        let band = exp(-pow((y - 0.08) / (0.09 + blur * 0.25), 2.0))
        col += SIMD3<Float>(1.15, 1.22, 1.32) * band * (1.0 - blur * 0.45)

        // Subtle lower bounce dark band right below horizon for authentic metallic contrast
        let darkBand = exp(-pow((y + 0.09) / (0.09 + blur * 0.20), 2.0))
        col *= (1.0 - 0.45 * darkBand * (1.0 - blur * 0.5))

        return col
    }

    private func smoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
        let t = max(0.0, min(1.0, (x - e0) / (e1 - e0)))
        return t * t * (3.0 - 2.0 * t)
    }

    private func floatToHalf(_ f: Float) -> UInt16 {
        return Float16(f).bitPattern
    }

    private func buildEnvironmentCube(baseSize: Int) {
        for mip in 0..<mipCount {
            let sz = max(1, baseSize >> mip)
            let blur = Float(mip) / Float(mipCount - 1)
            let samples = mip == 0 ? 1 : 12
            var buf = [UInt16](repeating: 0, count: sz * sz * 4)
            for face in 0..<6 {
                for py in 0..<sz {
                    let v = (Float(py) + 0.5) / Float(sz)
                    for px in 0..<sz {
                        let u = (Float(px) + 0.5) / Float(sz)
                        let n = cubeDir(face: face, u: u, v: v)
                        var acc = SIMD3<Float>(0, 0, 0)
                        if samples == 1 {
                            acc = sampleStudioHDR(n, blur: 0)
                        } else {
                            let up = abs(n.y) < 0.9 ? SIMD3<Float>(0, 1, 0) : SIMD3<Float>(1, 0, 0)
                            let t1 = simd_normalize(simd_cross(n, up))
                            let t2 = simd_cross(n, t1)
                            let spread = blur * 0.52
                            for s in 0..<samples {
                                let a = Float(s) * 2.39996323
                                let r = sqrt((Float(s) + 0.5) / Float(samples)) * spread
                                let sd = simd_normalize(n + (t1 * cos(a) + t2 * sin(a)) * r)
                                acc += sampleStudioHDR(sd, blur: blur)
                            }
                            acc /= Float(samples)
                        }
                        let i = (py * sz + px) * 4
                        buf[i + 0] = floatToHalf(acc.x)
                        buf[i + 1] = floatToHalf(acc.y)
                        buf[i + 2] = floatToHalf(acc.z)
                        buf[i + 3] = floatToHalf(1.0)
                    }
                }
                buf.withUnsafeBytes { ptr in
                    envCube.replace(
                        region: MTLRegionMake2D(0, 0, sz, sz),
                        mipmapLevel: mip,
                        slice: face,
                        withBytes: ptr.baseAddress!,
                        bytesPerRow: sz * 8,
                        bytesPerImage: sz * sz * 8
                    )
                }
            }
        }
    }

    private func buildIrradianceCube(size: Int) {
        var buf = [UInt16](repeating: 0, count: size * size * 4)
        for face in 0..<6 {
            for py in 0..<size {
                let v = (Float(py) + 0.5) / Float(size)
                for px in 0..<size {
                    let u = (Float(px) + 0.5) / Float(size)
                    let n = cubeDir(face: face, u: u, v: v)
                    let up = abs(n.y) < 0.9 ? SIMD3<Float>(0, 1, 0) : SIMD3<Float>(1, 0, 0)
                    let t1 = simd_normalize(simd_cross(n, up))
                    let t2 = simd_cross(n, t1)
                    var acc = SIMD3<Float>(0, 0, 0)
                    let samples = 24
                    for s in 0..<samples {
                        let z = (Float(s) + 0.5) / Float(samples)
                        let r = sqrt(max(0.0, 1.0 - z * z))
                        let a = Float(s) * 2.39996323
                        let d = simd_normalize(t1 * (r * cos(a)) + t2 * (r * sin(a)) + n * z)
                        acc += sampleStudioHDR(d, blur: 0.85) * z
                    }
                    acc = acc / Float(samples) * 2.0
                    let i = (py * size + px) * 4
                    buf[i + 0] = floatToHalf(acc.x)
                    buf[i + 1] = floatToHalf(acc.y)
                    buf[i + 2] = floatToHalf(acc.z)
                    buf[i + 3] = floatToHalf(1.0)
                }
            }
            buf.withUnsafeBytes { ptr in
                irradianceCube.replace(
                    region: MTLRegionMake2D(0, 0, size, size),
                    mipmapLevel: 0,
                    slice: face,
                    withBytes: ptr.baseAddress!,
                    bytesPerRow: size * 8,
                    bytesPerImage: size * size * 8
                )
            }
        }
    }

    private func buildBRDFLUT(size: Int) {
        // Compact analytical approximation of Split-Sum BRDF integration (fast, smooth, energy-conserving)
        var buf = [UInt16](repeating: 0, count: size * size * 2)
        for py in 0..<size {
            let rough = (Float(py) + 0.5) / Float(size)
            for px in 0..<size {
                let ndv = (Float(px) + 0.5) / Float(size)
                // Karis analytical EnvBRDFApprox
                let c0 = SIMD4<Float>(-1.0, -0.0275, -0.572, 0.022)
                let c1 = SIMD4<Float>( 1.0,  0.0425,  1.04, -0.04)
                let r = rough * c0 + c1
                let a004 = min(r.x * r.x, exp2(-9.28 * ndv)) * r.x + r.y
                let ab = SIMD2<Float>(-1.04, 1.04) * a004 + SIMD2<Float>(r.z, r.w)
                let i = (py * size + px) * 2
                buf[i + 0] = floatToHalf(max(0, min(1, ab.x)))
                buf[i + 1] = floatToHalf(max(0, min(1, ab.y)))
            }
        }
        buf.withUnsafeBytes { ptr in
            brdfLUT.replace(
                region: MTLRegionMake2D(0, 0, size, size),
                mipmapLevel: 0,
                withBytes: ptr.baseAddress!,
                bytesPerRow: size * 4
            )
        }
    }
}
