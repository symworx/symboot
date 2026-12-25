// Copyright (c) 2026, Nathaniel T. Berry
// Licensed under the Apache License, Version 2.0.

use std::{
    path::Path,
    process::Command,
};

use crate::{
    apply,
    manifest,
};

pub fn run(name: &str, assets: &Path, home: &Path, dry_run: bool) -> Result<(), String> {
    let manifest_path = assets.join(format!("desktops/{name}.toml"));
    if !manifest_path.is_file() {
        return Err(format!("unknown desktop {name}. Choose sway, hyprland, or gnome."));
    }
    if let Ok(os) = crate::detect::load() {
        refuse_fedora_session(&os.id, name)?;
    }
    let manifest = manifest::load(&manifest_path)?;
    if dry_run {
        println!("dry-run");
    }
    println!("desktop {name}");
    if !manifest.copy.is_empty() {
        let report = apply::run(&manifest, assets, home, dry_run)?;
        for line in &report.lines {
            println!("{line}");
        }
        println!(
            "done copied={} skipped={} removed={}",
            report.copied, report.skipped, report.removed
        );
    }
    match name {
        "sway" | "hyprland" => {
            run_script(assets, "desktops/foot/install.sh", dry_run)?;
            run_script_args(
                assets,
                "desktops/waybar/bin/bar-tools",
                &["text-size", "apply", "--quiet"],
                dry_run,
            )?;
        }
        "gnome" => {
            run_script(assets, "desktops/gnome/install-palettes.sh", dry_run)?;
            run_script(assets, "desktops/gnome/install-keybindings.sh", dry_run)?;
        }
        _ => {}
    }
    if name == "sway" {
        run_script(assets, "desktops/sway/bin/refresh-sway-binds", dry_run)?;
    }
    if name == "hyprland" {
        println!("packages not installed by this command:");
        println!(
            "  hyprland hyprland-guiutils waybar mako hyprlock hypridle hyprpaper xdg-desktop-portal-hyprland hyprpolkitagent grim slurp pavucontrol brightnessctl playerctl"
        );
    }
    Ok(())
}

fn refuse_fedora_session(os_id: &str, name: &str) -> Result<(), String> {
    // gnome installs the Foot themes as well as the Ptyxis palettes.
    if os_id == "omarchy" && matches!(name, "sway" | "hyprland" | "gnome") {
        return Err(format!(
            "refusing to copy the Fedora {name} desktop onto Omarchy. Omarchy owns Hyprland, Foot, and the theme."
        ));
    }
    Ok(())
}

fn run_script(assets: &Path, rel: &str, dry_run: bool) -> Result<(), String> {
    run_script_args(assets, rel, &[], dry_run)
}

fn run_script_args(assets: &Path, rel: &str, args: &[&str], dry_run: bool) -> Result<(), String> {
    let path = assets.join(rel);
    if !path.is_file() {
        return Err(format!("missing {}", path.display()));
    }
    if dry_run {
        if args.is_empty() {
            println!("run {rel}");
        } else {
            println!("run {rel} {}", args.join(" "));
        }
        return Ok(());
    }
    let status = Command::new("bash")
        .arg(&path)
        .args(args)
        .status()
        .map_err(|err| format!("run {rel}: {err}"))?;
    if status.success() {
        Ok(())
    } else {
        Err(format!("{rel} exited with {status}"))
    }
}

#[cfg(test)]
mod tests {
    use std::{
        fs,
        path::PathBuf,
        time::{
            SystemTime,
            UNIX_EPOCH,
        },
    };

    use super::{
        refuse_fedora_session,
        run,
    };
    use crate::manifest::load;

