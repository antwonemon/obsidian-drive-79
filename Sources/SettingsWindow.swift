import AppKit
import SwiftUI

/// Native Obsidian Graphite Blue Graphics Settings Window.
/// Every single control genuinely drives the live Metal PBR renderer and persists across updates!
final class SettingsWindowController: NSWindowController {
    init(settings: GraphicsSettings) {
        let vm = SettingsViewModel(settings: settings)
        let rootView = SettingsRootView(vm: vm)
        let hosting = NSHostingController(rootView: rootView)
        let window = NSWindow(contentViewController: hosting)
        window.title = "Obsidian Drive '79 — Graphics & Controls"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.setContentSize(NSSize(width: 560, height: 640))
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(srgbRed: 0.086, green: 0.098, blue: 0.122, alpha: 1.0)
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }
}

final class SettingsViewModel: ObservableObject {
    let settings: GraphicsSettings
    @Published var revision: Int = 0

    init(settings: GraphicsSettings) {
        self.settings = settings
    }

    func update(_ block: (GraphicsSettings) -> Void, markCustom: Bool = true) {
        block(settings)
        if markCustom {
            settings.markCustom()
        } else {
            settings.save()
            settings.onChange?()
        }
        revision += 1
    }

    func applyPreset(_ p: GraphicsPreset) {
        settings.apply(preset: p)
        revision += 1
    }
}

struct SettingsRootView: View {
    @ObservedObject var vm: SettingsViewModel

    private let bg = Color(red: 0.086, green: 0.098, blue: 0.122)
    private let card = Color(red: 0.118, green: 0.137, blue: 0.169)
    private let border = Color(red: 0.20, green: 0.23, blue: 0.28)
    private let accent = Color(red: 0.36, green: 0.51, blue: 0.65)
    private let textMuted = Color(red: 0.60, green: 0.65, blue: 0.72)

