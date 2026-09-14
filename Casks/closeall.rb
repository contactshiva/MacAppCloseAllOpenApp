cask "closeall" do
  version "1.0.0"
  sha256 "d36d96f8e91478aa41223ec052557a85a79cc395e6b1264438a07b65e0a52fb7"

  url "https://github.com/contactshiva/MacAppCloseAllOpenApp/releases/download/v#{version}/CloseAll.dmg"
  name "CloseAll"
  desc "1-Click Quit All Applications for macOS"
  homepage "https://github.com/contactshiva/MacAppCloseAllOpenApp"

  app "CloseAll.app"
  binary "#{appdir}/CloseAll.app/Contents/MacOS/CloseAll", target: "closeall"

  zap trash: [
    "~/Library/Preferences/com.onkesh.CloseAll.plist",
  ]
end