    #[test]
    fn desktop_manifests_point_at_files_in_this_repo() {
        let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
        for name in ["sway", "hyprland", "gnome"] {
            let manifest = load(&root.join(format!("desktops/{name}.toml"))).unwrap();
            assert_eq!(manifest.id, name);
            for spec in &manifest.copy {
                assert!(root.join(&spec.src).exists(), "{} missing {}", name, spec.src);
            }
            if name == "sway" {
                for dest in [
                    ".local/bin/sway-displays",
                    ".local/bin/sway-agents",
                    ".local/bin/volume-osd",
                    ".local/bin/brightness-osd",
                    ".local/bin/waybar-cores",
                    ".local/bin/waybar-privacy",
                    ".local/bin/waybar-wifi",
                    ".local/bin/bar-tools",
                    ".config/dunst/dunstrc",
                    ".config/rofi/purple.rasi",
                    ".local/share/themes/DeskPurple/gtk-4.0/gtk.css",
                    ".local/bin/volume-mixer",
                    ".local/share/backgrounds/mandelbrot.png",
                    ".config/swaylock/config",
                ] {
                    assert!(
                        manifest.copy.iter().any(|spec| spec.dest == dest),
                        "sway manifest missing {dest}"
                    );
                }
            }
        }
    }

    #[test]
    fn dry_run_lists_sway_files_and_does_not_write() {
        let nanos = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
        let home = std::env::temp_dir().join(format!("symboot-desktop-{nanos}"));
        fs::create_dir_all(&home).unwrap();
        let assets = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
        match run("sway", &assets, &home, true) {
            Ok(()) => {}
            Err(err) => assert!(err.contains("Omarchy"), "{err}"),
        }
        assert!(!home.join(".config/waybar/config.jsonc").exists());
        assert!(!home.join(".config/hypr/hyprland.lua").exists());
        let _ = fs::remove_dir_all(&home);
    }

    #[test]
    fn fedora_sessions_refuse_omarchy() {
        let err = refuse_fedora_session("omarchy", "hyprland").unwrap_err();
        assert!(err.contains("Fedora hyprland"));
        assert!(refuse_fedora_session("omarchy", "sway").is_err());
        assert!(refuse_fedora_session("omarchy", "gnome").is_err());
        assert!(refuse_fedora_session("fedora", "hyprland").is_ok());
    }

    #[test]
    fn unknown_desktop_is_rejected() {
        let assets = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
        let err = run("kde", &assets, std::path::Path::new("/tmp"), true).unwrap_err();
        assert!(err.contains("unknown desktop"));
    }

    #[test]
    fn sway_refresh_is_part_of_the_desktop_copy() {
        let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
        let source = fs::read_to_string(root.join("src/desktop.rs")).unwrap();
        let script = fs::read_to_string(root.join("desktops/sway/bin/refresh-sway-binds")).unwrap();
        assert!(source.contains("desktops/sway/bin/refresh-sway-binds"));
        assert!(source.contains("text-size"));
        assert!(script.contains("bindsym"));
        assert!(!script.contains("swaymsg reload"));
        assert!(!script.contains("exec_always"));
    }

    #[test]
    fn hyprland_window_classes_use_org_symworx() {
        let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
        let lua = fs::read_to_string(root.join("desktops/hyprland/config/hypr/hyprland.lua")).unwrap();
        let keys = fs::read_to_string(root.join("desktops/hyprland/bin/hypr-keys")).unwrap();
        assert!(lua.contains("org\\\\.symworx\\\\.HyprKeybinds"));
        assert!(lua.contains("org\\\\.symworx\\\\.HyprWindows"));
        assert!(lua.contains("org\\\\.symworx\\\\.HyprBackdrop"));
        assert!(!lua.contains("ntberry"));
        assert!(keys.contains("application_id=\"org.symworx.HyprKeybinds\""));
        assert!(!keys.contains("ntberry"));
    }

