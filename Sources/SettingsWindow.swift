import AppKit
import SwiftUI

/// Clean, minimal, native macOS customization settings for Obsidian Drive '79.
/// Includes independent master toggles for Car, Weather, Ground Buildup, and Car Interaction.
final class SettingsWindowController: NSWindowController {
    init(settings: GraphicsSettings) {
        let vm = SettingsViewModel(settings: settings)
        let hosting = NSHostingController(rootView: SettingsRootView(vm: vm))
        let win = NSWindow(contentViewController: hosting)
        win.title = "Obsidian Drive '79"
        win.styleMask = [.titled, .closable, .miniaturizable]
        win.setContentSize(NSSize(width: 440, height: 690))
        win.appearance = NSAppearance(named: .darkAqua)
        win.isReleasedWhenClosed = false
        win.center()
        super.init(window: win)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }
}

final class SettingsViewModel: ObservableObject {
    let settings: GraphicsSettings
    @Published var revision: Int = 0

    init(settings: GraphicsSettings) { self.settings = settings }

    func updateVisual(_ block: (GraphicsSettings) -> Void) {
        block(settings)
        settings.save()
        settings.onChange?()
        revision += 1
    }

    func updateLayout(_ block: (GraphicsSettings) -> Void) {
        block(settings)
        settings.save()
        settings.onLayoutChange?()
        revision += 1
    }

    func reset() {
        settings.resetToDefaults()
        revision += 1
    }
}

struct SettingsRootView: View {
    @ObservedObject var vm: SettingsViewModel
    private let accent = Color(red: 0.36, green: 0.56, blue: 0.72)

