import Foundation
import simd

struct ParticleInstance {
    var worldPos: SIMD3<Float>
    var size: Float
    var alpha: Float
    var seed: Float
}

private struct ActiveParticle {
    var pos: SIMD3<Float>
    var vel: SIMD3<Float>
    var age: Float
    var lifetime: Float
    var startSize: Float
    var peakAlpha: Float
    var seed: Float
}

/// Complete delta-time-based 3D kinematic vehicle rig, smooth rounded perimeter path,
/// wheel rotation/steering, suspension pitch/roll, brake lights, and exhaust vapor particle simulation.
final class VehicleRig {
    // Path state (clockwise/counter-clockwise around VS Code window)
    var distance: CGFloat = 0
    var currentSpeed: Float = 0           // pt/sec (signed by travel direction)
    var acceleration: Float = 0           // pt/sec^2
    var steeringAngle: Float = 0          // radians (front wheels)
    var wheelSpin: Float = 0              // radians
    var carYaw: Float = 0                 // radians in 3D overlay view (+X nose -> 0 = right)
    var bodyPitch: Float = 0              // nose dive on braking, squat on accel
    var bodyRoll: Float = 0               // lean outward on turns
    var suspensionBob: Float = 0          // subtle road ripple
    var brakingAmount: Float = 0          // 0..1 brake light intensity
    var isParked: Bool = false
    var screenVelocity = SIMD2<Float>(0, 0)
    var simTime: Float = 0

    // Exhaust vapor particles
    private var particles: [ActiveParticle] = []
    private var emitAccum: Float = 0
    private var rngState: UInt64 = 0x9115C1979

    // Smoothed world position in macOS screen coordinates
    var worldCenter: CGPoint = .zero
    private var prevCenter: CGPoint = .zero
    private var prevYaw: Float = 0

    // Sample rounded-rectangle perimeter cleanly with tangent angle & signed curvature!
    func samplePerimeter(rect: CGRect, distance rawD: CGFloat, cornerRadius rawR: CGFloat) -> (pos: CGPoint, tangentAngle: Float, curvature: Float) {
        let w = max(rect.width, 160)
        let h = max(rect.height, 160)
        let r = min(rawR, min(w, h) * 0.25)
        let sw = max(0, w - 2 * r)
        let sh = max(0, h - 2 * r)
        let arcLen = CGFloat.pi * 0.5 * r
        let perim = 2 * sw + 2 * sh + 4 * arcLen

        var d = rawD.truncatingRemainder(dividingBy: perim)
        if d < 0 { d += perim }

        // Counter-clockwise starting along bottom edge going right (+X)
        let minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
        let invR = r > 0.001 ? Float(1.0 / r) : 0

        if d < sw {
            return (CGPoint(x: minX + r + d, y: minY), 0, 0)
        }
        d -= sw
        if d < arcLen {
            let a = -CGFloat.pi * 0.5 + d / r
            return (CGPoint(x: maxX - r + cos(a) * r, y: minY + r + sin(a) * r), Float(a + CGFloat.pi * 0.5), invR)
        }
        d -= arcLen
        if d < sh {
            return (CGPoint(x: maxX, y: minY + r + d), Float.pi * 0.5, 0)
        }
        d -= sh
        if d < arcLen {
            let a = d / r
            return (CGPoint(x: maxX - r + cos(a) * r, y: maxY - r + sin(a) * r), Float(a + CGFloat.pi * 0.5), invR)
        }
        d -= arcLen
        if d < sw {
            return (CGPoint(x: maxX - r - d, y: maxY), Float.pi, 0)
        }
        d -= sw
        if d < arcLen {
            let a = CGFloat.pi * 0.5 + d / r
            return (CGPoint(x: minX + r + cos(a) * r, y: maxY - r + sin(a) * r), Float(a + CGFloat.pi * 0.5), invR)
        }
        d -= arcLen
        if d < sh {
            return (CGPoint(x: minX, y: maxY - r - d), -Float.pi * 0.5, 0)
        }
        d -= sh
        let a = CGFloat.pi + d / r
        return (CGPoint(x: minX + r + cos(a) * r, y: minY + r + sin(a) * r), Float(a + CGFloat.pi * 0.5), invR)
    }