    #[test]
    fn sway_theme_chord_matches_gnome() {
        let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
        let theme = fs::read_to_string(root.join("desktops/sway/config.d/theme.conf")).unwrap();
        let gnome = fs::read_to_string(root.join("desktops/gnome/install-keybindings.sh")).unwrap();
        let manifest = fs::read_to_string(root.join("desktops/sway.toml")).unwrap();
        assert!(theme.contains("bindsym Ctrl+Mod1+Shift+t exec ~/.local/bin/cycle-ptyxis-palette next"));
        assert!(theme.contains("bindsym Ctrl+Mod1+Shift+p exec ~/.local/bin/cycle-ptyxis-palette prev"));
        assert!(gnome.contains("\"<Control><Alt><Shift>t\""));
        assert!(gnome.contains("\"<Control><Alt><Shift>p\""));
        assert!(manifest.contains("desktops/gnome/cycle-ptyxis-palette.sh"));
        assert!(manifest.contains("dest = \".local/bin/cycle-ptyxis-palette\""));
        let script = fs::read_to_string(root.join("desktops/gnome/cycle-ptyxis-palette.sh")).unwrap();
        let launch = fs::read_to_string(root.join("desktops/waybar/bin/waybar-launch")).unwrap();
        assert!(script.contains(
            "theme-day\n  theme-dark\n  theme-unicorn\n  theme-unicorn-pearl\n  theme-rosepine\n  theme-ristretto"
        ));
        assert!(launch.contains(
            "theme_ids=(theme-day theme-dark theme-unicorn theme-unicorn-pearl theme-rosepine theme-ristretto)"
        ));
        assert!(launch.contains("ids=(ristretto mandelbrot midnight)"));
        assert!(!script.contains("bar-tools"));
        assert!(!launch.contains("chrome apply"));
        assert!(!script.contains("SIGUSR"));
    }

    #[test]
    fn sway_lock_picks_a_new_coffee_phrase() {
        let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
        let shared = fs::read_to_string(root.join("desktops/sway/config.d/shared.conf")).unwrap();
        let rain = fs::read_to_string(root.join("desktops/sway/bin/lock-rain")).unwrap();
        assert!(shared.contains("bindsym $mod+Ctrl+l exec ~/.local/bin/lock-rain lock"));
        assert!(rain.contains("def lock_screen()"));
        assert!(rain.contains("paint_coffee(lockcore.image_path(\"coffee-break.png\"))"));
        assert!(rain.contains("os.execvp(\"swaylock\", [\"swaylock\", \"-f\"])"));
        let idle = fs::read_to_string(root.join("desktops/sway/config.d/90-swayidle.conf")).unwrap();
        assert!(idle.contains("$HOME/.local/bin/lock-rain lock"));
        assert!(!idle.contains("swaylock -f"));
    }