    var body: some View {
        let _ = vm.revision
        Form {
            Section("Car Appearance") {
                Toggle("Enable Porsche Car", isOn: layoutBinding(\.carEnabled))

                if vm.settings.carEnabled {
                    HStack(spacing: 8) {
                        Text("Exterior Paint")
                        Spacer()
                        ForEach(PaintSwatch.presets) { sw in
                            let sel = abs(vm.settings.paintR - sw.red) < 0.02 && abs(vm.settings.paintG - sw.green) < 0.02 && abs(vm.settings.paintB - sw.blue) < 0.02
                            Button(action: {
                                vm.updateVisual { s in s.paintR = sw.red; s.paintG = sw.green; s.paintB = sw.blue }
                            }) {
                                Circle()
                                    .fill(Color(nsColor: sw.nsColor))
                                    .frame(width: 17, height: 17)
                                    .overlay(Circle().stroke(sel ? Color.white : Color.gray.opacity(0.4), lineWidth: sel ? 2 : 0.8))
                            }
                            .buttonStyle(.plain)
                            .help(sw.name)
                        }
                        ColorPicker("", selection: Binding(
                            get: { Color(nsColor: vm.settings.paintNSColor) },
                            set: { newC in
                                if let ns = NSColor(newC).usingColorSpace(.sRGB) {
                                    vm.updateVisual { s in
                                        s.paintR = Float(ns.redComponent)
                                        s.paintG = Float(ns.greenComponent)
                                        s.paintB = Float(ns.blueComponent)
                                    }
                                }
                            }
                        ), supportsOpacity: false)
                        .labelsHidden()
                        .frame(width: 24)
                    }

                    Picker("Paint Finish", selection: visualBinding(\.paintFinish)) {
                        ForEach(PaintFinish.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    Picker("Rim Style", selection: visualBinding(\.rimStyle)) {
                        ForEach(RimStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }

                    Picker("Rim Color", selection: visualBinding(\.rimColor)) {
                        ForEach(RimColor.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    Picker("Brake Caliper", selection: visualBinding(\.caliperColor)) {
                        ForEach(CaliperColor.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    sliderRow("Window Tint", visualBinding(\.windowTint), 0.2...1.0, "%.0f%%", 100)
                    Toggle("PORSCHE Side Lettering", isOn: visualBinding(\.sideDecalEnabled))
                    Toggle("Headlights", isOn: visualBinding(\.headlightsOn))
                    if vm.settings.headlightsOn {
                        sliderRow("Headlight Brightness", layoutBinding(\.headlightBrightness), 0.2...1.6, "%.0f%%", 100)
                        sliderRow("Beam Length", layoutBinding(\.headlightBeamLength), 0.4...2.5, "%.2f×", 1)
                        sliderRow("Color Temperature", visualBinding(\.headlightTempK), 3000...6500, "%.0f K", 1)
                    }
                    Toggle("Taillights", isOn: visualBinding(\.taillightsOn))
                }
            }

            Section("Lighting & Environment") {
                sliderRow("Ambient Lighting", visualBinding(\.ambientLighting), 0.1...1.5, "%.0f%%", 100)
                sliderRow("Lighting Intensity", visualBinding(\.lightingIntensity), 0.4...1.8, "%.0f%%", 100)
                sliderRow("Lighting Direction", visualBinding(\.lightingDirection), -180...180, "%.0f°", 1)
                sliderRow("Shadow Intensity", visualBinding(\.shadowIntensity), 0.0...1.0, "%.0f%%", 100)
                sliderRow("Reflection Intensity", visualBinding(\.reflectionIntensity), 0.0...1.2, "%.0f%%", 100)
                Toggle("Road Line", isOn: layoutBinding(\.roadLineEnabled))
                if vm.settings.roadLineEnabled {
                    sliderRow("Road Line Opacity", layoutBinding(\.roadLineOpacity), 0.1...1.0, "%.0f%%", 100)
                }
            }

            Section("Seasonal Weather") {
                Toggle("Enable Weather Effects", isOn: layoutBinding(\.weatherEnabled))

                if vm.settings.weatherEnabled {
                    Picker("Season", selection: layoutBinding(\.seasonalEffect)) {
                        ForEach(SeasonalEffect.allCases, id: \.self) { eff in
                            if eff == .auto {
                                Text("Auto (\(eff.resolved().rawValue))").tag(eff)
                            } else {
                                Text(eff.rawValue).tag(eff)
                            }
                        }
                    }
                    if vm.settings.seasonalEffect != .off {
                        sliderRow("Intensity", layoutBinding(\.seasonalIntensity), 0.15...1.0, "%.0f%%", 100)
                        sliderRow("Base Wind", layoutBinding(\.seasonalWind), -1.0...1.0, "%+.0f%%", 100)
                        Picker("Weather Area", selection: layoutBinding(\.weatherScope)) {
                            ForEach(WeatherScope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        Toggle("Ground Buildup (Puddles, Snow, Leaves)", isOn: layoutBinding(\.weatherAccumulationEnabled))
                        if vm.settings.weatherAccumulationEnabled {
                            Toggle("Brush Buildup with Cursor", isOn: layoutBinding(\.cursorBuildupEnabled))
                        }
                        Toggle("Follow Car Direction & Wake", isOn: layoutBinding(\.weatherWakeEnabled))
                    }
                }
            }

            Section("General") {
                Picker("Follow", selection: layoutBinding(\.followMode)) {
                    ForEach(FollowMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                sliderRow("Car Size", layoutBinding(\.vehicleSize), 20...120, "%.0f pt", 1)
                sliderRow("Driving Speed", layoutBinding(\.vehicleSpeed), 20...220, "%.0f pt/s", 1)
                sliderRow("Vertical Position", layoutBinding(\.verticalOffset), -120...120, "%.0f pt", 1)
                Toggle("Playful Driving (Boosts & Hops)", isOn: layoutBinding(\.playfulDriving))
                Toggle("Launch at Login", isOn: Binding(
                    get: { vm.settings.launchAtLogin },
                    set: { val in
                        vm.settings.applyLaunchAtLogin(val)
                        vm.revision += 1
                    }
                ))
                HStack {
                    Spacer()
                    Button("Reset to Defaults") {
                        vm.reset()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .tint(accent)
        .frame(width: 440, height: 690)
        .preferredColorScheme(.dark)
    }

    private func sliderRow(_ title: String, _ binding: Binding<Float>, _ range: ClosedRange<Float>, _ fmt: String, _ scale: Float) -> some View {
        HStack {
            Text(title)
            Spacer()
            Slider(
                value: Binding(get: { Double(binding.wrappedValue) }, set: { binding.wrappedValue = Float($0) }),
                in: Double(range.lowerBound)...Double(range.upperBound)
            )
            .frame(width: 175)
            Text(String(format: fmt, binding.wrappedValue * scale))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary)
                .frame(width: 58, alignment: .trailing)
        }
    }

    private func visualBinding<T>(_ kp: ReferenceWritableKeyPath<GraphicsSettings, T>) -> Binding<T> {
        Binding(get: { vm.settings[keyPath: kp] }, set: { val in vm.updateVisual { $0[keyPath: kp] = val } })
    }

    private func layoutBinding<T>(_ kp: ReferenceWritableKeyPath<GraphicsSettings, T>) -> Binding<T> {
        Binding(get: { vm.settings[keyPath: kp] }, set: { val in vm.updateLayout { $0[keyPath: kp] = val } })
    }
}
