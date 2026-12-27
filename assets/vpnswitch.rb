cask "vpnswitch" do
  version "@VERSION@"
  sha256 "@SHA@"

  url "https://github.com/cesarnml/vpn-switch/releases/download/v#{version}/VPNSwitch.zip",
      verified: "github.com/cesarnml/vpn-switch/"
  name "VPNSwitch"
  desc "Menu bar switch between NordVPN and Tailscale"
  homepage "https://vpnswitch.vercel.app/"

  depends_on arch: :arm64
  depends_on macos: :ventura

  app "VPNSwitch.app"

  uninstall quit: "com.cesar.VPNSwitch"
end