    #[test]
    fn sway_bar_tracks_privacy_and_usage() {
        let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
        let bar = fs::read_to_string(root.join("desktops/waybar/config.jsonc")).unwrap();
        let style = fs::read_to_string(root.join("desktops/waybar/style.css")).unwrap();
        let agents = fs::read_to_string(root.join("desktops/sway/config.d/agents.conf")).unwrap();
        let launch = fs::read_to_string(root.join("desktops/waybar/bin/waybar-launch")).unwrap();
        assert!(bar.contains("\"exec\": \"waybar-privacy\""));
        assert!(bar.contains("\"custom/privacy\""));
        assert!(bar.contains("\"custom/usage\""));
        assert!(bar.contains("\"on-click\": \"usage-bar toggle\""));
        assert!(!bar.contains("click-to-reveal"));
        assert!(!bar.contains("group/usage"));
        assert!(style.contains("icons/chip.svg"));
        assert!(bar.contains("\"exec\": \"waybar-wifi\""));
        assert!(bar.contains("\"nm-applet\": false"));
        assert!(style.contains("icons/wifi-ok.svg"));
        assert!(style.contains("#battery.plugged"));
        assert!(style.contains("#battery.not-charging"));
        assert!(bar.contains("\"exec\": \"bar-tools coffee-icon\""));
        assert!(style.contains("icons/coffee.svg"));
        assert!(style.contains("icons/coffee-on.svg"));
        assert!(style.contains("#custom-coffee.on"));
        assert!(!style.contains("coffee-steam"));
        assert!(bar.contains("\"on-click\": \"waybar-launch power\""));
        assert!(bar.contains("\"on-click\": \"volume-mixer\""));
        assert!(launch.contains("volume-mixer"));
        assert!(launch.contains("GTK_THEME=DeskPurple"));
        assert!(style.contains("icons/speaker-disabled.svg"));
        assert!(launch.contains("waybar/icons/remind.svg"));
        assert!(!launch.contains("appointment-soon-symbolic"));
        let volume = fs::read_to_string(root.join("desktops/sway/bin/volume-osd")).unwrap();
        let bright = fs::read_to_string(root.join("desktops/sway/bin/brightness-osd")).unwrap();
        assert!(volume.contains("rgba(230, 217, 219, 0.98); /* osd-bg */"));
        assert!(volume.contains("border-radius: 12px"));
        assert!(bright.contains("rgba(230, 217, 219, 0.98); /* osd-bg */"));
        assert!(bright.contains("border-radius: 12px"));
        assert!(launch.contains("Power saver"));
        assert!(launch.contains("High performance"));
        assert!(!style.contains("coffee-pixel"));
        assert!(!launch.contains("coffee_menu"));
        let left = bar.split("\"modules-left\"").nth(1).unwrap();
        let left_block = left.split(']').next().unwrap();
        assert!(left_block.contains("custom/launch"));
        assert!(!left_block.contains("custom/theme"));
        assert!(bar.contains("\"exec\": \"bar-tools menu-icon\""));
        assert!(bar.contains("\"on-click\": \"waybar-launch\""));
        assert!(!bar.contains("waybar-launch theme"));
        assert!(style.contains("#custom-launch"));
        assert!(style.contains("icons/theme.svg"));
        assert!(!style.contains("#custom-theme"));
        assert!(launch.contains("Dot menu"));
        assert!(!launch.contains("Circle menu"));
        assert!(launch.contains("waybar/icons/menu"));
        let tools = fs::read_to_string(root.join("desktops/waybar/bin/bar-tools")).unwrap();
        assert!(tools.contains("paint_menu_icons"));
        assert!(tools.contains("menu_icon_color"));
        assert!(tools.contains("opposite lightness"));
        assert!(tools.contains("rgba(230, 217, 219, 100%)"));
        assert!(tools.contains("rgba(232, 238, 248, 100%)"));
        assert!(tools.contains("rgba(236, 236, 238, 100%)"));
        assert!(tools.contains("rgba(48, 48, 52, 0.94)"));
        assert!(left_block.contains("sway/workspaces"));
        assert!(!left_block.contains("custom/agents"));
        assert!(!left_block.contains("custom/coffee"));
        let right = bar.split("\"modules-right\"").nth(1).unwrap();
        let right_block = right.split(']').next().unwrap();
        let privacy_at = right_block.find("custom/privacy").unwrap();
        let usage_at = right_block.find("custom/usage").unwrap();
        let coffee_at = right_block.find("custom/coffee").unwrap();
        let agents_at = right_block.find("custom/agents").unwrap();
        let battery_at = right_block.find("battery").unwrap();
        assert!(privacy_at < usage_at && usage_at < coffee_at);
        assert!(coffee_at < agents_at && agents_at < battery_at);
        assert!(style.contains("icons/robot.svg"));
        assert!(!bar.contains("hide-leader-when-expanded"));
        assert!(!launch.contains("Hide usage"));
        assert!(!launch.contains("Show usage"));
        assert!(style.contains("#custom-privacy"));
        assert!(style.contains("#custom-privacy.attention"));
        assert!(agents.contains("exec ~/.local/bin/sway-agents"));
        let agents_bin = fs::read_to_string(root.join("desktops/sway/bin/sway-agents")).unwrap();
        assert!(agents_bin.contains("location: center"));
        assert!(agents_bin.contains("anchor: center"));
        assert!(launch.contains("location: center"));
        assert!(!launch.contains("location: northwest"));
        assert!(!launch.contains("location: northeast"));
        assert!(volume.contains("Edge.TOP"));
        assert!(volume.contains("Edge.RIGHT"));
        assert!(!volume.contains("Edge.BOTTOM"));
        assert!(bright.contains("Edge.TOP"));
        assert!(bright.contains("Edge.RIGHT"));
        assert!(bar.contains("\"custom/agents\""));
        assert!(bar.contains("bar-tools agents-icon"));
        assert!(bar.contains("\"on-click\": \"sway-agents\""));
        assert!(style.contains("9pt; /* text-size */"));
        assert!(launch.contains("Text size"));
        assert!(launch.contains("Space ›"));
        assert!(launch.contains("Stay awake"));
        assert!(launch.contains("-show-icons"));
        assert!(bar.contains("\"modules-center\": [\"clock\", \"custom/spotify\"]"));
        assert!(bar.contains("\"exec\": \"spotify-now\""));
        assert!(bar.contains("spotify-now toggle"));
        assert!(style.contains("#custom-spotify"));
        assert!(launch.contains("Super+Shift+Alt+M"));
        assert!(launch.contains("Super+Shift+N"));
        assert!(launch.contains("Super+Return"));
        assert!(launch.contains("Look ›"));
        assert!(launch.contains("-kb-move-char-back \"Control+b\""));
        assert!(launch.contains("-kb-custom-1 \"Left,Super+h\""));
        assert!(launch.contains("Capture ›"));
        assert!(launch.contains("kb-custom-2 \"Right,Super+l\""));
        assert!(launch.contains("kb-custom-3 \"Escape\""));
        assert!(!launch.contains("Shift+M "));
        assert!(launch.contains("emacs-launch"));
        assert!(launch.contains("Hide song"));
        assert!(launch.contains("Show song"));
        let now = fs::read_to_string(root.join("desktops/waybar/bin/spotify-now")).unwrap();
        assert!(now.contains("com.spotify.Client"));
        assert!(now.contains("song-title"));
        let music = fs::read_to_string(root.join("desktops/sway/config.d/music.conf")).unwrap();
        assert!(music.contains("$mod+Shift+Mod1+m exec ~/.local/bin/spotify-now launch"));
        let lua = fs::read_to_string(root.join("desktops/hyprland/config/hypr/hyprland.lua")).unwrap();
        let battery = fs::read_to_string(root.join("desktops/sway/config.d/battery.conf")).unwrap();
        assert!(battery.contains("exec_always ~/.local/bin/bar-tools battery watch"));
        assert!(lua.contains("bar-tools battery watch"));
        assert!(tools.contains("Battery at 20%"));
        assert!(tools.contains("Battery at 10%"));
        assert!(tools.contains("Battery at 5%"));
        assert!(tools.contains("Battery at 2%"));
        assert!(lua.contains("spotify-now launch"));
        let keys = fs::read_to_string(root.join("desktops/hyprland/bin/hypr-keys")).unwrap();
        assert!(keys.contains("Super+Shift+Alt+M"));
        assert!(keys.contains("Super+Shift+N"));
        assert!(lua.contains("emacs-launch"));
        let emacs_conf = fs::read_to_string(root.join("desktops/sway/config.d/emacs.conf")).unwrap();
        assert!(emacs_conf.contains("$mod+Shift+n exec ~/.local/bin/emacs-launch"));
        let menu_conf = fs::read_to_string(root.join("desktops/sway/config.d/menu.conf")).unwrap();
        assert!(menu_conf.contains("$mod+d exec ~/.local/bin/waybar-launch"));
        assert!(menu_conf.contains("$mod+Ctrl+g exec ~/.local/bin/waybar-launch do"));
        assert!(menu_conf.contains("$mod+Ctrl+d exec ~/.local/bin/waybar-launch --apps"));
        assert!(menu_conf.contains("$mod+Mod1+space exec ~/.local/bin/waybar-launch --apps"));
        assert!(menu_conf.contains("--no-repeat $mod+space exec ~/.local/bin/waybar-launch"));
        assert!(menu_conf.contains("$mod+space exec ~/.local/bin/waybar-launch"));
        assert!(launch.contains("Rofi already running"));
        assert!(launch.contains("Super+Ctrl+G         Do list"));
        assert_eq!(launch.matches("Super+Ctrl+C         Stay awake").count(), 2);
        let awake = fs::read_to_string(root.join("desktops/sway/config.d/awake.conf")).unwrap();
        assert!(awake.contains("$mod+Ctrl+c exec ~/.local/bin/bar-tools awake toggle"));
        assert!(lua.contains("CTRL + C"));
        assert!(lua.contains("bar-tools awake toggle"));
        assert!(keys.contains("Super+Ctrl+C"));
        assert!(!menu_conf.contains("unbindsym $mod+d"));
        assert!(launch.contains("Super+D              Dot menu"));
        let shared = fs::read_to_string(root.join("desktops/sway/config.d/shared.conf")).unwrap();
        assert!(shared.contains("$mod+Return exec foot"));
        assert!(shared.contains("$mod+Shift+f exec"));
        assert!(lua.contains("mainMod .. \" + Return\""));
        assert!(!lua.contains("mainMod .. \" + SHIFT + M\""));
        assert!(lua.contains("mainMod .. \" + D\""));
        assert!(lua.contains("CTRL + G"));
        assert!(lua.contains("waybar-launch do"));
        assert!(keys.contains("Super+Ctrl+G"));
        assert!(keys.contains("Super+Ctrl+D"));
        assert!(lua.contains("ALT + space"));
        let readme = fs::read_to_string(root.join("desktops/README.md")).unwrap();
        assert!(readme.contains("| Super+D | Dot menu"));
        assert!(readme.contains("| Super+Ctrl+G | Do list"));
        assert_eq!(
            readme
                .matches("| Super+Ctrl+C | Stay awake. Press again to allow idle |")
                .count(),
            2
        );
        assert!(readme.contains("| Super+Ctrl+D | App list"));
        let sway_toml = fs::read_to_string(root.join("desktops/sway.toml")).unwrap();
        let hypr_toml = fs::read_to_string(root.join("desktops/hyprland.toml")).unwrap();
        assert!(sway_toml.contains(".local/bin/spotify-now"));
        assert!(hypr_toml.contains(".local/bin/spotify-now"));
        assert!(sway_toml.contains(".local/bin/emacs-launch"));
        assert!(hypr_toml.contains(".local/bin/emacs-launch"));
    }

