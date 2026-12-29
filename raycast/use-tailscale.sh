#!/bin/bash
# @raycast.schemaVersion 1
# @raycast.title Use Tailscale
# @raycast.mode silent
# @raycast.packageName VPNSwitch
# @raycast.icon icon.png
# @raycast.description Turns Tailscale on and NordVPN off
exec /Applications/VPNSwitch.app/Contents/MacOS/VPNSwitch --use tailscale