    var body: some View {
        let _ = vm.revision
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                headerSection
                presetsCard
                renderCard
                materialsAndLightingCard
                postProcessCard
                exhaustCard
                vehicleAndBehaviorCard
            }
            .padding(18)
        }
        .background(bg)
        .frame(width: 560, height: 640)
        .preferredColorScheme(.dark)
    }

    private var headerSection: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Obsidian Drive '79")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)
                Text("1979 Porsche 911 SC Coupé • Real-Time Metal PBR Renderer")
                    .font(.system(size: 11.5))
                    .foregroundColor(textMuted)
            }
            Spacer()
            Text(vm.settings.preset.rawValue.uppercased())
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundColor(accent)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(accent.opacity(0.14))
                .cornerRadius(6)
        }
    }

    private var presetsCard: some View {
        cardBox(title: "Style & Presets") {
            HStack {
                Text("Renderer Style").font(.system(size: 12)).foregroundColor(.white.opacity(0.9))
                Spacer()
                Picker("", selection: binding(\.renderStyle)) {
                    ForEach(RenderStyle.allCases, id: \.self) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 260)
            }
            HStack(spacing: 8) {
                ForEach([GraphicsPreset.low, .medium, .high, .ultra], id: \.self) { p in
                    let active = vm.settings.preset == p
                    Button(action: { vm.applyPreset(p) }) {
                        Text(p.rawValue)
                            .font(.system(size: 12, weight: active ? .semibold : .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(active ? accent.opacity(0.28) : Color.white.opacity(0.04))
                            .foregroundColor(active ? .white : textMuted)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? accent : border, lineWidth: 1))
                            .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 16) {
                Toggle("Low-Power Mode", isOn: binding(\.lowPowerMode))
                Spacer()
                Picker("Frame Rate", selection: binding(\.targetFPS)) {
                    Text("30 FPS").tag(30)
                    Text("60 FPS").tag(60)
                    Text("120 FPS").tag(120)
                }
                .pickerStyle(.segmented)
                .frame(width: 210)
            }
            .padding(.top, 4)
        }
    }

    private var renderCard: some View {
        cardBox(title: "Rendering & Shadows") {
            sliderRow("Render Resolution", value: binding(\.renderScale), range: 0.5...1.5, format: "%.2f×")
            sliderRow("Texture & Flake Detail", value: binding(\.textureQuality), range: 0.5...1.0, format: "%.0f%%", scale: 100)
            HStack {
                Text("Shadow Resolution").font(.system(size: 12)).foregroundColor(.white.opacity(0.9))
                Spacer()
                Picker("", selection: binding(\.shadowQuality)) {
                    Text("Off").tag(0)
                    Text("512").tag(1)
                    Text("1024").tag(2)
                    Text("2048").tag(3)
                }
                .pickerStyle(.segmented)
                .frame(width: 230)
            }
            sliderRow("Shadow Intensity", value: binding(\.shadowIntensity), range: 0...1.0, format: "%.0f%%", scale: 100)
            HStack(spacing: 20) {
                Toggle("Contact Shadows", isOn: binding(\.contactShadows))
                Toggle("Baked AO", isOn: binding(\.ambientOcclusion))
                Toggle("Screen-Space AO", isOn: binding(\.ssaoEnabled))
            }
            sliderRow("AO Intensity", value: binding(\.aoIntensity), range: 0...1.0, format: "%.0f%%", scale: 100)
        }
    }

    private var materialsAndLightingCard: some View {
        cardBox(title: "Paint, Reflections & Lighting") {
            HStack(spacing: 6) {
                Text("Paint Color").font(.system(size: 12)).foregroundColor(.white.opacity(0.9))
                Spacer()
                ForEach(PaintSwatch.presets) { sw in
                    let isSel = abs(vm.settings.paintR - sw.red) < 0.02 && abs(vm.settings.paintG - sw.green) < 0.02 && abs(vm.settings.paintB - sw.blue) < 0.02
                    Button(action: {
                        vm.update({ s in
                            s.paintR = sw.red; s.paintG = sw.green; s.paintB = sw.blue; s.paintMetallic = sw.metallic
                        }, markCustom: false)
                    }) {
                        Circle()
                            .fill(Color(nsColor: sw.nsColor))
                            .frame(width: 18, height: 18)
                            .overlay(Circle().stroke(isSel ? Color.white : border, lineWidth: isSel ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                    .help("\(sw.name) (\(sw.code))")
                }
            }
            sliderRow("Metallic Flake", value: binding(\.paintMetallic), range: 0...1.0, format: "%.0f%%", scale: 100)
            sliderRow("Window Tint", value: binding(\.windowTint), range: 0.2...1.0, format: "%.0f%%", scale: 100)
            HStack(spacing: 20) {
                Toggle("PORSCHE Side Decal", isOn: binding(\.sideDecalEnabled))
                Toggle("Playful Stylized Look", isOn: binding(\.stylizedLook))
            }
            sliderRow("Clearcoat Intensity", value: binding(\.clearcoatIntensity), range: 0...1.5, format: "%.0f%%", scale: 100)
            sliderRow("Reflection Quality", value: binding(\.reflectionQuality), range: 0.25...1.5, format: "%.0f%%", scale: 100)
            sliderRow("Lighting Intensity", value: binding(\.lightingIntensity), range: 0.4...2.0, format: "%.2f")
            sliderRow("Exposure", value: binding(\.exposure), range: -1.5...1.5, format: "%+.2f EV")
        }
    }

    private var postProcessCard: some View {
        cardBox(title: "Antialiasing, Post-Processing & Camera") {
            HStack {
                Text("Antialiasing").font(.system(size: 12)).foregroundColor(.white.opacity(0.9))
                Spacer()
                Picker("", selection: binding(\.antiAliasing)) {
                    ForEach(AntiAliasingMode.allCases, id: \.self) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
            }
            HStack {
                Text("Camera").font(.system(size: 12)).foregroundColor(.white.opacity(0.9))
                Spacer()
                Picker("", selection: binding(\.cameraMode)) {
                    ForEach(CameraMode.allCases, id: \.self) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 250)
            }
            HStack(spacing: 24) {
                Toggle("Subtle Bloom", isOn: binding(\.bloomEnabled))
                Toggle("Motion Blur", isOn: binding(\.motionBlurEnabled))
            }
        }
    }

    private var exhaustCard: some View {
        cardBox(title: "Exhaust Vapor Particles") {
            Toggle("Enable Exhaust Vapor", isOn: binding(\.exhaustSmokeEnabled))
            sliderRow("Vapor Opacity", value: binding(\.smokeOpacity), range: 0...0.35, format: "%.0f%%", scale: 100)
            sliderRow("Particle Lifetime", value: binding(\.smokeLifetime), range: 0.2...1.2, format: "%.2f s")
            sliderRow("Trail Length", value: binding(\.smokeTrailLength), range: 0.2...1.5, format: "%.2f×")
        }
    }

    private var vehicleAndBehaviorCard: some View {
        cardBox(title: "Vehicle & OpenCode Integration") {
            HStack {
                Text("Driving Style").font(.system(size: 12)).foregroundColor(.white.opacity(0.9))
                Spacer()
                Picker("", selection: binding(\.driveStyle)) {
                    ForEach(DriveStyle.allCases, id: \.self) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 240)
            }
            sliderRow("Vehicle Size", value: binding(\.vehicleSize), range: 24...140, format: "%.0f pt")
            sliderRow("Vertical Offset", value: binding(\.verticalOffset), range: -6...120, format: "%.0f pt")
            sliderRow("Driving Speed", value: binding(\.vehicleSpeed), range: 20...240, format: "%.0f pt/s")
            HStack(spacing: 18) {
                Toggle("Animated Road Line", isOn: binding(\.roadLineEnabled))
                Toggle("Headlights", isOn: binding(\.headlightsOn))
                Toggle("Brake Lights", isOn: binding(\.brakeLightsEnabled))
            }
            HStack(spacing: 20) {
                Toggle("Reverse Gear", isOn: binding(\.reverseMode))
                Toggle("Hide When Inactive", isOn: binding(\.hideWhenInactive))
                Spacer()
                Picker("Drive Mode", selection: binding(\.activityMode)) {
                    ForEach(ActivityMode.allCases, id: \.self) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .frame(width: 200)
            }
        }
    }

    private func cardBox<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(accent)
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(border, lineWidth: 1))
        .cornerRadius(8)
    }

    private func sliderRow(_ label: String, value: Binding<Float>, range: ClosedRange<Float>, format: String, scale: Float = 1.0) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.9))
                .frame(width: 155, alignment: .leading)
            Slider(value: Binding(
                get: { Double(value.wrappedValue) },
                set: { value.wrappedValue = Float($0) }
            ), in: Double(range.lowerBound)...Double(range.upperBound))
            .tint(accent)
            Text(String(format: format, value.wrappedValue * scale))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(textMuted)
                .frame(width: 62, alignment: .trailing)
        }
    }

    private func binding<T>(_ kp: ReferenceWritableKeyPath<GraphicsSettings, T>) -> Binding<T> {
        Binding(
            get: { vm.settings[keyPath: kp] },
            set: { val in vm.update { $0[keyPath: kp] = val } }
        )
    }
}