    #[test]
    fn usage_strip_reads_remote_hosts() {
        let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
        let usage = fs::read_to_string(root.join("desktops/waybar/usage.jsonc")).unwrap();
        let remote = fs::read_to_string(root.join("desktops/waybar/usage-remote.jsonc")).unwrap();
        let style = fs::read_to_string(root.join("desktops/waybar/usage.css")).unwrap();
        let launcher = fs::read_to_string(root.join("desktops/waybar/bin/usage-bar")).unwrap();
        let modules = usage.split("\"modules-right\"").nth(1).unwrap();
        let block = modules.split(']').next().unwrap();
        assert!(!block.contains("custom/remote"));
        assert!(block.contains("custom/cores"));
        assert!(!block.contains("memory"));
        assert!(!block.contains("custom/gpu"));
        assert!(style.contains("#custom-cores,\n#custom-remote.on"));
        assert!(usage.contains("\"height\": 44"));
        assert!(usage.contains("\"margin-top\": 4"));
        assert!(remote.contains("\"margin-top\": 54"));
        assert!(!remote.contains("\"height\""));
        assert!(remote.contains("\"exec\": \"waybar-remote\""));
        assert!(launcher.contains("exec_bar usage-remote"));
        assert!(launcher.contains("stop_named usage-remote"));
        let check = std::process::Command::new(root.join("desktops/waybar/bin/usage-bar"))
            .arg("--self-test")
            .output()
            .unwrap();
        let report = String::from_utf8_lossy(&check.stdout);
        assert!(
            check.status.success(),
            "{report}{}",
            String::from_utf8_lossy(&check.stderr)
        );
        assert!(report.contains("usage-bar self-test ok"));
        let readme = fs::read_to_string(root.join("desktops/README.md")).unwrap();
        assert_eq!(readme.matches("This machine's usage under the bar.").count(), 2);
        let keys = fs::read_to_string(root.join("desktops/waybar/bin/waybar-launch")).unwrap();
        assert_eq!(keys.matches("This machine, then hosts").count(), 2);
        assert!(style.contains("#custom-remote.on"));
        assert!(style.contains("#custom-remote.off"));
        assert!(!style.contains("#custom-remote.on + #custom-cores"));
        for manifest in ["desktops/sway.toml", "desktops/hyprland.toml"] {
            let text = fs::read_to_string(root.join(manifest)).unwrap();
            assert!(text.contains("desktops/waybar/bin/waybar-remote"), "{manifest}");
            assert!(text.contains(".local/bin/waybar-remote"), "{manifest}");
            assert!(text.contains("desktops/waybar/usage-remote.jsonc"), "{manifest}");
        }
    }

