cask "privacylens" do
  version "1.0.1"
  sha256 "5bfc9f579ab57bd1f671b0f7b8e7aa516cb55ecc3e7b5cd9a1aa9becc7918731"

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
