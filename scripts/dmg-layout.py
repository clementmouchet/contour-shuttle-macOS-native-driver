from pathlib import Path

app = Path(defines["app"])
background = defines["background"]

format = "UDZO"
filesystem = "APFS"
files = [str(app)]
symlinks = {"Applications": "/Applications"}

show_toolbar = False
show_tab_view = False
show_sidebar = False
show_pathbar = False
show_status_bar = False

# Finder counts the title bar in the frame. Leave room for it and for a
# Finder preference that restores the tab or path bar.
window_rect = ((180, 160), (620, 370))
icon_size = 112
text_size = 14
icon_locations = {app.name: (170, 171), "Applications": (450, 171)}
