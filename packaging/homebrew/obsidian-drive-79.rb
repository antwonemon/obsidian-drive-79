cask "obsidian-drive-79" do
  version "1.2.0"
  sha256 "8de15f35473a2f1326528e8324419185196940a2de43a5a68b8d77821bb0c63e"

  url "https://github.com/antwonemon/obsidian-drive-79/releases/download/v#{version}/ObsidianDrive79-v#{version}.dmg"
  name "Obsidian Drive '79"
  desc "Lightweight native macOS 1979 Porsche 911 SC desktop overlay with interactive seasonal weather"
  homepage "https://github.com/antwonemon/obsidian-drive-79"

  depends_on macos: :ventura
  depends_on arch: :arm64

  app "Obsidian Drive 79.app"

  zap trash: [
    "~/Library/Preferences/local.obsidian.drive79.plist",
  ]
end
