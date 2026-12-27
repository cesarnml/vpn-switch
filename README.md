<p align="center"><img src="assets/AppIcon.png" width="200" alt="The VPNSwitch icon: a steel shield split between NordVPN and Tailscale, with arrows going both ways."></p>

# VPNSwitch

A menu bar switch between NordVPN and Tailscale: pick one, and the other goes off. For the Mac App Store builds of both apps.

## Use
Click the icon and pick **Use NordVPN**, **Use Tailscale** or **Turn Both Off**. VPNSwitch also quits the app you're not using, once its VPN is off. It only changes a VPN when you pick something.

The shield shows what's on:
- a lock: NordVPN
- connected dots: Tailscale
- a slash: no VPN
- two arrows: switching
- "!": both VPNs are running

A dot on the shield means both apps are open, connected or not. The menu names the extra one, for example **NordVPN open**. To close it, pick the VPN you want, even if it's already on.

From a terminal (`build/VPNSwitch.app/Contents/MacOS/VPNSwitch`):
- `--status` reads the state and changes nothing
- `--use nord`, `--use tailscale` or `--use off` switches
- `--selftest` checks the switching logic against a fake Mac

## Build
```bash
./build.sh install     # builds, signs, copies to /Applications
```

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
