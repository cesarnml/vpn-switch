<p align="center"><a href="https://vpnswitch.vercel.app"><img src="assets/AppIcon.png" width="200" alt="The VPNSwitch icon: a steel shield split between NordVPN and Tailscale, with arrows going both ways."></a></p>

<p align="center">
  <a href="https://github.com/cesarnml/vpn-switch/releases/latest/download/VPNSwitch.dmg"><b>Download for Mac</b></a>
  &nbsp;·&nbsp; <a href="https://vpnswitch.vercel.app">Website</a>
  &nbsp;·&nbsp; <a href="https://vpnswitch.vercel.app/docs">Docs</a>
  &nbsp;·&nbsp; Free, macOS 13 or later, Apple silicon
</p>

# VPNSwitch

A menu bar switch between NordVPN and Tailscale: pick one, and the other goes off. For the Mac App Store builds of both apps.

Try the switch on the [VPNSwitch website](https://vpnswitch.vercel.app), or read [the docs](https://vpnswitch.vercel.app/docs).

**New in 1.2:** switch from any app with a [keyboard shortcut](#keyboard-shortcuts), or from [Raycast](#raycast).

## Install
```bash
brew tap cesarnml/vpnswitch
brew trust cesarnml/vpnswitch
brew install --cask vpnswitch
```
Or [download VPNSwitch](https://github.com/cesarnml/vpn-switch/releases/latest/download/VPNSwitch.dmg), open it, and drag VPNSwitch to Applications.

You need a Mac with Apple silicon and macOS 13 or later, and NordVPN and Tailscale from the Mac App Store, each connected at least once.

## Use
Click the icon and pick **Use NordVPN**, **Use Tailscale** or **Turn Both Off**. VPNSwitch also quits the app you're not using, once its VPN is off. It only changes a VPN when you pick something.

The shield shows what's on:
- a lock: NordVPN
- connected dots: Tailscale
- a slash: no VPN
- two arrows: switching
- "!": both VPNs are running

A dot on the shield means both apps are open, connected or not. The menu names the extra one, for example **NordVPN open**. To close it, pick the VPN you want, even if it's already on.

VPNSwitch looks for a new version once a day. When there is one, the menu shows **Install VPNSwitch** with its number. To stop the daily check, untick **Check for Updates Daily**.

### Keyboard shortcuts
Tick **Keyboard Shortcuts** in the menu to switch from any app:
- `⌃⌥⌘N`: Use NordVPN
- `⌃⌥⌘T`: Use Tailscale
- `⌃⌥⌘O`: Turn Both Off

A message on screen says when the switch is done. The shortcuts are off until you tick them.

### Raycast
The [`raycast`](raycast) folder has the same three as script commands. [Download this repository](https://github.com/cesarnml/vpn-switch/archive/refs/heads/main.zip) and unzip it, then in Raycast's settings go to **Extensions**, click **+**, pick **Add Script Directory** and choose the `raycast` folder. Now type "Use Tailscale" in Raycast. The commands expect VPNSwitch in `/Applications`.

### Terminal
With `/Applications/VPNSwitch.app/Contents/MacOS/VPNSwitch`:
- `--status` reads the state and changes nothing
- `--use nord`, `--use tailscale` or `--use off` switches. When VPNSwitch is open, it does the switching and the command waits for the result
- `--selftest` checks the switching logic against a fake Mac
- `--demo` opens the app on a fake Mac, to try it without touching a VPN

## Build
```bash
./build.sh install     # builds, signs, copies to /Applications
./release.sh "Fixed X" # notarizes, publishes a GitHub release, updates the Homebrew cask
```
A release holds the DMG people download, plus the zip and `appcast.xml` that installed copies update from ([Sparkle](https://sparkle-project.org)). The first build downloads Sparkle into `build/`.

Updates are signed with a key in the login keychain, under the account `vpnswitch`. Without it, installed copies can't be updated. To back it up: `build/Sparkle-2.11.0/bin/generate_keys --account vpnswitch -x <file>`.

`assets/dmg/make-background.sh` draws the DMG window from the website's font and colors.

## Website
The page at [vpnswitch.vercel.app](https://vpnswitch.vercel.app) is in `site/`: plain HTML, CSS and JavaScript, with no build step. The docs are in `site/docs/index.html`. Both pages have copies of the shields in `Sources/Icons.swift`, so change all three.

## How it switches
**To Tailscale:** `Tailscale up`, wait for it to connect, then stop NordVPN's tunnel with `scutil --nc stop` and watch that it stays off.
The order matters. NordVPN keeps an "always connect" rule in macOS that undoes a stop, and macOS drops that rule when Tailscale starts.

**To NordVPN:** `Tailscale down`, then open `nordvpn://connect` (NordVPN's quick connect), then check that Tailscale is off and NordVPN's auto-reconnect is back on.

**To neither:** quit both apps. Each one has an auto-reconnect rule that undoes a stop from outside, but macOS leaves the VPN off when the app itself stops it, which both do when they quit. If Tailscale is on but its app is closed, the app has to open for a moment first.

## Watch out
- **Running Tailscale's command line tool starts its tunnel**, even for `status` or `--help`, and turns off NordVPN's auto-reconnect. So state is read from macOS only, never from that tool.
- NordVPN has no command line tool or disconnect link on the Mac. If stopping its tunnel ever fails to stick, the app says to click Disconnect in NordVPN.
- `nordvpn://connect` is undocumented and could change in a NordVPN update.

## License
MIT, see [LICENSE](LICENSE).
