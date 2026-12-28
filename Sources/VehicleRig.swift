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

enum TurnaroundPhase: String {
    case driving
    case bumpSquash
    case hopSpin
    case landBounce
}

/// Complete delta-time-based 3D kinematic vehicle rig.
/// Supports BOTH:
///  - Screen Patrol (default): horizontal back-and-forth across the monitor with playful edge bump ->
///    suspension squash -> cartoon hop -> midair 180° turnaround -> damped landing bounce -> smooth acceleration!
///  - Window Perimeter: smooth rounded-corner orbit around the active VS Code window.
final class VehicleRig {
    // Shared state
    var distance: CGFloat = 0
    var currentSpeed: Float = 0           // pt/sec (signed by travel direction)
    var acceleration: Float = 0           // pt/sec^2
    var steeringAngle: Float = 0          // radians (front wheels)
    var wheelSpin: Float = 0              // radians
    var carYaw: Float = 0                 // radians in 3D overlay view (+X nose -> 0 = right, π = left)
    var bodyPitch: Float = 0              // nose dive on braking/bump, squat on accel
    var bodyRoll: Float = 0               // lean outward on turns
    var suspensionBob: Float = 0          // subtle road ripple & squash dip
    var hopHeight: Float = 0              // vertical cartoon hop height in car-local meters (0..1.45)
    var squashY: Float = 1.0              // vertical squash & stretch scale
    var stretchXZ: Float = 1.0            // volume-preserving horizontal squash & stretch
    var brakingAmount: Float = 0          // 0..1 brake light intensity
    var isParked: Bool = false
    var screenVelocity = SIMD2<Float>(0, 0)
    var simTime: Float = 0

    // Horizontal Screen Patrol & playful edge turnaround state
    var patrolX: CGFloat = 240
    var patrolInitialized: Bool = false
    var patrolDirection: Float = 1.0      // +1 moving right, -1 moving left
    var turnaroundPhase: TurnaroundPhase = .driving
    var phaseTime: Float = 0
    private var spinStartYaw: Float = 0
    private var spinTargetYaw: Float = 0
    private var bumpEdgeX: CGFloat = 0
    private var playfulCountdown: Float = 18
    private var playfulTime: Float = 0
    private var playfulHop = false
    private var playfulEvents = 0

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

    private func easeInOutCubic(_ t: Float) -> Float {
        let x = max(0, min(1, t))
        return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }

    private func easeOutQuad(_ t: Float) -> Float {
        let x = max(0, min(1, t))
        return 1 - (1 - x) * (1 - x)
    }

    static func patrolLimits(in frame: CGRect, vehicleSize: Float) -> (minX: CGFloat, maxX: CGFloat) {
        let margin = min(CGFloat(max(30, vehicleSize * 0.72)), max(0, (frame.width - 40) * 0.5))
        return (frame.minX + margin, frame.maxX - margin)
    }

    // Rebase a patrol after a window/Space changes. A hop must not reuse
    // the old window's bumpEdgeX, which could put the sprite off-screen.
    func rebasePatrol(to frame: CGRect, settings: GraphicsSettings, resetTurn: Bool) {
        let limits = Self.patrolLimits(in: frame, vehicleSize: settings.vehicleSize)
        if !patrolInitialized || patrolX < limits.minX || patrolX > limits.maxX {
            patrolX = limits.minX + (limits.maxX - limits.minX) * 0.30
            patrolInitialized = true
        }
        if resetTurn {
            playfulTime = 0
            playfulCountdown = max(playfulCountdown, 8)
            hopHeight = 0
        }
        if resetTurn && turnaroundPhase != .driving {
            turnaroundPhase = .driving
            phaseTime = 0
            hopHeight = 0
            squashY = 1
            stretchXZ = 1
            suspensionBob = 0
            bodyPitch = 0
            bodyRoll = 0
            carYaw = patrolDirection > 0 ? 0 : Float.pi
            currentSpeed = 0
        }
        worldCenter = CGPoint(x: patrolX, y: frame.minY + CGFloat(settings.verticalOffset))
        prevCenter = worldCenter
    }

