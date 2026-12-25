-- Hyprland Lua config. The .conf format is removed in 0.57.
-- Desktop session: Waybar toolbar, mako, hyprpaper, hypridle, hyprlock.
-- Dialogs come from hyprland-guiutils (hyprland-dialog, hyprland-run).

local home = os.getenv("HOME")
local localbin = home .. "/.local/bin"
local mainMod = "SUPER"
local terminal = "foot"
local browser = "firefox"
local files = "sh -c 'command -v nautilus >/dev/null && exec nautilus; exec thunar'"

hl.env("PATH", localbin .. ":" .. (os.getenv("PATH") or "/usr/bin"))

hl.monitor({
    output = "",
    mode = "preferred",
    position = "auto",
    scale = 1,
})

hl.on("hyprland.start", function()
    -- Session environment and polkit
    hl.exec_cmd("systemctl --user start hyprpolkitagent.service")
    hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP HYPRLAND_INSTANCE_SIGNATURE")

    -- graphical-session.target holder so portals and GNOME Settings can run
    hl.exec_cmd("sh -c 'systemctl --user is-active --quiet graphical-session.target || systemd-run --user --unit=hypr-session-kick.service --property=Type=oneshot --property=RemainAfterExit=yes --property=Requires=graphical-session.target --property=After=graphical-session.target --collect /usr/bin/true'")

    -- Desktop pieces. Apply a stored fill before hyprpaper reads its config.
    -- Space is the saved monitor scale. It runs before the bar is drawn.
    os.execute(localbin .. "/desktop-background apply-saved")
    hl.exec_cmd(localbin .. "/bar-tools space apply --scales")
    hl.exec_cmd("hyprpaper")
    hl.exec_cmd("waybar")
    hl.exec_cmd(localbin .. "/bar-tools battery watch")
    hl.exec_cmd("mako")
    hl.exec_cmd("hypridle")
end)

hl.on("hyprland.shutdown", function()
    os.execute("timeout 10 systemctl --user stop hypr-session-kick.service graphical-session.target")
    os.execute("systemctl --user unset-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP HYPRLAND_INSTANCE_SIGNATURE")
    os.execute("pkill -x hyprpaper || true")
    os.execute("pkill -x waybar || true")
    os.execute("pkill -x mako || true")
    os.execute("pkill -x hypridle || true")
end)

hl.config({
    general = {
        gaps_in = 4,
        gaps_out = 8,
        border_size = 2,
        -- Master keeps every tile on the monitor. The left half is the
        -- master window. Further windows stack on the right.
        layout = "master",
        col = {
            active_border = { colors = { "rgba(33ccffee)", "rgba(00ff99ee)" }, angle = 45 },
            inactive_border = "rgba(595959aa)",
        },
    },
    decoration = {
        rounding = 8,
        blur = {
            enabled = true,
            size = 3,
            passes = 1,
        },
        shadow = {
            enabled = true,
            range = 8,
            render_power = 2,
            color = 0x99000000,
        },
    },
    animations = {
        enabled = true,
    },
    input = {
        follow_mouse = 1,
        touchpad = {
            natural_scroll = true,
        },
    },
    master = {
        mfact = 0.5,
        orientation = "left",
        new_status = "slave",
        new_on_top = false,
    },
})

