cask "scooch" do
  version "1.0"
  sha256 "801def5dea1428e15348702256d9b9aea68ce42d111bd858e3b1f1cc3fc928cf"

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
    Scooch isn't notarized by Apple, so macOS blocks it the first time.
    To allow it, open Scooch, then click Open Anyway in
      System Settings > Privacy & Security

    Scooch also needs permission to move windows, under
      System Settings > Privacy & Security > Accessibility
    After an update, remove it from that list and add it again.
  EOS
end
