import AppKit
import Foundation
import ServiceManagement

enum PaintFinish: String, CaseIterable, Codable {
    case gloss = "Gloss"
    case satin = "Satin"
    case metallic = "Metallic"
    case matte = "Matte"
}

enum RimStyle: String, CaseIterable, Codable {
    case fuchs = "Fuchs 5-Petal"
    case cup = "Cup Alloy"
    case deepDish = "Classic Dish"
}

enum RimColor: String, CaseIterable, Codable {
    case silver = "Silver"
    case black = "Black"
    case gold = "Gold"
    case gunmetal = "Gunmetal"

    var rgb: (Float, Float, Float) {
        switch self {
        case .silver:   return (0.82, 0.84, 0.87)
        case .black:    return (0.08, 0.09, 0.10)
        case .gold:     return (0.76, 0.59, 0.24)
        case .gunmetal: return (0.34, 0.37, 0.41)
        }
    }
}

enum CaliperColor: String, CaseIterable, Codable {
    case red = "Red"
    case yellow = "Yellow"
    case silver = "Silver"
    case black = "Black"
    case blue = "Blue"

    var rgb: (Float, Float, Float) {
        switch self {
        case .red:    return (0.80, 0.10, 0.09)
        case .yellow: return (0.92, 0.72, 0.10)
        case .silver: return (0.74, 0.76, 0.79)
        case .black:  return (0.10, 0.11, 0.13)
        case .blue:   return (0.18, 0.44, 0.82)
        }
    }
}

enum FollowMode: String, CaseIterable, Codable {
    case activeWindow = "Active Window"
    case activeDisplay = "Active Display"
}

enum SeasonalEffect: String, CaseIterable, Codable {
    case off = "Off"
    case auto = "Auto (Season)"
    case snow = "Snow"
    case rain = "Rain"
    case fog = "Fog"
    case sun = "Sunbeams"
    case leaves = "Autumn Leaves"
    case blossoms = "Cherry Blossoms"

    func resolved(for date: Date = Date()) -> SeasonalEffect {
        guard self == .auto else { return self }
        let month = Calendar.current.component(.month, from: date)
        switch month {
        case 12, 1, 2: return .snow
        case 3, 4, 5:  return .blossoms
        case 6, 7, 8:  return .sun
        default:       return .leaves
        }
    }
}

enum WeatherScope: String, CaseIterable, Codable {
    case activeWindow = "Active Window"
    case fullScreen = "Full Display"
}

struct PaintSwatch: Identifiable, Equatable {
    let id: String
    let name: String
    let code: String
    let red: Float
    let green: Float
    let blue: Float

    var nsColor: NSColor {
        NSColor(srgbRed: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: 1.0)
    }

    static let presets: [PaintSwatch] = [
        // Default matches user's saved baseline: Oak Green Metallic (265)!
        PaintSwatch(id: "oak_green", name: "Oak Green Metallic", code: "265", red: 0.07, green: 0.17, blue: 0.11),
        PaintSwatch(id: "steel_blue", name: "Steel Blue Metallic", code: "631", red: 0.14, green: 0.27, blue: 0.42),
        PaintSwatch(id: "minerva_blue", name: "Minerva Blue", code: "304", red: 0.09, green: 0.20, blue: 0.39),
        PaintSwatch(id: "petrol_blue", name: "Petrol Blue", code: "376", red: 0.06, green: 0.18, blue: 0.23),
        PaintSwatch(id: "silver_met", name: "Silver Metallic", code: "936", red: 0.66, green: 0.69, blue: 0.72),
        PaintSwatch(id: "guards_red", name: "Guards Red", code: "027", red: 0.66, green: 0.05, blue: 0.05),
        PaintSwatch(id: "grand_prix_white", name: "Grand Prix White", code: "908", red: 0.86, green: 0.85, blue: 0.82),
        PaintSwatch(id: "obsidian_slate", name: "Obsidian Graphite", code: "BLK", red: 0.09, green: 0.11, blue: 0.14),
    ]
}