-- App launches. Super+Ctrl+B, F, N, and M match the Shift chords.
hl.bind(mainMod .. " + Return", hl.dsp.exec_cmd(terminal))
hl.bind(mainMod .. " + SHIFT + Return", hl.dsp.exec_cmd(browser))
hl.bind(mainMod .. " + SHIFT + B", hl.dsp.exec_cmd(browser))
hl.bind(mainMod .. " + CTRL + B", hl.dsp.exec_cmd(browser))
hl.bind(mainMod .. " + SHIFT + F", hl.dsp.exec_cmd(files))
hl.bind(mainMod .. " + CTRL + F", hl.dsp.exec_cmd(files))
hl.bind(mainMod .. " + SHIFT + N", hl.dsp.exec_cmd(localbin .. "/emacs-launch"))
hl.bind(mainMod .. " + CTRL + N", hl.dsp.exec_cmd(localbin .. "/emacs-launch"))
hl.bind(mainMod .. " + SHIFT + ALT + M", hl.dsp.exec_cmd(localbin .. "/spotify-now launch"))
hl.bind(mainMod .. " + CTRL + M", hl.dsp.exec_cmd(localbin .. "/spotify-now launch"))
hl.bind(mainMod .. " + space", hl.dsp.exec_cmd(localbin .. "/waybar-launch"))
hl.bind(mainMod .. " + D", hl.dsp.exec_cmd(localbin .. "/waybar-launch"))
hl.bind(mainMod .. " + CTRL + D", hl.dsp.exec_cmd(localbin .. "/hypr-app-menu"))
hl.bind(mainMod .. " + CTRL + G", hl.dsp.exec_cmd(localbin .. "/waybar-launch do"))
hl.bind(mainMod .. " + ALT + space", hl.dsp.exec_cmd(localbin .. "/hypr-app-menu"))
hl.bind(mainMod .. " + CTRL + space", hl.dsp.exec_cmd(localbin .. "/desktop-background next"))
hl.bind(mainMod .. " + CTRL + W", hl.dsp.exec_cmd(localbin .. "/desktop-background next"))
hl.bind(mainMod .. " + CTRL + T", hl.dsp.exec_cmd(localbin .. "/cycle-ptyxis-palette next"))
hl.bind(mainMod .. " + CTRL + U", hl.dsp.exec_cmd(localbin .. "/usage-bar toggle"))
hl.bind(mainMod .. " + CTRL + C", hl.dsp.exec_cmd(localbin .. "/bar-tools awake toggle"))
hl.bind("CTRL + ALT + SHIFT + B", hl.dsp.exec_cmd(localbin .. "/desktop-background next"))
-- Tap Super to open the window list. Tap again to close it.
-- release = true so a Super+key chord does not also toggle it.
hl.bind("Super_L", hl.dsp.exec_cmd(localbin .. "/hypr-windows"), { release = true })
hl.bind("Super_R", hl.dsp.exec_cmd(localbin .. "/hypr-windows"), { release = true })
hl.bind(mainMod .. " + Q", hl.dsp.window.close())
hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen())
hl.bind(mainMod .. " + ALT + F", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))
hl.bind(mainMod .. " + T", hl.dsp.window.float({ action = "toggle" }))
-- Super+M parks the window on the scratchpad. Super+S shows that pad.
hl.bind(mainMod .. " + M", hl.dsp.window.move({ workspace = "special:scratchpad", follow = false }))
hl.bind(mainMod .. " + S", hl.dsp.workspace.toggle_special("scratchpad"))
hl.bind(mainMod .. " + SHIFT + E", hl.dsp.exec_cmd(localbin .. "/hypr-logout"))
hl.bind(mainMod .. " + Escape", hl.dsp.exec_cmd(localbin .. "/hypr-logout"))
hl.bind(mainMod .. " + K", hl.dsp.exec_cmd(localbin .. "/hypr-keys"))
hl.bind(mainMod .. " + CTRL + L", hl.dsp.exec_cmd("hyprlock"))
hl.bind("Print", hl.dsp.exec_cmd(localbin .. "/hypr-shot"))
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.exec_cmd(localbin .. "/hypr-shot"))
hl.bind(mainMod .. " + CTRL + S", hl.dsp.exec_cmd(localbin .. "/hypr-shot"))

-- Laptop keys. These still run on the lock screen.
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd(localbin .. "/volume-osd up"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd(localbin .. "/volume-osd down"), { locked = true, repeating = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd(localbin .. "/volume-osd mute"), { locked = true })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), { locked = true })
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd(localbin .. "/brightness-osd up"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd(localbin .. "/brightness-osd down"), { locked = true, repeating = true })
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true })

-- Super+arrows move focus. Super+Shift+arrows move the window.
-- Super+minus and Super+equal resize, the same keys Omarchy uses.
local directions = {
    { key = "left", direction = "left" },
    { key = "right", direction = "right" },
    { key = "up", direction = "up" },
    { key = "down", direction = "down" },
}
for _, move in ipairs(directions) do
    hl.bind(mainMod .. " + " .. move.key, hl.dsp.focus({ direction = move.direction }))
    hl.bind(mainMod .. " + SHIFT + " .. move.key, hl.dsp.window.move({ direction = move.direction }))
