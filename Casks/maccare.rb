cask "maccare" do
  version "2.2.0"
  sha256 :no_check # replace with the MacCare.dmg checksum from checksums.txt when releasing

  url "https://github.com/contactshiva/MacAppCloseAllOpenApp/releases/download/v#{version}/MacCare.dmg"
  name "Noteskart MacCare"
  desc "Mac care from the menu bar: quit all apps, clean up space, routine maintenance"
  homepage "https://github.com/contactshiva/MacAppCloseAllOpenApp"

  app "Noteskart MacCare.app"
  binary "#{appdir}/Noteskart MacCare.app/Contents/MacOS/MacCare", target: "maccare"
  binary "#{appdir}/Noteskart MacCare.app/Contents/MacOS/MacCare", target: "macassistant"
  binary "#{appdir}/Noteskart MacCare.app/Contents/MacOS/MacCare", target: "closeall"

  zap trash: [
    "~/Library/Preferences/com.onkesh.MacAssistant.plist",
    "~/Library/Logs/MacAssistant",
    "~/Library/Preferences/com.noteskart.MacCare.plist",
    "~/Library/Caches/com.noteskart.MacCare",
    "~/Library/HTTPStorages/com.noteskart.MacCare",
    "~/Library/Logs/MacCare",
    "~/Library/Preferences/com.onkesh.CloseAll.plist",
  ]
end
