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

enum DriveStyle: String, CaseIterable, Codable {
    case screenPatrol = "Screen Patrol"
    case windowPerimeter = "Window Perimeter"
}

enum RenderStyle: String, CaseIterable, Codable {
    case cartoon = "Illustrated Cartoon"
    case metal3D = "3D Metal PBR"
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
        // Default: rich deep Steel Blue Metallic tailored for miniature glossy stylized look
        PaintSwatch(id: "steel_blue", name: "Deep Steel Blue", code: "631", red: 0.14, green: 0.27, blue: 0.42, metallic: 0.68),
        PaintSwatch(id: "minerva_blue", name: "Minerva Blue Metallic", code: "304", red: 0.09, green: 0.20, blue: 0.39, metallic: 0.72),
        PaintSwatch(id: "petrol_blue", name: "Petrol Blue Metallic", code: "376", red: 0.06, green: 0.18, blue: 0.23, metallic: 0.74),
        PaintSwatch(id: "light_blue_met", name: "Light Blue Metallic", code: "L30T", red: 0.34, green: 0.48, blue: 0.61, metallic: 0.66),
        PaintSwatch(id: "silver_met", name: "Silver Metallic", code: "936", red: 0.66, green: 0.69, blue: 0.72, metallic: 0.85),
        PaintSwatch(id: "guards_red", name: "Guards Red", code: "027", red: 0.66, green: 0.05, blue: 0.05, metallic: 0.12),
        PaintSwatch(id: "grand_prix_white", name: "Grand Prix White", code: "908", red: 0.86, green: 0.85, blue: 0.82, metallic: 0.06),
        PaintSwatch(id: "oak_green", name: "Oak Green Metallic", code: "265", red: 0.07, green: 0.17, blue: 0.11, metallic: 0.70),
        PaintSwatch(id: "obsidian_slate", name: "Obsidian Graphite", code: "BLK", red: 0.09, green: 0.11, blue: 0.14, metallic: 0.68),
    ]
}

// MARK: - Complete User-Configurable Graphics & App Settings
final class GraphicsSettings: Codable {
    static let defaultsKey = "local.obsidian.drive79.settings.v5"
    var onChange: (() -> Void)?

    // Preset & Renderer Style
    var preset: GraphicsPreset = .high
    var renderStyle: RenderStyle = .cartoon     // Razor-sharp vector cartoon default (3D Metal PBR preserved!)

    // Rendering & Quality
    var targetFPS: Int = 120                    // ProMotion 120 target (auto-clamps to display native max!)
    var renderScale: Float = 1.0                // 0.5 .. 1.5 (relative to Retina backing)
    var textureQuality: Float = 1.0             // 0.5 .. 1.0
    var shadowQuality: Int = 2                  // 0=off, 1=512, 2=1024, 3=2048
    var shadowIntensity: Float = 0.86           // Darker, richer, softer cartoon shadows
    var contactShadows: Bool = true
    var ambientOcclusion: Bool = true
    var ssaoEnabled: Bool = false
    var aoIntensity: Float = 0.76
    var reflectionQuality: Float = 0.72
    var clearcoatIntensity: Float = 1.15
    var antiAliasing: AntiAliasingMode = .msaa4x
    var lightingIntensity: Float = 0.94
    var exposure: Float = -0.05
    var bloomEnabled: Bool = false
    var motionBlurEnabled: Bool = false
    var cameraMode: CameraMode = .lowPerspective
    var lowPowerMode: Bool = false
    var sideDecalEnabled: Bool = true           // Classic PORSCHE side lettering decal
    var stylizedLook: Bool = true
    var windowTint: Float = 0.88                // Dark sleek tinted glass (0.2..1.0)
    var roadLineEnabled: Bool = true            // Minimal animated fading white road line!

    // Exhaust Vapor Particles
    var exhaustSmokeEnabled: Bool = true
    var smokeOpacity: Float = 0.13              // ~10-15% subtle vapor
    var smokeLifetime: Float = 0.52
    var smokeTrailLength: Float = 0.62

    // Vehicle & Positioning
    var vehicleSize: Float = 38                 // ~50% smaller miniature accessory (24..140 pt!)
    var verticalOffset: Float = 4               // Distance above visible bottom edge / Dock (-6..120 pt)
    var vehicleSpeed: Float = 96                // pt/sec smooth desktop cruise
    var paintR: Float = 0.14                    // Deep Steel Blue Metallic
    var paintG: Float = 0.27
    var paintB: Float = 0.42
    var paintMetallic: Float = 0.68
    var headlightsOn: Bool = true
    var brakeLightsEnabled: Bool = true
    var reverseMode: Bool = false
    var hideWhenInactive: Bool = false          // Visible across desktop patrol by default
    var activityMode: ActivityMode = .continuous
    var driveStyle: DriveStyle = .screenPatrol  // Horizontal back-and-forth w/ bouncy edge turnaround!
    var paused: Bool = false

    enum CodingKeys: String, CodingKey {
        case preset, renderStyle, targetFPS, renderScale, textureQuality, shadowQuality, shadowIntensity
        case contactShadows, ambientOcclusion, ssaoEnabled, aoIntensity, reflectionQuality
        case clearcoatIntensity, antiAliasing, lightingIntensity, exposure, bloomEnabled
        case motionBlurEnabled, cameraMode, lowPowerMode, sideDecalEnabled, stylizedLook, windowTint, roadLineEnabled
        case exhaustSmokeEnabled, smokeOpacity, smokeLifetime, smokeTrailLength
        case vehicleSize, verticalOffset, vehicleSpeed, paintR, paintG, paintB, paintMetallic
        case headlightsOn, brakeLightsEnabled, reverseMode, hideWhenInactive, activityMode, driveStyle, paused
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
            targetFPS = 120
            renderScale = 1.0
            textureQuality = 1.0
            shadowQuality = 2
            shadowIntensity = 0.80
            contactShadows = true
            ambientOcclusion = true
            ssaoEnabled = false
            aoIntensity = 0.76
            reflectionQuality = 0.72
            clearcoatIntensity = 1.15
            antiAliasing = .msaa4x
            lightingIntensity = 0.94
            exposure = -0.05
            bloomEnabled = false
            motionBlurEnabled = false
            exhaustSmokeEnabled = true
            smokeOpacity = 0.13
            smokeLifetime = 0.52
            smokeTrailLength = 0.62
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

    func effectiveFPS(isParked: Bool, systemLowPower: Bool, displayMaxFPS: Int = 120) -> Int {
        let cap = max(30, min(targetFPS, displayMaxFPS))
        if lowPowerMode || systemLowPower {
            return isParked ? 10 : min(cap, 30)
        }
        if isParked {
            return min(cap, 15)
        }
        return cap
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