    #[test]
    fn foot_only_cycle_steps_and_wraps() {
        let home = palette_home("theme-unicorn");
        let bin = silent_tools(&home);
        let next = cycle(&home, &bin, &["next"], None);
        assert!(next.status.success(), "{}", next.stderr);
        assert_eq!(next.stdout.trim(), "Theme Unicorn Pearl");
        assert!(foot_include(&home).trim().ends_with("/themes/theme-unicorn-pearl"));
        assert!(next.notify.contains(" Foot "));
        assert!(!next.notify.contains("Ptyxis and Foot"));

        let listed = cycle(&home, &bin, &["list"], None);
        assert!(listed.status.success());
        assert!(listed.stdout.contains("* Theme Unicorn Pearl"));
        assert!(listed.stdout.contains("  Theme Day"));

        let earlier = palette_home("theme-day");
        let bin = silent_tools(&earlier);
        let prev = cycle(&earlier, &bin, &["prev"], None);
        assert!(prev.status.success(), "{}", prev.stderr);
        assert_eq!(prev.stdout.trim(), "Theme Ristretto");
        assert!(foot_include(&earlier).trim().ends_with("/themes/theme-ristretto"));
        let _ = fs::remove_dir_all(earlier.parent().unwrap());

        let last = palette_home("theme-ristretto");
        let bin = silent_tools(&last);
        let wrapped = cycle(&last, &bin, &["next"], None);
        assert!(wrapped.status.success(), "{}", wrapped.stderr);
        assert!(foot_include(&last).trim().ends_with("/themes/theme-day"));
        let _ = fs::remove_dir_all(home.parent().unwrap());
        let _ = fs::remove_dir_all(last.parent().unwrap());
    }

