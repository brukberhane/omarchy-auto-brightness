-- Auto brightness keybinds (installed by io.github.brukb.auto-brightness)

local plugin_bin = os.getenv("HOME") .. "/.config/omarchy/plugins/io.github.brukb.auto-brightness/bin"
local learn = plugin_bin .. "/brightness-omarchy-learn.sh"
local toggle = plugin_bin .. "/brightness-als-toggle.sh"

hl.unbind("XF86MonBrightnessUp")
hl.unbind("XF86MonBrightnessDown")
hl.unbind("SHIFT + XF86MonBrightnessUp")
hl.unbind("SHIFT + XF86MonBrightnessDown")
hl.unbind("ALT + XF86MonBrightnessUp")
hl.unbind("ALT + XF86MonBrightnessDown")

o.bind("XF86MonBrightnessUp", "Brightness up", learn .. " +5%", { locked = true, repeating = true })
o.bind("XF86MonBrightnessDown", "Brightness down", learn .. " 5%-", { locked = true, repeating = true })
o.bind("SHIFT + XF86MonBrightnessUp", "Brightness maximum", learn .. " 100%", { locked = true, repeating = true })
o.bind("SHIFT + XF86MonBrightnessDown", "Brightness minimum", learn .. " 1%", { locked = true, repeating = true })
o.bind("ALT + XF86MonBrightnessUp", "Brightness up precise", learn .. " +1%", { locked = true, repeating = true })
o.bind("ALT + XF86MonBrightnessDown", "Brightness down precise", learn .. " 1%-", { locked = true, repeating = true })
o.bind("SUPER + SHIFT + F7", "Toggle ALS auto brightness", toggle)
