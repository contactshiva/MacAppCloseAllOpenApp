cask "closeall" do
  version "1.0.0"
  sha256 "66c3c18a3f015ab9b9866f72074aaf9f3685987c89aa35c4636ad6c622eba070"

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