    #[test]
    fn cycle_without_ptyxis_or_foot_fails() {
        let nanos = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
        let home = std::env::temp_dir().join(format!("symboot-palette-{nanos}/home"));
        fs::create_dir_all(&home).unwrap();
        let bin = silent_tools(&home);
        let ran = cycle(&home, &bin, &["next"], None);
        assert!(!ran.status.success());
        assert!(ran.stderr.contains("No Ptyxis profile and no Foot theme include"));
        let _ = fs::remove_dir_all(home.parent().unwrap());
    }

    #[test]
    fn ptyxis_cycle_updates_profile_and_foot() {
        let home = palette_home("theme-day");
        let bin = silent_tools(&home);
        fs::write(bin.join("dconf"), "#!/bin/sh\nprintf \"%s\\n\" \"'abc-uuid'\"\n").unwrap();
        fs::write(
            bin.join("gsettings"),
            "#!/bin/sh\nif [ \"$1\" = get ]; then printf \"%s\\n\" \"'theme-dark'\"; exit 0; fi\nprintf '%s\\n' \"$4\" >> \"$GSETTINGS_LOG\"\n",
        )
        .unwrap();
        for name in ["dconf", "gsettings"] {
            let mut perms = fs::metadata(bin.join(name)).unwrap().permissions();
            use std::os::unix::fs::PermissionsExt;
            perms.set_mode(0o755);
            fs::set_permissions(bin.join(name), perms).unwrap();
        }
        let log = home.join("gsettings.log");
        let ran = cycle(&home, &bin, &["next"], Some(&log));
        assert!(ran.status.success(), "{}", ran.stderr);
        assert_eq!(ran.stdout.trim(), "Theme Unicorn");
        assert_eq!(fs::read_to_string(&log).unwrap().trim(), "theme-unicorn");
        assert!(foot_include(&home).trim().ends_with("/themes/theme-unicorn"));
        assert!(ran.notify.contains("Ptyxis and Foot"));
        let _ = fs::remove_dir_all(home.parent().unwrap());
    }

