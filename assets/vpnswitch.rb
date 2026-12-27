cask "vpnswitch" do
  version "@VERSION@"
  sha256 "@SHA@"

  url "https://github.com/cesarnml/vpn-switch/releases/download/v#{version}/VPNSwitch.dmg"
  name "VPNSwitch"
  desc "Menu bar switch between NordVPN and Tailscale"
  homepage "https://vpnswitch.vercel.app/"

  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :ventura

  app "VPNSwitch.app"

  uninstall quit: "com.cesar.VPNSwitch"

  zap trash: [
    "~/Library/Caches/com.cesar.VPNSwitch",
    "~/Library/Preferences/com.cesar.VPNSwitch.plist",
  ]
end