end

local resize = {
    { key = "minus", x = -100, y = 0 },
    { key = "equal", x = 100, y = 0 },
    { key = "SHIFT + minus", x = 0, y = -100 },
    { key = "SHIFT + equal", x = 0, y = 100 },
}
for _, step in ipairs(resize) do
    hl.bind(
        mainMod .. " + " .. step.key,
        hl.dsp.window.resize({ x = step.x, y = step.y, relative = true }),
        { repeating = true }
    )
end

-- Workspaces 1-5 stay present so the bar can show every number.
for i = 1, 5 do
    hl.workspace_rule({ workspace = tostring(i), persistent = true })
end

-- Workspaces 1-10 (0 = 10). Super+Tab steps to the next one on this
-- screen. Super+Shift+Tab steps back. Super+Ctrl+Tab returns to the
-- one you just left. Page Up and Page Down walk the numbers 1-10.
-- Ctrl+Alt+arrows stay with tmux pane focus and resize.
local function workspace_neighbor(delta, take_window)
    return function()
        local ws = hl.get_active_workspace()
        if ws == nil or ws.id == nil then
            return
        end
        local next_id = ((ws.id - 1 + delta) % 10) + 1
        if take_window then
            hl.dispatch(hl.dsp.window.move({ workspace = next_id, follow = true }))
            return
        end
        hl.dispatch(hl.dsp.focus({ workspace = next_id }))
    end
end

hl.bind(mainMod .. " + Tab", hl.dsp.focus({ workspace = "m+1" }))
hl.bind(mainMod .. " + SHIFT + Tab", hl.dsp.focus({ workspace = "m-1" }))
hl.bind(mainMod .. " + CTRL + Tab", hl.dsp.focus({ workspace = "previous" }))
hl.bind(mainMod .. " + Page_Up", workspace_neighbor(-1, false))
hl.bind(mainMod .. " + Page_Down", workspace_neighbor(1, false))
hl.bind(mainMod .. " + SHIFT + Page_Up", workspace_neighbor(-1, true))
hl.bind(mainMod .. " + SHIFT + Page_Down", workspace_neighbor(1, true))

for i = 1, 10 do
    local key = (i == 10) and "0" or tostring(i)
    hl.bind(mainMod .. " + " .. key, hl.dsp.focus({ workspace = i }))
    hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end


-- Allow screenshots and the portal without a permission prompt
-- once ecosystem.enforce_permissions is turned on.
hl.permission({ binary = "/usr/bin/grim", type = "screencopy", mode = "allow" })
hl.permission({
    binary = "/usr/(lib|libexec|lib64)/xdg-desktop-portal-hyprland",
    type = "screencopy",
    mode = "allow",
})

-- New windows stay on the current workspace and open on the right stack.
hl.window_rule({
    name = "float-hypr-dialogs",
    match = { class = "^hyprland-(dialog|run)$" },
    float = true,
    center = true,
})
hl.window_rule({
    name = "float-hypr-keys",
    match = { class = "^org\\.symworx\\.HyprKeybinds$" },
    float = true,
    center = true,
})
-- The list window is the dim layer. The menu sits in the middle of it.
-- size and move are monitor-local. fullscreen in this rule did not apply.
hl.window_rule({
    name = "shade-hypr-windows",
    match = {
        class = "^org\\.symworx\\.HyprWindows$",
        initial_title = "^Windows$",
    },
    float = true,
    pin = true,
    border_size = 0,
    rounding = 0,
    size = "monitor_w monitor_h",
    move = "0 0",
})
hl.window_rule({
    name = "shade-hypr-windows-other",
    match = {
        class = "^org\\.symworx\\.HyprWindows$",
        initial_title = "^Shade$",
    },
    float = true,
    pin = true,
    border_size = 0,
    rounding = 0,
    no_focus = true,
    size = "monitor_w monitor_h",
    move = "0 0",
})
hl.window_rule({
    name = "float-hypr-backdrop",
    match = { class = "^org\\.symworx\\.HyprBackdrop$" },
    float = true,
    center = true,
})
hl.window_rule({
    name = "float-pavucontrol",
    match = { class = "pavucontrol" },
    float = true,
    center = true,
})