    struct Cycle {
        status: std::process::ExitStatus,
        stdout: String,
        stderr: String,
        notify: String,
    }

    fn repo_root() -> PathBuf {
        PathBuf::from(env!("CARGO_MANIFEST_DIR"))
    }

    fn palette_home(theme: &str) -> PathBuf {
        let nanos = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
        let home = std::env::temp_dir().join(format!("symboot-palette-{nanos}/home"));
        let themes = home.join(".config/foot/themes");
        fs::create_dir_all(&themes).unwrap();
        for id in [
            "theme-day",
            "theme-dark",
            "theme-unicorn",
            "theme-unicorn-pearl",
            "theme-rosepine",
            "theme-ristretto",
        ] {
            fs::write(themes.join(id), b"theme\n").unwrap();
        }
        let include = themes.join(theme);
        fs::write(
            home.join(".config/foot/foot.ini"),
            format!("font=monospace\ninclude={}\n", include.display()),
        )
        .unwrap();
        home
    }

    fn silent_tools(home: &std::path::Path) -> PathBuf {
        let bin = home.parent().unwrap().join("bin");
        fs::create_dir_all(&bin).unwrap();
        fs::write(bin.join("dconf"), "#!/bin/sh\nexit 1\n").unwrap();
        fs::write(bin.join("gsettings"), "#!/bin/sh\nexit 1\n").unwrap();
        fs::write(
            bin.join("notify-send"),
            "#!/bin/sh\nprintf '%s\\n' \"$*\" >> \"$NOTIFY_LOG\"\n",
        )
        .unwrap();
        for name in ["dconf", "gsettings", "notify-send"] {
            let mut perms = fs::metadata(bin.join(name)).unwrap().permissions();
            use std::os::unix::fs::PermissionsExt;
            perms.set_mode(0o755);
            fs::set_permissions(bin.join(name), perms).unwrap();
        }
        bin
    }

    fn foot_include(home: &std::path::Path) -> String {
        fs::read_to_string(home.join(".config/foot/foot.ini")).unwrap()
    }

    fn cycle(
        home: &std::path::Path,
        bin: &std::path::Path,
        args: &[&str],
        gsettings_log: Option<&std::path::Path>,
    ) -> Cycle {
        let notify_log = home.parent().unwrap().join("notify.log");
        let script = repo_root().join("desktops/gnome/cycle-ptyxis-palette.sh");
        let mut cmd = std::process::Command::new("bash");
        cmd.arg(&script)
            .args(args)
            .env("HOME", home)
            .env("XDG_CONFIG_HOME", home.join(".config"))
            .env("PATH", format!("{}:/usr/bin:/bin", bin.display()))
            .env("NOTIFY_LOG", &notify_log)
            .env_remove("SWAYSOCK")
            .env_remove("DBUS_SESSION_BUS_ADDRESS");
        if let Some(log) = gsettings_log {
            cmd.env("GSETTINGS_LOG", log);
        }
        let output = cmd.output().unwrap();
        let notify = fs::read_to_string(&notify_log).unwrap_or_default();
        Cycle {
            status: output.status,
            stdout: String::from_utf8(output.stdout).unwrap(),
            stderr: String::from_utf8(output.stderr).unwrap(),
            notify,
        }
    }
}