    private func wrapAngle(_ a: Float) -> Float {
        var r = a.truncatingRemainder(dividingBy: 2 * Float.pi)
        if r > Float.pi { r -= 2 * Float.pi }
        if r < -Float.pi { r += 2 * Float.pi }
        return r
    }

    private func nextRand() -> Float {
        rngState = rngState &* 6364136223846793005 &+ 1442695040888963407
        return Float((rngState >> 33) & 0xFFFF) / 65535.0
    }

    func update(dt rawDT: Float, targetRect: CGRect, shouldDrive: Bool, settings: GraphicsSettings, exhaustLocalAnchor: SIMD3<Float>) {
        let dt = min(max(rawDT, 0.001), 0.08)
        simTime += dt

        let targetSpeedMag = shouldDrive ? settings.vehicleSpeed : 0
        let dirSign: Float = settings.reverseMode ? -1.0 : 1.0
        let desiredVel = targetSpeedMag * dirSign

        // Smooth acceleration & realistic deceleration curve (brakes harder than accelerates)
        let accelRate: Float = abs(desiredVel) > abs(currentSpeed) ? 95.0 : 145.0
        let diff = desiredVel - currentSpeed
        let maxStep = accelRate * dt
        let prevSpeed = currentSpeed
        if abs(diff) <= maxStep {
            currentSpeed = desiredVel
        } else {
            currentSpeed += (diff > 0 ? 1 : -1) * maxStep
        }
        acceleration = (currentSpeed - prevSpeed) / dt
        isParked = (abs(currentSpeed) < 1.2 && !shouldDrive)

        // Advance perimeter travel distance
        distance += CGFloat(currentSpeed * dt)

        // Smooth cornering radius keeps the 911 SC turning gracefully around VS Code!
        let cornerR = CGFloat(max(44, settings.vehicleSize * 0.56))
        let insetRect = targetRect.insetBy(dx: -CGFloat(settings.vehicleSize * 0.14), dy: -CGFloat(settings.vehicleSize * 0.14))
        let sample = samplePerimeter(rect: insetRect, distance: distance, cornerRadius: cornerR)

        prevCenter = worldCenter
        prevYaw = carYaw
        worldCenter = sample.pos

        // Target 3D yaw: smoothly follow tangent angle so turning feels weighty & natural!
        // Note: In our 3D camera looking toward origin from (+Z slightly above),
        // screen +X is Metal +X, screen +Y (up) maps toward Metal -Z.
        let desiredYaw = -sample.tangentAngle
        let yawDiff = wrapAngle(desiredYaw - carYaw)
        carYaw = wrapAngle(carYaw + yawDiff * min(1.0, dt * 11.0))

        // Steering wheel angle anticipates corner curvature (reversed when backing up!)
        let targetSteer = max(-0.46, min(0.46, -sample.curvature * 18.0 * dirSign))
        steeringAngle += (targetSteer - steeringAngle) * min(1.0, dt * 10.0)

        // Synchronize wheel spin precisely with real-scale linear travel distance!
        let ptPerMeter = max(12.0, settings.vehicleSize / 4.30)
        let wheelRadiusPt = 0.320 * ptPerMeter
        wheelSpin -= (currentSpeed * dt) / wheelRadiusPt

        // Dynamic braking light activation during deceleration (or gently lit while holding parked)
        let decel = (currentSpeed > 0 ? -acceleration : acceleration)
        let wantBrake: Float = (decel > 18.0 || (isParked && settings.brakeLightsEnabled)) ? (decel > 18.0 ? 1.0 : 0.45) : 0.0
        let targetBrake = settings.brakeLightsEnabled ? wantBrake : 0.0
        brakingAmount += (targetBrake - brakingAmount) * min(1.0, dt * 12.0)

        // Subtle physical body movement (squat on accel, dive on brake, lean in corners, gentle road ripple)
        let targetPitch = max(-0.032, min(0.032, -acceleration * 0.00018))
        let latAccel = sample.curvature * currentSpeed * abs(currentSpeed)
        let targetRoll = max(-0.042, min(0.042, latAccel * 0.00018))
        bodyPitch += (targetPitch - bodyPitch) * min(1.0, dt * 8.0)
        bodyRoll += (targetRoll - bodyRoll) * min(1.0, dt * 8.0)
        suspensionBob = abs(currentSpeed) > 2.0 ? sin(simTime * 11.5) * 0.007 * min(1.0, abs(currentSpeed) / 90.0) : 0.0

        // Screen-space velocity estimate for subtle motion blur
        let vx = Float(worldCenter.x - prevCenter.x)
        let vy = Float(worldCenter.y - prevCenter.y)
        let mag = hypot(vx, vy)
        if mag > 0.05 && mag < 180 {
            screenVelocity = SIMD2<Float>(vx * 0.0012, -vy * 0.0012)
        } else {
            screenVelocity *= 0.85
        }

        // Update exhaust vapor particles in car-local 3D space (stays coherent around overlay viewport)
        updateExhaustParticles(dt: dt, settings: settings, exhaustAnchor: exhaustLocalAnchor)
    }