// Legacy compatibility stubs (kept for VehicleRig compatibility)
enum DriveStyle: String, Codable { case screenPatrol, windowPerimeter }
enum ActivityMode: String, Codable { case continuous, openCode }

/// Clean, minimal, user-focused appearance & behavior settings.
/// Defaults preserve the user's exact saved visual baseline (Oak Green Metallic, 24 pt, dark tint).
final class GraphicsSettings: Codable {
    static let defaultsKey = "local.obsidian.drive79.settings.v10"
    static let legacyKeyV5 = "local.obsidian.drive79.settings.v5"

    var onChange: (() -> Void)?          // Visual appearance change -> re-bake cached sprites once!
    var onLayoutChange: (() -> Void)?    // Size/speed/offset/road/pause/follow/weather change -> zero re-bake cost!

    // Master Visibility Toggles
    var carEnabled: Bool = true          // Show / hide the Porsche overlay independently
    var weatherEnabled: Bool = true      // Master toggle for all seasonal weather effects

    // Car Appearance
    var paintR: Float = 0.07             // User's baseline: Oak Green Metallic (265)
    var paintG: Float = 0.17
    var paintB: Float = 0.11
    var paintFinish: PaintFinish = .metallic
    var rimStyle: RimStyle = .fuchs
    var rimColor: RimColor = .silver
    var caliperColor: CaliperColor = .red
    var windowTint: Float = 1.0          // User's baseline: deep smoked dark tint
    var headlightsOn: Bool = true
    var headlightBrightness: Float = 0.90 // 0.2 .. 1.6
    var headlightBeamLength: Float = 1.25 // 0.4 .. 2.5 (in car lengths ahead)
    var headlightTempK: Float = 4300     // 3000K warm halogen .. 6500K crisp white
    var taillightsOn: Bool = true
    var sideDecalEnabled: Bool = true    // Crisp un-mirrored PORSCHE side lettering

    // Lighting & Environment
    var ambientLighting: Float = 0.65    // 0.1 .. 1.5
    var lightingIntensity: Float = 1.10  // User's baseline
    var lightingDirection: Float = 28    // Degrees azimuth (-180 .. +180)
    var shadowIntensity: Float = 0.86    // User's baseline: rich defined dark shadow
    var reflectionIntensity: Float = 0.34 // User's baseline: subtle glossy reflections
    var roadLineEnabled: Bool = true     // Animated dashed white road line
    var roadLineOpacity: Float = 0.78    // 0.1 .. 1.0

    // Seasonal Effects (pure CALayer compositor, follows car direction; optional local ground brushing)
    var seasonalEffect: SeasonalEffect = .auto
    var seasonalIntensity: Float = 0.55  // 0.15 .. 1.0
    var seasonalWind: Float = 0.15       // -1.0 .. +1.0 (base wind bias)
    var weatherAccumulationEnabled: Bool = true // Capped snow drifts, puddles, leaf/petal piles
    var weatherWakeEnabled: Bool = true         // Follows car direction + slipstream wake + plowing/splashes
    var cursorBuildupEnabled: Bool = true  // Local pointer brushes ground only; no event capture
    var weatherScope: WeatherScope = .activeWindow

    // General & Window Tracking
    var followMode: FollowMode = .activeWindow
    var vehicleSize: Float = 24          // User's baseline: subtle miniature 24 pt (20..120 pt)
    var vehicleSpeed: Float = 109        // User's baseline: smooth 109 pt/s (20..220 pt/s)
    var verticalOffset: Float = 5.4      // User baseline; negative offset lowers the road (-120..120 pt)
    var playfulDriving: Bool = true       // Occasional short boost and tiny hop
    var launchAtLogin: Bool = false
    var paused: Bool = false

