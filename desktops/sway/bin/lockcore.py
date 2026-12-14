#!/usr/bin/env python3
"""Shared tools for the lock pictures.

lock-rain chooses the picture and rewrites swaylock and hyprlock.
lock-coffee-break paints a coffee-break phrase. lock-rain lock starts swaylock.
"""

import json
import os
import subprocess
import sys

# Stock swaylock indicator. Green ring, purple disc. Matches swaylock/config.
RAIN_COLORS = {
    "inside-color": "1B1228e6",
    "inside-clear-color": "1B1228e6",
    "inside-ver-color": "1B1228e6",
    "inside-wrong-color": "1B1228e6",
    "ring-color": "3E8F5Cff",
    "ring-clear-color": "B7F7C8ff",
    "ring-ver-color": "73F59Aff",
    "ring-wrong-color": "F0A8A4ff",
    "line-color": "00000000",
    "line-clear-color": "00000000",
    "line-ver-color": "00000000",
    "line-wrong-color": "00000000",
    "separator-color": "00000000",
    "key-hl-color": "73F59Aff",
    "bs-hl-color": "F0A8A4ff",
    "text-color": "E7FFEFff",
    "text-clear-color": "E7FFEFff",
    "text-ver-color": "B7F7C8ff",
    "text-wrong-color": "F0A8A4ff",
}

# Ristretto coral ring on the coffee canvas. The disc matches #2C2525
# so the password circle sits in the steam instead of a purple hole.
COFFEE_COLORS = {
    "inside-color": "2C2525e6",
    "inside-clear-color": "2C2525e6",
    "inside-ver-color": "2C2525e6",
    "inside-wrong-color": "2C2525e6",
    "ring-color": "F38D70ff",
    "ring-clear-color": "FCD675ff",
    "ring-ver-color": "F9CC6Cff",
    "ring-wrong-color": "FD6883ff",
    "line-color": "00000000",
    "line-clear-color": "00000000",
    "line-ver-color": "00000000",
    "line-wrong-color": "00000000",
    "separator-color": "00000000",
    "key-hl-color": "FCD675ff",
    "bs-hl-color": "FD6883ff",
    "text-color": "E6D9DBff",
    "text-clear-color": "FBF6ECff",
    "text-ver-color": "F9CC6Cff",
    "text-wrong-color": "FD6883ff",
}

# Upstream swaylock indicator, from set_default_colors. Used when a theme
# has no lock picture of its own and the screen shows the Sway image.
SWAY_COLORS = {
    "inside-color": "000000C0",
    "inside-clear-color": "E5A445C0",
    "inside-ver-color": "0072FFC0",
    "inside-wrong-color": "FA0000C0",
    "ring-color": "337D00FF",
    "ring-clear-color": "E5A445FF",
    "ring-ver-color": "3300FFFF",
    "ring-wrong-color": "7D3300FF",
    "line-color": "000000FF",
    "line-clear-color": "000000FF",
    "line-ver-color": "000000FF",
    "line-wrong-color": "000000FF",
    "separator-color": "000000FF",
    "key-hl-color": "33DB00FF",
    "bs-hl-color": "DB3300FF",
    "text-color": "E5A445FF",
    "text-clear-color": "000000FF",
    "text-ver-color": "000000FF",
    "text-wrong-color": "000000FF",
}


def config_home():
    return os.environ.get("XDG_CONFIG_HOME", os.path.expanduser("~/.config"))


def data_home():
    return os.environ.get("XDG_DATA_HOME", os.path.expanduser("~/.local/share"))


def state_path():
    return os.path.join(config_home(), "desktop", "lock")


def image_path(name):
    return os.path.join(data_home(), "backgrounds", name)


def sibling(name):
    return os.path.join(os.path.dirname(os.path.abspath(__file__)), name)


def read_mode(modes, default="theme"):
    try:
        mode = open(state_path(), encoding="utf-8").read().strip()
    except OSError:
        mode = default
    return mode if mode in modes else default


def write_mode(mode):
    path = state_path()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(mode + "\n")


def screen_size():
    try:
        raw = subprocess.check_output(["swaymsg", "-t", "get_outputs"], text=True)
        outputs = [item for item in json.loads(raw) if item.get("active")]
    except (OSError, subprocess.CalledProcessError, json.JSONDecodeError):
        outputs = []
    if not outputs:
        return 1920, 1200
    width = max(item.get("rect", {}).get("width", 0) for item in outputs)
    height = max(item.get("rect", {}).get("height", 0) for item in outputs)
    return max(width, 1), max(height, 1)


