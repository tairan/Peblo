cask "peblo" do
  version "0.1.0"
  sha256 :no_check # DMGs are signed per build. SHA256SUMS.txt accompanies each release.

  url "https://github.com/tairan/peblo/releases/download/v#{version}/Peblo-#{version}-universal.dmg"
  name "Peblo"
  desc "Offline Markdown reader with Finder Quick Look previews"
  homepage "https://github.com/tairan/peblo"

  depends_on macos: :ventura
  app "Peblo.app"

  zap trash: [
    "~/Library/Containers/com.chieworks.app.peblo",
    "~/Library/Containers/com.chieworks.app.peblo.QuickLook",
    "~/Library/Preferences/com.chieworks.app.peblo.plist",
    "~/Library/Saved Application State/com.chieworks.app.peblo.savedState",
  ]
end
