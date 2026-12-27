import AppKit
import Foundation

// MARK: - Graphics Presets
enum GraphicsPreset: String, CaseIterable, Codable {
    case low = "Low"
    case medium = "Medium"
    case high = "High"
    case ultra = "Ultra"
    case custom = "Custom"
}

enum AntiAliasingMode: String, CaseIterable, Codable {
    case off = "Off"
    case fxaa = "FXAA"
    case msaa4x = "MSAA 4x"
}

enum CameraMode: String, CaseIterable, Codable {
    case lowPerspective = "Low Perspective"
    case orthographic = "Orthographic"
}

enum ActivityMode: String, CaseIterable, Codable {
    case continuous = "Continuous Drive"
    case openCode = "OpenCode Activity"
}

// MARK: - Authentic Porsche 1979 G-Series Paint Colors
struct PaintSwatch: Identifiable, Equatable {
    let id: String
    let name: String
    let code: String
    let red: Float
    let green: Float
    let blue: Float
    let metallic: Float

    var nsColor: NSColor {
        NSColor(srgbRed: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: 1.0)
    }

    static let presets: [PaintSwatch] = [
        // Default requested: metallic steel blue (period 1970s Porsche blue-grey metallic)
        PaintSwatch(id: "steel_blue", name: "Steel Blue Metallic", code: "631", red: 0.27, green: 0.40, blue: 0.52, metallic: 0.78),
        PaintSwatch(id: "minerva_blue", name: "Minerva Blue Metallic", code: "304", red: 0.14, green: 0.28, blue: 0.47, metallic: 0.80),
        PaintSwatch(id: "petrol_blue", name: "Petrol Blue Metallic", code: "376", red: 0.09, green: 0.23, blue: 0.28, metallic: 0.82),
        PaintSwatch(id: "light_blue_met", name: "Light Blue Metallic", code: "L30T", red: 0.44, green: 0.57, blue: 0.68, metallic: 0.76),
        PaintSwatch(id: "silver_met", name: "Silver Metallic", code: "936", red: 0.70, green: 0.72, blue: 0.74, metallic: 0.88),
        PaintSwatch(id: "guards_red", name: "Guards Red", code: "027", red: 0.72, green: 0.07, blue: 0.06, metallic: 0.08),
        PaintSwatch(id: "grand_prix_white", name: "Grand Prix White", code: "908", red: 0.88, green: 0.87, blue: 0.84, metallic: 0.05),
        PaintSwatch(id: "oak_green", name: "Oak Green Metallic", code: "265", red: 0.10, green: 0.22, blue: 0.15, metallic: 0.76),
        PaintSwatch(id: "obsidian_slate", name: "Obsidian Graphite", code: "BLK", red: 0.12, green: 0.14, blue: 0.17, metallic: 0.72),
    ]
}

// MARK: - Complete User-Configurable Graphics & App Settings
final class GraphicsSettings: Codable {
    static let defaultsKey = "local.obsidian.drive79.settings.v3"
    var onChange: (() -> Void)?

    // Preset
    var preset: GraphicsPreset = .high

    // Rendering & Quality
    var targetFPS: Int = 60                     // 30, 60, 120
    var renderScale: Float = 1.0                // 0.5 .. 1.5 (relative to Retina backing)
    var textureQuality: Float = 1.0             // 0.5 .. 1.0 (mip bias / anisotropic & flake detail)
    var shadowQuality: Int = 2                  // 0=off, 1=512, 2=1024, 3=2048
    var shadowIntensity: Float = 0.52           // 0.0 .. 1.0
    var contactShadows: Bool = true
    var ambientOcclusion: Bool = true
    var ssaoEnabled: Bool = false               // High/Ultra optional screen-space AO
    var aoIntensity: Float = 0.65               // 0.0 .. 1.0
    var reflectionQuality: Float = 1.0          // 0.25 .. 1.5 (IBL intensity & specular sharpness)
    var clearcoatIntensity: Float = 1.0         // 0.0 .. 1.5
    var antiAliasing: AntiAliasingMode = .msaa4x
    var lightingIntensity: Float = 0.96         // 0.4 .. 2.0
    var exposure: Float = 0.0                   // -1.5 .. +1.5 EV
    var bloomEnabled: Bool = false
    var motionBlurEnabled: Bool = false
    var cameraMode: CameraMode = .lowPerspective
    var lowPowerMode: Bool = false

    // Exhaust Vapor Particles
    var exhaustSmokeEnabled: Bool = true
    var smokeOpacity: Float = 0.13              // ~10-15% default
    var smokeLifetime: Float = 0.58             // ~0.4-0.8s default
    var smokeTrailLength: Float = 0.70          // 0.2 .. 1.5

    // Vehicle & Driving
    var vehicleSize: Float = 128                // overlay car length in points (~90..220)
    var vehicleSpeed: Float = 92                // pt/sec
    var paintR: Float = 0.27                    // Default: Steel Blue Metallic
    var paintG: Float = 0.40
    var paintB: Float = 0.52
    var paintMetallic: Float = 0.78
    var headlightsOn: Bool = true
    var brakeLightsEnabled: Bool = true
    var reverseMode: Bool = false
    var hideWhenInactive: Bool = true
    var activityMode: ActivityMode = .continuous
    var paused: Bool = false

