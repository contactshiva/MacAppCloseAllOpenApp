cask "mac-assistant" do
  version "2.0.0"
  sha256 :no_check # replace with the MacAssistant.dmg checksum from checksums.txt when releasing

  url "https://github.com/contactshiva/MacAppCloseAllOpenApp/releases/download/v#{version}/MacAssistant.dmg"
  name "Mac Assistant"
  desc "Mac care from the menu bar: quit all apps, clean up space, routine maintenance"
  homepage "https://github.com/contactshiva/MacAppCloseAllOpenApp"

  app "Mac Assistant.app"
  binary "#{appdir}/Mac Assistant.app/Contents/MacOS/MacAssistant", target: "macassistant"
  binary "#{appdir}/Mac Assistant.app/Contents/MacOS/MacAssistant", target: "closeall"

  zap trash: [
    "~/Library/Preferences/com.onkesh.MacAssistant.plist",
    "~/Library/Logs/MacAssistant",
    "~/Library/Preferences/com.onkesh.CloseAll.plist",
  ]
end