    /// Build the 3D transform matrix placing the car cleanly inside the local overlay camera frame.
    func carModelMatrix() -> float4x4 {
        let trans = float4x4.translation(0, suspensionBob, 0)
        let yawM = float4x4.rotationY(carYaw)
        let pitchM = float4x4.rotationZ(bodyPitch)
        let rollM = float4x4.rotationX(bodyRoll)
        return trans * yawM * pitchM * rollM
    }

    /// Build exact articulated wheel transform matrix (pivot + steering + rolling spin).
    func wheelModelMatrix(carModel: float4x4, pivot: SIMD3<Float>, isFront: Bool) -> float4x4 {
        let toPivot = float4x4.translation(pivot.x, pivot.y, pivot.z)
        let steer = isFront ? float4x4.rotationY(steeringAngle) : matrix_identity_float4x4
        let spin = float4x4.rotationZ(wheelSpin)
        return carModel * toPivot * steer * spin
    }

    private func updateExhaustParticles(dt: Float, settings: GraphicsSettings, exhaustAnchor: SIMD3<Float>) {
        // Age & advect existing particles
        for i in particles.indices.reversed() {
            particles[i].age += dt
            if particles[i].age >= particles[i].lifetime {
                particles.remove(at: i)
            } else {
                // Soft curl-like gentle turbulence + slight upward warm-vapor buoyancy
                let seed = particles[i].seed
                particles[i].vel.y += 0.32 * dt
                particles[i].vel.x += sin(simTime * 5.0 + seed * 10.0) * 0.25 * dt
                particles[i].vel.z += cos(simTime * 4.3 + seed * 7.0) * 0.25 * dt
                particles[i].vel *= max(0.0, 1.0 - 2.2 * dt)
                particles[i].pos += particles[i].vel * dt
            }
        }

        guard settings.exhaustSmokeEnabled, settings.smokeOpacity > 0.005 else {
            particles.removeAll()
            return
        }

        // Low, faint emission rate; boosts subtly during acceleration!
        let accelBoost: Float = acceleration > 15.0 ? 1.75 : 1.0
        let speedFactor: Float = max(0.28, min(1.5, abs(currentSpeed) / 90.0))
        let baseRate: Float = settings.lowPowerMode ? 5.5 : 11.5
        let emitRate = baseRate * speedFactor * accelBoost
        emitAccum += dt * emitRate

        let maxParticles = settings.lowPowerMode ? 10 : 22
        let carM = carModelMatrix()
        let anchorWorld = (carM * SIMD4<Float>(exhaustAnchor.x, exhaustAnchor.y, exhaustAnchor.z, 1.0)).xyz
        let backwardDir = simd_normalize((carM * SIMD4<Float>(-1.0, 0.08, 0.0, 0.0)).xyz)

        while emitAccum >= 1.0 && particles.count < maxParticles {
            emitAccum -= 1.0
            let spreadX = (nextRand() - 0.5) * 0.14
            let spreadY = (nextRand() - 0.5) * 0.10
            let spreadZ = (nextRand() - 0.5) * 0.14
            let ejectSpeed = (1.15 + 1.35 * speedFactor) * settings.smokeTrailLength * accelBoost
            let life = max(0.22, settings.smokeLifetime * (0.85 + 0.30 * nextRand()))
            let startSize = 0.085 + 0.04 * nextRand()
            let peakAlpha = settings.smokeOpacity * (0.75 + 0.35 * nextRand()) * min(1.3, accelBoost)
            particles.append(ActiveParticle(
                pos: anchorWorld,
                vel: backwardDir * ejectSpeed + SIMD3<Float>(spreadX, spreadY + 0.12, spreadZ),
                age: 0,
                lifetime: life,
                startSize: startSize,
                peakAlpha: peakAlpha,
                seed: nextRand() * 100.0
            ))
        }
    }

