# How the Mac disk image looks when it opens. Read by dmgbuild, which
# build_dmg.sh runs with -D app=<path to Voice Lab.app>.
import os

app = defines["app"]  # noqa: F821 (dmgbuild provides "defines")
here = defines["here"]  # noqa: F821

format = "ULFO"  # LZFSE: smaller and quicker to open than the default
filesystem = "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}
icon = os.path.join(app, "Contents/Resources/AppIcon.icns")

# dmgbuild picks up background@2x.png for Retina screens by itself.
background = os.path.join(here, "background.png")
window_rect = ((200, 160), (660, 448))
default_view = "icon-view"
show_toolbar = False
show_sidebar = False
show_status_bar = False
show_tab_view = False
show_pathbar = False
arrange_by = None
icon_size = 128
text_size = 13
icon_locations = {
    os.path.basename(app): (165, 232),
    "Applications": (495, 232),
}
