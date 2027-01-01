cask "privacylens" do
  version "1.0.2"
  sha256 "7a0c94b663270fa691b064d6f614590ebeacaca2e661857529207b2d32b6daa8"

  url "https://github.com/sabuz796/privacyLens/releases/download/v#{version}/PrivacyLens.dmg"
  name "PrivacyLens"
  desc "See every installed app's privacy permissions in one searchable list"
  homepage "https://github.com/sabuz796/privacyLens"

  auto_updates true
  depends_on macos: :sonoma

  app "PrivacyLens.app"

  zap trash: [
    "~/Library/Caches/com.privacylens.app",
    "~/Library/HTTPStorages/com.privacylens.app",
    "~/Library/Preferences/com.privacylens.app.plist",
    "~/Library/Saved Application State/com.privacylens.app.savedState",
  ]
end
