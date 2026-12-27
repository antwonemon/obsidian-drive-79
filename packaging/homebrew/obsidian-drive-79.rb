cask "obsidian-drive-79" do
  version "1.2.1"
  sha256 "254a7b6b42e2cde7b5c15c035d680f4714f595b01056bb9863d181da7791b6df"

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