    enum CodingKeys: String, CodingKey {
        case preset, targetFPS, renderScale, textureQuality, shadowQuality, shadowIntensity
        case contactShadows, ambientOcclusion, ssaoEnabled, aoIntensity, reflectionQuality
        case clearcoatIntensity, antiAliasing, lightingIntensity, exposure, bloomEnabled
        case motionBlurEnabled, cameraMode, lowPowerMode
        case exhaustSmokeEnabled, smokeOpacity, smokeLifetime, smokeTrailLength
        case vehicleSize, vehicleSpeed, paintR, paintG, paintB, paintMetallic
        case headlightsOn, brakeLightsEnabled, reverseMode, hideWhenInactive, activityMode, paused
    }

    init() {}

    func apply(preset p: GraphicsPreset) {
        preset = p
        switch p {
        case .low:
            targetFPS = 30
            renderScale = 0.75
            textureQuality = 0.5
            shadowQuality = 0
            shadowIntensity = 0.35
            contactShadows = true
            ambientOcclusion = true
            ssaoEnabled = false
            aoIntensity = 0.55
            reflectionQuality = 0.45
            clearcoatIntensity = 0.4
            antiAliasing = .off
            lightingIntensity = 1.0
            exposure = 0.0
            bloomEnabled = false
            motionBlurEnabled = false
            exhaustSmokeEnabled = true
            smokeOpacity = 0.09
            smokeLifetime = 0.40
            smokeTrailLength = 0.45
            lowPowerMode = true
        case .medium:
            targetFPS = 60
            renderScale = 1.0
            textureQuality = 0.8
            shadowQuality = 1
            shadowIntensity = 0.45
            contactShadows = true
            ambientOcclusion = true
            ssaoEnabled = false
            aoIntensity = 0.62
            reflectionQuality = 0.80
            clearcoatIntensity = 0.75
            antiAliasing = .fxaa
            lightingIntensity = 1.1
            exposure = 0.0
            bloomEnabled = false
            motionBlurEnabled = false
            exhaustSmokeEnabled = true
            smokeOpacity = 0.12
            smokeLifetime = 0.50
            smokeTrailLength = 0.60
            lowPowerMode = false
        case .high:
            targetFPS = 60
            renderScale = 1.0
            textureQuality = 1.0
            shadowQuality = 2
            shadowIntensity = 0.52
            contactShadows = true
            ambientOcclusion = true
            ssaoEnabled = false
            aoIntensity = 0.68
            reflectionQuality = 1.0
            clearcoatIntensity = 1.0
            antiAliasing = .msaa4x
            lightingIntensity = 0.96
            exposure = 0.0
            bloomEnabled = false
            motionBlurEnabled = false
            exhaustSmokeEnabled = true
            smokeOpacity = 0.13
            smokeLifetime = 0.58
            smokeTrailLength = 0.70
            lowPowerMode = false
        case .ultra:
            targetFPS = 120
            renderScale = 1.25
            textureQuality = 1.0
            shadowQuality = 3
            shadowIntensity = 0.58
            contactShadows = true
            ambientOcclusion = true
            ssaoEnabled = true
            aoIntensity = 0.78
            reflectionQuality = 1.22
            clearcoatIntensity = 1.22
            antiAliasing = .msaa4x
            lightingIntensity = 1.2
            exposure = 0.05
            bloomEnabled = true
            motionBlurEnabled = true
            exhaustSmokeEnabled = true
            smokeOpacity = 0.14
            smokeLifetime = 0.68
            smokeTrailLength = 0.85
            lowPowerMode = false
        case .custom:
            break
        }
        save()
        onChange?()
    }

    func markCustom() {
        preset = .custom
        save()
        onChange?()
    }

    func effectiveFPS(isParked: Bool, systemLowPower: Bool) -> Int {
        if lowPowerMode || systemLowPower {
            return isParked ? 10 : min(targetFPS, 30)
        }
        if isParked {
            return min(targetFPS, 15)
        }
        return targetFPS
    }

    func effectiveShadowMapSize() -> Int {
        switch shadowQuality {
        case 1: return 512
        case 2: return 1024
        case 3: return 2048
        default: return 0
        }
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }

    static func load() -> GraphicsSettings {
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let s = try? JSONDecoder().decode(GraphicsSettings.self, from: data) {
            return s
        }
        return GraphicsSettings()
    }

    var paintNSColor: NSColor {
        get { NSColor(srgbRed: CGFloat(paintR), green: CGFloat(paintG), blue: CGFloat(paintB), alpha: 1.0) }
        set {
            let c = newValue.usingColorSpace(.sRGB) ?? newValue
            paintR = Float(c.redComponent)
            paintG = Float(c.greenComponent)
            paintB = Float(c.blueComponent)
            markCustom()
        }
    }
}
