# VPNSwitch

A menu bar switch between NordVPN and Tailscale: pick one, and the other goes off. For the Mac App Store builds of both apps.

## Use
Click the icon and pick **Use NordVPN** or **Use Tailscale**. A shield means NordVPN is on, connected dots mean Tailscale, a slashed shield means no VPN, and a shield with "!" means both are running.

From a terminal (`build/VPNSwitch.app/Contents/MacOS/VPNSwitch`):
- `--status` reads the state and changes nothing
- `--use nord` or `--use tailscale` switches
- `--selftest` checks the switching logic against a fake Mac

## Build
```bash
./build.sh install     # builds, signs, copies to /Applications
```

## How it switches
**To Tailscale:** `Tailscale up`, wait for it to connect, then stop NordVPN's tunnel with `scutil --nc stop` and watch that it stays off.
The order matters. NordVPN keeps an "always connect" rule in macOS that undoes a stop, and macOS drops that rule when Tailscale starts.

**To NordVPN:** `Tailscale down`, then open `nordvpn://connect` (NordVPN's quick connect), then check that Tailscale is off and NordVPN's auto-reconnect is back on.

## Watch out
- **Running Tailscale's command line tool starts its tunnel**, even for `status` or `--help`, and turns off NordVPN's auto-reconnect. So state is read from macOS only, never from that tool.
- NordVPN has no command line tool or disconnect link on the Mac. If stopping its tunnel ever fails to stick, the app says to click Disconnect in NordVPN.
- `nordvpn://connect` is undocumented and could change in a NordVPN update.

## License
MIT, see [LICENSE](LICENSE).