    /// Update horizontal desktop patrol with playful bump -> suspension squash -> cartoon hop -> midair 180° flip -> bounce landing!
    func updatePatrol(dt rawDT: Float, screenVisibleFrame: CGRect, shouldDrive: Bool, settings: GraphicsSettings, exhaustLocalAnchor: SIMD3<Float>) {
        let dt = min(max(rawDT, 0.0005), 0.05)
        simTime += dt

        let limits = Self.patrolLimits(in: screenVisibleFrame, vehicleSize: settings.vehicleSize)
        let minX = limits.minX
        let maxX = limits.maxX
        // Sit snugly right near the bottom edge (above Dock when visible, bezel when auto-hidden!)
        let baselineY = screenVisibleFrame.minY + CGFloat(settings.verticalOffset)

        if !patrolInitialized {
            patrolX = minX + (maxX - minX) * 0.30
            patrolDirection = 1.0
            carYaw = 0.0
            worldCenter = CGPoint(x: patrolX, y: baselineY)
            patrolInitialized = true
        }
        // Keep safely clamped on display resize/change without teleporting mid-flight
        patrolX = min(max(patrolX, minX), maxX)
        prevCenter = worldCenter
        prevYaw = carYaw

        let ptPerMeter = max(10.0, settings.vehicleSize / 4.30)
        let wheelRadiusPt = 0.320 * ptPerMeter

        switch turnaroundPhase {
        case .driving:
            hopHeight = 0.0
            squashY += (1.0 - squashY) * min(1.0, dt * 14.0)
            stretchXZ += (1.0 - stretchXZ) * min(1.0, dt * 14.0)
            steeringAngle += (0.0 - steeringAngle) * min(1.0, dt * 12.0)

            let distToEdge = Float(patrolDirection > 0 ? (maxX - patrolX) : (patrolX - minX))
            // Infrequent small bursts, only when there is ample clear road ahead.
            let playfulAllowed = shouldDrive && settings.playfulDriving && !settings.lowPowerMode
            if !playfulAllowed {
                playfulTime = 0
                playfulCountdown = max(8, playfulCountdown)
            } else if playfulTime > 0 {
                playfulTime = max(0, playfulTime - dt)
            } else {
                playfulCountdown -= dt
                if playfulCountdown <= 0 && distToEdge > max(150, settings.vehicleSpeed * 1.7) {
                    playfulTime = 1.25
                    playfulEvents += 1
                    playfulHop = playfulEvents % 2 == 1
                    playfulCountdown = 22 + Float(playfulEvents % 3) * 5
                }
            }
            if distToEdge < max(65, settings.vehicleSpeed * 0.55) { playfulTime = 0 }
            let playfulProgress = 1 - playfulTime / 1.25
            let burst = playfulTime > 0 ? sin(playfulProgress * Float.pi) : 0
            let cruiseMag = shouldDrive ? settings.vehicleSpeed * (1 + 0.27 * burst) : 0.0
            // Ease down smoothly as we approach either monitor edge (anticipation before bump!)
            let slowZone: Float = max(48.0, settings.vehicleSpeed * 0.45)
            let edgeFactor: Float = (shouldDrive && distToEdge < slowZone) ? max(0.38, distToEdge / slowZone) : 1.0
            let desiredVel = cruiseMag * edgeFactor * patrolDirection

            let accelRate: Float = abs(desiredVel) > abs(currentSpeed) ? 140.0 : 195.0
            let prevSpeed = currentSpeed
            let diff = desiredVel - currentSpeed
            let step = accelRate * dt
            if abs(diff) <= step {
                currentSpeed = desiredVel
            } else {
                currentSpeed += (diff > 0 ? 1 : -1) * step
            }
            acceleration = (currentSpeed - prevSpeed) / dt
            isParked = (abs(currentSpeed) < 1.0 && !shouldDrive)

            patrolX += CGFloat(currentSpeed * dt)
            wheelSpin -= (abs(currentSpeed) * dt) / wheelRadiusPt

            let targetYaw: Float = patrolDirection > 0 ? 0.0 : Float.pi
            carYaw = wrapAngle(carYaw + wrapAngle(targetYaw - carYaw) * min(1.0, dt * 14.0))

            let decel = (patrolDirection * acceleration) < -18.0
            let targetBrake: Float = settings.brakeLightsEnabled && (decel || isParked) ? (decel ? 0.9 : 0.45) : 0.0
            brakingAmount += (targetBrake - brakingAmount) * min(1.0, dt * 14.0)

            let targetPitch = max(-0.045, min(0.045, -patrolDirection * acceleration * 0.00024))
            bodyPitch += (targetPitch - bodyPitch) * min(1.0, dt * 10.0)
            bodyRoll += (0.0 - bodyRoll) * min(1.0, dt * 10.0)
            suspensionBob = abs(currentSpeed) > 2.0 ? sin(simTime * 13.5) * 0.016 * min(1.0, abs(currentSpeed) / 90.0) : 0.0

            if playfulTime > 0 && playfulHop {
                let t = max(0, min(1, (playfulProgress - 0.24) / 0.57))
                let arc = sin(t * Float.pi)
                hopHeight = 0.62 * arc
                bodyPitch += 0.12 * sin(t * Float.pi * 2)
            }

            // Check edge arrival -> initiate playful cartoon turnaround!
            if shouldDrive && patrolDirection > 0 && patrolX >= maxX {
                patrolX = maxX
                bumpEdgeX = maxX
                turnaroundPhase = .bumpSquash
                phaseTime = 0
                spinStartYaw = 0.0
                spinTargetYaw = Float.pi
            } else if shouldDrive && patrolDirection < 0 && patrolX <= minX {
                patrolX = minX
                bumpEdgeX = minX
                turnaroundPhase = .bumpSquash
                phaseTime = 0
                spinStartYaw = Float.pi
                spinTargetYaw = 2.0 * Float.pi
            }

        case .bumpSquash:
            // Step 1: Gentle comical edge bump & subtle suspension compression (non-distracting!)
            phaseTime += dt
            let dur: Float = 0.14
            let t = min(1.0, phaseTime / dur)
            let s = sin(t * Float.pi)
            currentSpeed = 0
            acceleration = 0
            isParked = false
            hopHeight = 0.0
            squashY = 1.0 - 0.18 * s
            stretchXZ = 1.0 + 0.11 * s
            suspensionBob = -0.07 * s
            bodyPitch = -0.08 * s * patrolDirection
            brakingAmount = settings.brakeLightsEnabled ? 1.0 : 0.0
            patrolX = bumpEdgeX + CGFloat(sin(t * Float.pi) * 3.0 * patrolDirection)
            if phaseTime >= dur {
                turnaroundPhase = .hopSpin
                phaseTime = 0
            }

        case .hopSpin:
            // Step 2 & 3: Charming restrained cartoon hop + smooth midair 180° turnaround!
            phaseTime += dt
            let dur: Float = 0.44
            let t = min(1.0, phaseTime / dur)
            let hopArc = sin(t * Float.pi)
            hopHeight = 0.92 * hopArc
            let inwardOffset: CGFloat = CGFloat(easeOutQuad(t) * 14.0)
            patrolX = bumpEdgeX - CGFloat(patrolDirection) * inwardOffset

            let stretchCurve = cos(t * Float.pi * 2.0) * 0.065
            squashY = 1.0 + stretchCurve + 0.03 * hopArc
            stretchXZ = 1.0 - (stretchCurve * 0.52)
            suspensionBob = 0.0
            let spinT = easeInOutCubic(t)
            carYaw = wrapAngle(spinStartYaw + (spinTargetYaw - spinStartYaw) * spinT)
            bodyPitch = sin(t * Float.pi * 2.0) * 0.075
            bodyRoll = sin(t * Float.pi) * 0.055 * patrolDirection
            wheelSpin -= dt * 6.0
            brakingAmount = 0.0

            if phaseTime >= dur {
                turnaroundPhase = .landBounce
                phaseTime = 0
                hopHeight = 0.0
                patrolDirection = -patrolDirection
                carYaw = patrolDirection > 0 ? 0.0 : Float.pi
            }

        case .landBounce:
            // Step 4: Gentle damped cartoon suspension bounce landing!
            phaseTime += dt
            let dur: Float = 0.26
            let t = min(1.0, phaseTime / dur)
            let decay = exp(-t * 5.6)
            let osc = sin(t * Float.pi * 3.0)
            hopHeight = 0.0
            squashY = 1.0 - 0.14 * osc * decay
            stretchXZ = 1.0 + 0.08 * osc * decay
            suspensionBob = -0.065 * osc * decay
            bodyPitch = 0.045 * osc * decay
            bodyRoll = 0.0
            let accelBlend = easeOutQuad(max(0.0, (t - 0.30) / 0.70))
            currentSpeed = shouldDrive ? settings.vehicleSpeed * 0.45 * accelBlend * patrolDirection : 0
            patrolX += CGFloat(currentSpeed * dt)
            wheelSpin -= (abs(currentSpeed) * dt) / wheelRadiusPt
            brakingAmount = settings.brakeLightsEnabled ? 0.25 * (1.0 - t) : 0.0

            if phaseTime >= dur {
                turnaroundPhase = .driving
                phaseTime = 0
                squashY = 1.0
                stretchXZ = 1.0
                suspensionBob = 0.0
                bodyPitch = 0.0
            }
        }

        // Clamp again after the turnaround phases, which set patrolX directly.
        patrolX = min(max(patrolX, minX), maxX)
        worldCenter = CGPoint(x: patrolX, y: baselineY)

        // Screen-space velocity estimate for subtle motion blur
        let vx = Float(worldCenter.x - prevCenter.x)
        let vy = Float(worldCenter.y - prevCenter.y)
        let mag = hypot(vx, vy)
        if mag > 0.05 && mag < 180 {
            screenVelocity = SIMD2<Float>(vx * 0.0014, -vy * 0.0014)
        } else {
            screenVelocity *= 0.82
        }

        updateExhaustParticles(dt: dt, settings: settings, exhaustAnchor: exhaustLocalAnchor)
    }
    func update(dt rawDT: Float, targetRect: CGRect, shouldDrive: Bool, settings: GraphicsSettings, exhaustLocalAnchor: SIMD3<Float>) {
        let dt = min(max(rawDT, 0.001), 0.08)
        hopHeight = 0.0
        squashY = 1.0
        stretchXZ = 1.0
        turnaroundPhase = .driving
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

    /// Build the 3D transform matrix placing the car cleanly inside the local overlay camera frame
    /// (supports playful hopHeight, squash & stretch, suspension bounce, pitch, roll & yaw!).
    func carModelMatrix() -> float4x4 {
        let trans = float4x4.translation(0, suspensionBob + hopHeight, 0)
        let yawM = float4x4.rotationY(carYaw)
        let pitchM = float4x4.rotationZ(bodyPitch)
        let rollM = float4x4.rotationX(bodyRoll)
        let scaleM = float4x4.scale(stretchXZ, squashY, stretchXZ)
        return trans * yawM * pitchM * rollM * scaleM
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
    static func scale(_ x: Float, _ y: Float, _ z: Float) -> float4x4 {
        float4x4(
            SIMD4<Float>(x, 0, 0, 0),
            SIMD4<Float>(0, y, 0, 0),
            SIMD4<Float>(0, 0, z, 0),
            SIMD4<Float>(0, 0, 0, 1)
        )
    }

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