    func activeParticleInstances() -> [ParticleInstance] {
        return particles.map { p in
            let t = p.age / max(0.001, p.lifetime)
            // Natural expansion + quick fade-in + smooth gradual dissipation
            let fadeIn = min(1.0, t / 0.14)
            let fadeOut = pow(1.0 - t, 1.65)
            let size = p.startSize * (1.0 + t * 2.8)
            return ParticleInstance(worldPos: p.pos, size: size, alpha: p.peakAlpha * fadeIn * fadeOut, seed: p.seed)
        }
    }
}

// MARK: - Compact Matrix Math Helpers
extension float4x4 {
    static func translation(_ x: Float, _ y: Float, _ z: Float) -> float4x4 {
        float4x4(
            SIMD4<Float>(1, 0, 0, 0),
            SIMD4<Float>(0, 1, 0, 0),
            SIMD4<Float>(0, 0, 1, 0),
            SIMD4<Float>(x, y, z, 1)
        )
    }

    static func rotationX(_ a: Float) -> float4x4 {
        let c = cos(a), s = sin(a)
        return float4x4(
            SIMD4<Float>(1, 0, 0, 0),
            SIMD4<Float>(0, c, s, 0),
            SIMD4<Float>(0, -s, c, 0),
            SIMD4<Float>(0, 0, 0, 1)
        )
    }

    static func rotationY(_ a: Float) -> float4x4 {
        let c = cos(a), s = sin(a)
        return float4x4(
            SIMD4<Float>(c, 0, -s, 0),
            SIMD4<Float>(0, 1, 0, 0),
            SIMD4<Float>(s, 0, c, 0),
            SIMD4<Float>(0, 0, 0, 1)
        )
    }

    static func rotationZ(_ a: Float) -> float4x4 {
        let c = cos(a), s = sin(a)
        return float4x4(
            SIMD4<Float>(c, s, 0, 0),
            SIMD4<Float>(-s, c, 0, 0),
            SIMD4<Float>(0, 0, 1, 0),
            SIMD4<Float>(0, 0, 0, 1)
        )
    }

    static func perspective(fovyRadians fovy: Float, aspect: Float, near: Float, far: Float) -> float4x4 {
        let y = 1.0 / tan(fovy * 0.5)
        let x = y / aspect
        let z = far / (near - far)
        return float4x4(
            SIMD4<Float>(x, 0, 0, 0),
            SIMD4<Float>(0, y, 0, 0),
            SIMD4<Float>(0, 0, z, -1),
            SIMD4<Float>(0, 0, z * near, 0)
        )
    }

    static func ortho(left: Float, right: Float, bottom: Float, top: Float, near: Float, far: Float) -> float4x4 {
        let rl = right - left
        let tb = top - bottom
        let fn = far - near
        return float4x4(
            SIMD4<Float>(2 / rl, 0, 0, 0),
            SIMD4<Float>(0, 2 / tb, 0, 0),
            SIMD4<Float>(0, 0, -1 / fn, 0),
            SIMD4<Float>(-(right + left) / rl, -(top + bottom) / tb, -near / fn, 1)
        )
    }

    static func lookAt(eye: SIMD3<Float>, target: SIMD3<Float>, up: SIMD3<Float>) -> float4x4 {
        let f = simd_normalize(target - eye)
        let s = simd_normalize(simd_cross(f, up))
        let u = simd_cross(s, f)
        return float4x4(
            SIMD4<Float>(s.x, u.x, -f.x, 0),
            SIMD4<Float>(s.y, u.y, -f.y, 0),
            SIMD4<Float>(s.z, u.z, -f.z, 0),
            SIMD4<Float>(-simd_dot(s, eye), -simd_dot(u, eye), simd_dot(f, eye), 1)
        )
    }
}

extension SIMD4 where Scalar == Float {
    var xyz: SIMD3<Float> { SIMD3<Float>(x, y, z) }
}
