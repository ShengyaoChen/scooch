cask "scooch" do
  version "1.0-beta.3"
  sha256 "84c439ee96d39ef1ecb81c9e4fdb5d4574585d2ff6542220d26e6ab6b719ad65"

  url "https://github.com/ShengyaoChen/scooch/releases/download/v#{version}/Scooch-#{version}.dmg"
  name "Scooch"
  desc "Slides between two or three windows that share the screen"
  homepage "https://github.com/ShengyaoChen/scooch"

  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "Scooch.app"

  uninstall quit: "local.duet.windowpair"

  zap trash: "~/Library/Preferences/local.duet.windowpair.plist"

  caveats <<~EOS
    This beta isn't notarized by Apple, so macOS blocks it the first time.
    To allow it, open Scooch, then click Open Anyway in
      System Settings > Privacy & Security

    Scooch also needs permission to move windows, under
      System Settings > Privacy & Security > Accessibility
    After an update, remove it from that list and add it again.
  EOS
end
