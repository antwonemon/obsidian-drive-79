cask "obsidian-drive-79" do
  version "1.2.2"
  sha256 "f20c7ae43fa856830f051d6c9a6df13b96ff59287cd5853bdfd8b0c8ae084dd4"

  url "https://github.com/antwonemon/obsidian-drive-79/releases/download/v#{version}/911DesktopBuddy-v#{version}.dmg"
  name "911 Desktop Buddy"
  desc "Lightweight native macOS 1979 Porsche 911 SC desktop overlay with interactive seasonal weather"
  homepage "https://github.com/antwonemon/obsidian-drive-79"

  depends_on macos: :ventura
  depends_on arch: :arm64

  app "911 Desktop Buddy.app"

  zap trash: [
    "~/Library/Preferences/local.obsidian.drive79.plist",
  ]
end
