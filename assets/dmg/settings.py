# dmgbuild settings for the installer window (release.sh). Pass -D app=<VPNSwitch.app>, from the repo root.
# The icon spots match the switch drawn by make-background.sh.
app = defines["app"]  # noqa: F821  (dmgbuild injects `defines`)

format = "UDZO"
filesystem = "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}
icon = app + "/Contents/Resources/AppIcon.icns"
background = "assets/dmg/background.png"  # dmgbuild finds background@2x.png beside it

show_status_bar = show_tab_view = show_toolbar = show_pathbar = show_sidebar = False
window_rect = ((200, 120), (809, 546))  # 520 of content; the title bar is the rest
default_view = "icon-view"
show_icon_preview = False
include_icon_view_settings = True
include_list_view_settings = False
arrange_by = None
grid_offset = (0, 0)
grid_spacing = 100
label_pos = "bottom"
text_size = 16
icon_size = 116
hide_extensions = ["VPNSwitch.app"]
icon_locations = {"VPNSwitch.app": (201, 215), "Applications": (606, 215)}
