--
-- Ref https://wiki.hypr.land/Configuring/Basics/Workspace-Rules/
hl.window_rule({
  name = "rofi-no-borders",
  match = { class = "^(rofi)$" },
  border_size = 0,
})
hl.window_rule({
  name = "terminal",
  match = { class = "^(Alacritty|kitty)$" },
  workspace = "1",
})
hl.window_rule({
  name = "brave",
  match = { class = "^(brave-browser)$" },
  opacity = "1.0 0.9",
  workspace = "2",
})
hl.window_rule({
  name = "firefox picture-in-picture",
  match = { class = "^(firefox)$", initial_title = "Picture-in-Picture" },
  workspace = "2",
})
hl.window_rule({
  name = "firefox browser",
  match = { class = "^(firefox)$", initial_title = "Mozilla Firefox" },
  opacity = "1.0 0.9",
  workspace = "3",
})
hl.window_rule({
  name = "thunar",
  match = { class = "^([Tt]hunar)$" },
  opacity = "0.9 0.7",
  workspace = "4",
})
hl.window_rule({
  name = "zathura",
  match = { class = "^org.pwmt.zathura$" },
  opacity = "0.9 0.7",
  workspace = "4",
})
hl.window_rule({
  name = "chat",
  match = { class = "^(com.rtosta.zapzap|element|signal|element-desktop)$" },
  opacity = "0.9 0.7",
  workspace = "5",
})
hl.window_rule({
  name = "steam_no_class",
  match = { title = "^(Steam)$" },
  border_size = 0,
  workspace = 7,
})
hl.window_rule({
  name = "steam",
  match = { class = "^(steam|yad|zenity)$" },
  border_size = 0,
  workspace = 7,
})
hl.window_rule({
  name = "gaming",
  match = { class = "^(com.moonlight_stream.Moonlight|io.github.ramazankara.nightjar)$" },
  border_size = 0,
  workspace = 7,
})
hl.window_rule({
  name = "qemu",
  match = { class = "^(qemu)$" },
  border_size = 0,
  workspace = 8,
})
hl.window_rule({
  name = "steam_apps",
  match = { class = "^(ck3|steam_app_.*)$" },
  border_size = 0,
  workspace = 9,
  stay_focused = true,
})
hl.window_rule({
  name = "obsidian",
  match = { class = "^(md.obsidian.Obsidian)$" },
  border_size = 0,
  -- Focus is needed for the Clipper web extension access to the system clipboard
  focus_on_activate = true,
  workspace = 10,
})
hl.window_rule({
  name = "float-apps",
  match = { class = "^(nm-connection-editor|nwg-look|qt5ct|mpv)$" },
  float = true,
})
hl.window_rule({
  name = "float-resized-apps",
  match = { class = "^(org.pulseaudio.pavucontrol|blueman-manager)$" },
  float = true,
  size = { "monitor_w * 0.5", "monitor_h * 0.7" },
})

local suppressMaximizeRule = hl.window_rule({
  -- Ignore maximize requests from all apps. You'll probably like this.
  name = "suppress-maximize-events",
  match = { class = ".*" },

  suppress_event = "maximize",
})
-- suppressMaximizeRule:set_enabled(false)

hl.window_rule({
  -- Fix some dragging issues with XWayland
  name = "fix-xwayland-drags",
  match = {
    class = "^$",
    title = "^$",
    xwayland = true,
    float = true,
    fullscreen = false,
    pin = false,
  },

  no_focus = true,
})
-- Hyprland-run windowrule
hl.window_rule({
  name = "move-hyprland-run",
  match = { class = "hyprland-run" },

  move = "20 monitor_h-120",
  float = true,
})