    // Resolved active seasonal effect (respects master weather toggle and expands .auto by month)
    var effectiveSeasonalEffect: SeasonalEffect {
        guard weatherEnabled else { return .off }
        return seasonalEffect.resolved()
    }

    // Internal compatibility properties used by VehicleRig
    var brakeLightsEnabled: Bool { true }
    var reverseMode: Bool { false }
    var exhaustSmokeEnabled: Bool { true }
    var smokeOpacity: Float { 0.11 }
    var smokeLifetime: Float { 0.50 }
    var smokeTrailLength: Float { 0.58 }
    var lowPowerMode: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }

    var paintMetallic: Float {
        switch paintFinish {
        case .gloss:    return 0.10
        case .satin:    return 0.30
        case .metallic: return 0.72
        case .matte:    return 0.04
        }
    }

    var paintRoughness: Float {
        switch paintFinish {
        case .gloss:    return 0.14
        case .satin:    return 0.34
        case .metallic: return 0.18
        case .matte:    return 0.68
        }
    }

    var clearcoatIntensity: Float {
        switch paintFinish {
        case .gloss:    return 1.25
        case .satin:    return 0.45
        case .metallic: return 1.00
        case .matte:    return 0.0
        }
    }

    enum CodingKeys: String, CodingKey {
        case carEnabled, weatherEnabled
        case paintR, paintG, paintB, paintFinish, rimStyle, rimColor, caliperColor
        case windowTint, headlightsOn, headlightBrightness, headlightBeamLength, headlightTempK, taillightsOn, sideDecalEnabled
        case ambientLighting, lightingIntensity, lightingDirection, shadowIntensity, reflectionIntensity, roadLineEnabled, roadLineOpacity
        case seasonalEffect, seasonalIntensity, seasonalWind, weatherAccumulationEnabled, weatherWakeEnabled, cursorBuildupEnabled, weatherScope
        case followMode, vehicleSize, vehicleSpeed, verticalOffset, playfulDriving, launchAtLogin, paused
    }

    init() {}

    required init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = GraphicsSettings()
        carEnabled = try c.decodeIfPresent(Bool.self, forKey: .carEnabled) ?? d.carEnabled
        weatherEnabled = try c.decodeIfPresent(Bool.self, forKey: .weatherEnabled) ?? d.weatherEnabled
        paintR = try c.decodeIfPresent(Float.self, forKey: .paintR) ?? d.paintR
        paintG = try c.decodeIfPresent(Float.self, forKey: .paintG) ?? d.paintG
        paintB = try c.decodeIfPresent(Float.self, forKey: .paintB) ?? d.paintB
        paintFinish = try c.decodeIfPresent(PaintFinish.self, forKey: .paintFinish) ?? d.paintFinish
        rimStyle = try c.decodeIfPresent(RimStyle.self, forKey: .rimStyle) ?? d.rimStyle
        rimColor = try c.decodeIfPresent(RimColor.self, forKey: .rimColor) ?? d.rimColor
        caliperColor = try c.decodeIfPresent(CaliperColor.self, forKey: .caliperColor) ?? d.caliperColor
        windowTint = try c.decodeIfPresent(Float.self, forKey: .windowTint) ?? d.windowTint
        headlightsOn = try c.decodeIfPresent(Bool.self, forKey: .headlightsOn) ?? d.headlightsOn
        headlightBrightness = try c.decodeIfPresent(Float.self, forKey: .headlightBrightness) ?? d.headlightBrightness
        headlightBeamLength = try c.decodeIfPresent(Float.self, forKey: .headlightBeamLength) ?? d.headlightBeamLength
        headlightTempK = try c.decodeIfPresent(Float.self, forKey: .headlightTempK) ?? d.headlightTempK
        taillightsOn = try c.decodeIfPresent(Bool.self, forKey: .taillightsOn) ?? d.taillightsOn
        sideDecalEnabled = try c.decodeIfPresent(Bool.self, forKey: .sideDecalEnabled) ?? d.sideDecalEnabled
        ambientLighting = try c.decodeIfPresent(Float.self, forKey: .ambientLighting) ?? d.ambientLighting
        lightingIntensity = try c.decodeIfPresent(Float.self, forKey: .lightingIntensity) ?? d.lightingIntensity
        lightingDirection = try c.decodeIfPresent(Float.self, forKey: .lightingDirection) ?? d.lightingDirection
        shadowIntensity = try c.decodeIfPresent(Float.self, forKey: .shadowIntensity) ?? d.shadowIntensity
        reflectionIntensity = try c.decodeIfPresent(Float.self, forKey: .reflectionIntensity) ?? d.reflectionIntensity
        roadLineEnabled = try c.decodeIfPresent(Bool.self, forKey: .roadLineEnabled) ?? d.roadLineEnabled
        roadLineOpacity = try c.decodeIfPresent(Float.self, forKey: .roadLineOpacity) ?? d.roadLineOpacity
        seasonalEffect = try c.decodeIfPresent(SeasonalEffect.self, forKey: .seasonalEffect) ?? d.seasonalEffect
        seasonalIntensity = Float(max(0.15, min(1.0, try c.decodeIfPresent(Float.self, forKey: .seasonalIntensity) ?? d.seasonalIntensity)))
        seasonalWind = Float(max(-1.0, min(1.0, try c.decodeIfPresent(Float.self, forKey: .seasonalWind) ?? d.seasonalWind)))
        weatherAccumulationEnabled = try c.decodeIfPresent(Bool.self, forKey: .weatherAccumulationEnabled) ?? d.weatherAccumulationEnabled
        weatherWakeEnabled = try c.decodeIfPresent(Bool.self, forKey: .weatherWakeEnabled) ?? d.weatherWakeEnabled
        cursorBuildupEnabled = try c.decodeIfPresent(Bool.self, forKey: .cursorBuildupEnabled) ?? d.cursorBuildupEnabled
        weatherScope = try c.decodeIfPresent(WeatherScope.self, forKey: .weatherScope) ?? d.weatherScope
        followMode = try c.decodeIfPresent(FollowMode.self, forKey: .followMode) ?? d.followMode
        vehicleSize = try c.decodeIfPresent(Float.self, forKey: .vehicleSize) ?? d.vehicleSize
        vehicleSpeed = try c.decodeIfPresent(Float.self, forKey: .vehicleSpeed) ?? d.vehicleSpeed
        verticalOffset = try c.decodeIfPresent(Float.self, forKey: .verticalOffset) ?? d.verticalOffset
        playfulDriving = try c.decodeIfPresent(Bool.self, forKey: .playfulDriving) ?? d.playfulDriving
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? d.launchAtLogin
        paused = try c.decodeIfPresent(Bool.self, forKey: .paused) ?? d.paused
    }

    func resetToDefaults() {
        let def = GraphicsSettings()
        carEnabled = def.carEnabled
        weatherEnabled = def.weatherEnabled
        paintR = def.paintR; paintG = def.paintG; paintB = def.paintB
        paintFinish = def.paintFinish
        rimStyle = def.rimStyle; rimColor = def.rimColor; caliperColor = def.caliperColor
        windowTint = def.windowTint
        headlightsOn = def.headlightsOn
        headlightBrightness = def.headlightBrightness
        headlightBeamLength = def.headlightBeamLength
        headlightTempK = def.headlightTempK
        taillightsOn = def.taillightsOn
        sideDecalEnabled = def.sideDecalEnabled
        ambientLighting = def.ambientLighting
        lightingIntensity = def.lightingIntensity
        lightingDirection = def.lightingDirection
        shadowIntensity = def.shadowIntensity
        reflectionIntensity = def.reflectionIntensity
        roadLineEnabled = def.roadLineEnabled
        roadLineOpacity = def.roadLineOpacity
        seasonalEffect = def.seasonalEffect
        seasonalIntensity = def.seasonalIntensity
        seasonalWind = def.seasonalWind
        weatherAccumulationEnabled = def.weatherAccumulationEnabled
        weatherWakeEnabled = def.weatherWakeEnabled
        cursorBuildupEnabled = def.cursorBuildupEnabled
        weatherScope = def.weatherScope
        followMode = def.followMode
        vehicleSize = def.vehicleSize
        vehicleSpeed = def.vehicleSpeed
        verticalOffset = def.verticalOffset
        playfulDriving = def.playfulDriving
        paused = false
        save()
        onChange?()
        onLayoutChange?()
    }

    func applyLaunchAtLogin(_ enabled: Bool) {
        launchAtLogin = enabled
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                NSLog("Obsidian Drive '79: Launch at Login update failed: \(error.localizedDescription)")
            }
        }
        save()
    }

    func headlightColorRGB() -> SIMD3<Float> {
        let t = max(0, min(1, (headlightTempK - 3000.0) / 3500.0))
        let warm = SIMD3<Float>(1.00, 0.78, 0.48)
        let cool = SIMD3<Float>(0.90, 0.95, 1.00)
        return warm * (1.0 - t) + cool * t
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
        let s = GraphicsSettings()
        if let legacyData = UserDefaults.standard.data(forKey: legacyKeyV5),
           let json = try? JSONSerialization.jsonObject(with: legacyData) as? [String: Any] {
            if let v = json["paintR"] as? Double { s.paintR = Float(v) }
            if let v = json["paintG"] as? Double { s.paintG = Float(v) }
            if let v = json["paintB"] as? Double { s.paintB = Float(v) }
            if let v = json["windowTint"] as? Double { s.windowTint = Float(v) }
            if let v = json["headlightsOn"] as? Bool { s.headlightsOn = v }
            if let v = json["sideDecalEnabled"] as? Bool { s.sideDecalEnabled = v }
            if let v = json["lightingIntensity"] as? Double { s.lightingIntensity = Float(v) }
            if let v = json["shadowIntensity"] as? Double { s.shadowIntensity = Float(v) }
            if let v = json["reflectionQuality"] as? Double { s.reflectionIntensity = Float(v) }
            if let v = json["roadLineEnabled"] as? Bool { s.roadLineEnabled = v }
            if let v = json["vehicleSize"] as? Double { s.vehicleSize = Float(max(20, min(120, v))) }
            if let v = json["vehicleSpeed"] as? Double { s.vehicleSpeed = Float(max(20, min(220, v))) }
            if let v = json["verticalOffset"] as? Double { s.verticalOffset = Float(max(-120, min(120, v))) }
            if let v = json["paused"] as? Bool { s.paused = v }
            s.save()
        }
        return s
    }

    var paintNSColor: NSColor {
        get { NSColor(srgbRed: CGFloat(paintR), green: CGFloat(paintG), blue: CGFloat(paintB), alpha: 1.0) }
        set {
            let c = newValue.usingColorSpace(.sRGB) ?? newValue
            paintR = Float(c.redComponent)
            paintG = Float(c.greenComponent)
            paintB = Float(c.blueComponent)
            save()
            onChange?()
        }
    }

    var visualSignature: String {
        return String(format: "%.3f,%.3f,%.3f,%@,%@,%@,%@,%.2f,%d,%.2f,%.0f,%d,%d,%.2f,%.2f,%.0f,%.2f,%.2f",
                      paintR, paintG, paintB,
                      paintFinish.rawValue, rimStyle.rawValue, rimColor.rawValue, caliperColor.rawValue,
                      windowTint, headlightsOn ? 1 : 0, headlightBrightness, headlightTempK,
                      taillightsOn ? 1 : 0, sideDecalEnabled ? 1 : 0,
                      ambientLighting, lightingIntensity, lightingDirection,
                      shadowIntensity, reflectionIntensity)
    }
}