def which(name):
    for directory in os.environ.get("PATH", "").split(":"):
        candidate = os.path.join(directory, name)
        if directory and os.access(candidate, os.X_OK):
            return candidate
    return ""


def notify(summary, body):
    if not which("notify-send"):
        return
    subprocess.run(
        [
            "notify-send",
            "--app-name=Desktop",
            "--expire-time=1500",
            summary,
            body,
        ],
        check=False,
    )


def _background_script():
    return os.path.expanduser("~/.local/bin/desktop-background")


def _background_state():
    path = os.path.join(config_home(), "desktop", "background")
    try:
        return open(path, encoding="utf-8").read().strip()
    except OSError:
        return ""


def background_id():
    """Saved desktop picture. Empty when nothing has been chosen."""
    script = _background_script()
    if os.access(script, os.X_OK):
        try:
            value = subprocess.check_output([script, "current"], text=True).strip()
        except (OSError, subprocess.CalledProcessError):
            value = ""
        if value:
            return value
    return _background_state()


def background_path(command):
    script = _background_script()
    if not os.access(script, os.X_OK):
        return ""
    try:
        path = subprocess.check_output([script, command], text=True).strip()
    except (OSError, subprocess.CalledProcessError):
        return ""
    return path if path and os.path.isfile(path) else ""


def desktop_images():
    """Sway uses the shared picture. Hyprland may use its hue-shifted copy."""
    sway = background_path("path")
    hypr = background_path("hypr-path")
    fallback = os.path.expanduser("~/.local/share/backgrounds/mandelbrot.png")
    if not sway and os.path.isfile(fallback):
        sway = fallback
    if not hypr:
        hypr = sway
    return sway, hypr


def rewrite_prefixed(path, prefix, value):
    if not os.path.isfile(path):
        return
    lines = open(path, encoding="utf-8").read().splitlines()
    found = False
    rewritten = []
    for line in lines:
        stripped = line.lstrip()
        if stripped.startswith(prefix):
            indent = line[: len(line) - len(stripped)]
            rewritten.append(f"{indent}{prefix}{value}")
            found = True
        else:
            rewritten.append(line)
    if not found:
        rewritten.append(prefix + value)
    with open(path, "w", encoding="utf-8") as handle:
        handle.write("\n".join(rewritten) + "\n")


def lock_configs():
    config = config_home()
    return (
        os.path.join(config, "swaylock", "config"),
        os.path.join(config, "hypr", "hyprlock.conf"),
    )


def point_locks(sway_image, hypr_image):
    swaylock, hyprlock = lock_configs()
    if sway_image:
        rewrite_prefixed(swaylock, "image=", sway_image)
    if hypr_image:
        rewrite_prefixed(hyprlock, "path = ", hypr_image)


def apply_indicator(colors):
    """Point the swaylock ring at the picture that is about to show."""
    swaylock, _hyprlock = lock_configs()
    for key, value in colors.items():
        rewrite_prefixed(swaylock, key + "=", value)


def write_png(surface, path):
    directory = os.path.dirname(path)
    if directory:
        os.makedirs(directory, exist_ok=True)
    surface.write_to_png(path)


def run_cli(program, modes, label_for, apply, preview):
    cmd = sys.argv[1] if len(sys.argv) > 1 else "apply"
    mode_list = "|".join(modes)
    if cmd == "current":
        print(read_mode(modes))
        return 0
    if cmd == "set":
        mode = sys.argv[2] if len(sys.argv) > 2 else ""
        if mode not in modes:
            print(f"usage: {program} set {mode_list}", file=sys.stderr)
            return 2
        write_mode(mode)
        apply(mode, True)
        label = label_for(mode)
        notify("Lock", label)
        print(label)
        return 0
    if cmd == "sync":
        mode = read_mode(modes)
        if mode == "desktop":
            apply(mode, False)
        return 0
    if cmd == "preview":
        mode = sys.argv[2] if len(sys.argv) > 2 else "multi"
        if len(sys.argv) > 3:
            dest = sys.argv[3]
        elif mode == "coffee":
            dest = "/tmp/coffee-break-preview.png"
        else:
            dest = "/tmp/glyph-rain-preview.png"
        preview(mode, dest)
        print(dest)
        return 0
    if cmd == "apply":
        apply(read_mode(modes), True)
        return 0
    print(
        f"usage: {program} [apply|current|sync|preview|set {mode_list}]",
        file=sys.stderr,
    )
    return 2


if __name__ == "__main__":
    print("lockcore is the shared library for lock-rain and lock-coffee-break", file=sys.stderr)
    raise SystemExit(2)
