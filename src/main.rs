// Copyright (c) 2026, Nathaniel T. Berry
// Licensed under the Apache License, Version 2.0.

mod apply;
mod boxes;
mod desktop;
mod detect;
mod feature;
mod hostpkg;
mod manifest;
mod ostree;

use std::{
    path::{
        Path,
        PathBuf,
    },
    process::ExitCode,
};

use clap::{
    Parser,
    Subcommand,
};

#[derive(Parser)]
#[command(
    name = "symboot",
    about = "Install this host. Sway Atomic builds the systools toolbox. CoreOS and Fedora Server use the post-boot path and do not build an ISO."
)]
struct Cli {
    #[command(subcommand)]
    cmd: Command,
}

#[derive(Subcommand)]
enum Command {
    /// Sway Atomic builds systools and copies session files.
    /// CoreOS and Fedora Server print the post-boot plan.
    /// `--packages` on Fedora Server runs the dnf list. No path builds an ISO.
    Install {
        /// Tree that contains the paths named in the host manifest.
        #[arg(long)]
        root: Option<PathBuf>,
        /// Print the file actions and the package lines. Write nothing.
        #[arg(long)]
        dry_run: bool,
        /// Layer missing packages for this atomic host, then stop. Does not reboot.
        #[arg(long)]
        ostree: bool,
        /// Install the dnf packages in hosts/server.toml. Fedora Server only.
        #[arg(long)]
        packages: bool,
        /// Copy the Sway session from this repo after the toolbox build.
        /// A new Sway Atomic machine does not need --root.
        #[arg(long)]
        desktop: Option<String>,
    },
    /// Copy one desktop from this repo: sway, hyprland, or gnome.
    Desktop {
        /// sway, hyprland, or gnome. gnome installs the terminal palettes.
        name: String,
        /// Print the file actions. Write nothing.
        #[arg(long)]
        dry_run: bool,
    },
    /// Copy this host's desktop session. No toolbox, no packages, no reboot.
    Update {
        /// sway, hyprland, or gnome. Defaults to this host's session.
        name: Option<String>,
        /// Print the file actions. Write nothing.
        #[arg(long)]
        dry_run: bool,
    },
    /// One post-boot tool or infer image from this host's manifest.
    Feature {
        #[command(subcommand)]
        action: FeatureCommand,
    },
}

#[derive(Subcommand)]
enum FeatureCommand {
    /// Tools and infer images this host can install.
    List,
    /// Install one tool or build one infer image.
    Install {
        /// ai-cli, ollama, infer-vulkan, infer-rocm, or infer-cuda.
        /// The host manifest decides which names exist.
        name: String,
        /// Print the command. Write nothing and build nothing.
        #[arg(long)]
        dry_run: bool,
        /// Install every AI CLI. Ollama and the infer images do not prompt.
        #[arg(long)]
        yes: bool,
    },
    /// Start one infer image. It listens on the Tailscale address.
    Start {
        /// infer-vulkan, infer-rocm, or infer-cuda, when this host lists it.
        name: String,
        /// Print the command. Do not start the container.
        #[arg(long)]
        dry_run: bool,
    },
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(err) => {
            eprintln!("symboot: {err}");
            ExitCode::from(1)
        }
    }
}

fn run() -> Result<(), String> {
    let cli = Cli::parse();
    match cli.cmd {
        Command::Install {
            root,
            dry_run,
            ostree,
            packages,
            desktop,
        } => install(root, dry_run, ostree, packages, desktop),
        Command::Desktop { name, dry_run } => {
            let assets = find_assets()?;
            let home = home_dir()?;
            desktop::run(&name, &assets, &home, dry_run)
        }
        Command::Update { name, dry_run } => update(name, dry_run),
        Command::Feature { action } => feature_cmd(action),
    }
}

fn feature_cmd(action: FeatureCommand) -> Result<(), String> {
    let assets = find_assets()?;
    let os = detect::load()?;
    let manifest = manifest::load(&assets.join(host_manifest(&os.id, &os.variant_id)?))?;
    match action {
        FeatureCommand::List => {
            let listed = feature::names(&manifest);
            if listed.is_empty() {
                println!("this host has no post-boot features");
                return Ok(());
            }
            for name in listed {
                println!("{name}");
            }
            Ok(())
        }
        FeatureCommand::Install { name, dry_run, yes } => {
            let chosen = feature::classify(&manifest, &name)?;
            let argv = feature::install_argv(&chosen, yes);
            println!("{}", argv.join(" "));
            if dry_run {
                return Ok(());
            }
            feature::run(&assets, &argv)
        }
        FeatureCommand::Start { name, dry_run } => {
            let chosen = feature::classify(&manifest, &name)?;
            let argv = feature::start_argv(&chosen)?;
            let script = assets.join(&argv[0]);
            if !script.is_file() {
                return Err(format!("missing {}", script.display()));
            }
            println!("{}", argv.join(" "));
            if dry_run {
                return Ok(());
            }
            feature::run(&assets, &argv)
        }
    }
}

fn update(name: Option<String>, dry_run: bool) -> Result<(), String> {
    let assets = find_assets()?;
    let home = home_dir()?;
    let os = detect::load()?;
    let names = update_names(os.variant_id.as_str(), &home, name.as_deref())?;
    for session in &names {
        desktop::run(session, &assets, &home, dry_run)?;
    }
    Ok(())
}

fn update_names(variant_id: &str, home: &Path, explicit: Option<&str>) -> Result<Vec<String>, String> {
    if let Some(name) = explicit {
        if name.is_empty() {
            return Err("name a desktop: sway, hyprland, or gnome".into());
        }
        return Ok(vec![name.to_string()]);
    }
    let mut names = Vec::new();
    if variant_id == "sway-atomic" {
        names.push("sway".to_string());
    }
    if home.join(".config/hypr/hyprland.lua").is_file() {
        names.push("hyprland".to_string());
    }
    if names.is_empty() {
        return Err("this host has no desktop session. Pass sway, hyprland, or gnome.".into());
    }
    Ok(names)
}

fn install(
    root: Option<PathBuf>,
    dry_run: bool,
    do_ostree: bool,
    packages: bool,
    desktop: Option<String>,
) -> Result<(), String> {
    if do_ostree && packages {
        return Err("pass either --ostree or --packages, not both".into());
    }
    let os = detect::load()?;
    install_os(os, root, dry_run, do_ostree, packages, desktop)
}

fn install_os(
    os: detect::OsRelease,
    root: Option<PathBuf>,
    dry_run: bool,
    do_ostree: bool,
    packages: bool,
    desktop: Option<String>,
) -> Result<(), String> {
    let assets = find_assets()?;
    let manifest = manifest::load(&assets.join(host_manifest(&os.id, &os.variant_id)?))?;
    match manifest.id.as_str() {
        "sway" => install_sway(
            manifest,
            os,
            assets,
            InstallRequest {
                root,
                dry_run,
                do_ostree,
                packages,
                desktop,
            },
        ),
        "coreos" | "server" => install_post_boot(
            &manifest,
            root.is_some(),
            dry_run,
            do_ostree,
            packages,
            desktop.as_deref(),
        ),
        other => Err(format!("hosts manifest {other} has no installer")),
    }
}

fn host_manifest(id: &str, variant_id: &str) -> Result<&'static str, String> {
    match variant_id {
        "sway-atomic" => Ok("hosts/sway.toml"),
        "coreos" => Ok("hosts/coreos.toml"),
        "server" => Ok("hosts/server.toml"),
        _ => Err(format!(
            "this host is {id} (VARIANT_ID={variant_id}). symboot install applies sway-atomic, coreos, and server"
        )),
    }
}

struct InstallRequest {
    root: Option<PathBuf>,
    dry_run: bool,
    do_ostree: bool,
    packages: bool,
    desktop: Option<String>,
}

fn install_sway(
    manifest: manifest::Manifest,
    os: detect::OsRelease,
    assets: PathBuf,
    request: InstallRequest,
) -> Result<(), String> {
    if request.packages {
        return Err("Sway Atomic layers packages with --ostree".into());
    }
    let session = choose_session(request.desktop.as_deref(), request.root.is_some())?;
    if os.variant_id != manifest.variant_id {
        return Err(format!(
            "this host is {} (VARIANT_ID={}). symboot install currently applies {}",
            os.id, os.variant_id, manifest.variant_id
        ));
    }
    let explicit_root = request.root.is_some();
    let files_root = request.root.unwrap_or_else(|| assets.clone());
    let home = home_dir()?;
    if request.dry_run {
        println!("dry-run");
    }
    println!("host {} ({})", manifest.id, os.variant_id);
    boxes::ensure(&assets, &home, request.dry_run)?;
    match session {
        SessionFiles::SwayDesktop => desktop::run("sway", &assets, &home, request.dry_run)?,
        SessionFiles::Private => {
            if apply::sources_present(&manifest, &files_root) {
                let report = apply::run(&manifest, &files_root, &home, request.dry_run)?;
                for line in &report.lines {
                    println!("{line}");
                }
                println!(
                    "done copied={} skipped={} removed={}",
                    report.copied, report.skipped, report.removed
                );
            } else if explicit_root {
                apply::run(&manifest, &files_root, &home, request.dry_run)?;
            } else {
                println!("session files are not in this checkout");
                println!("re-run with --root <private host tree> or --desktop sway");
            }
        }
    }
    if request.dry_run {
        for (pkg, present) in ostree::classify(&manifest.ostree.packages) {
            if present {
                println!("ostree keep {pkg}");
            } else {
                println!("ostree layer {pkg}");
            }
        }
    } else if request.do_ostree {
        ostree::apply(&manifest.ostree.packages)?;
    } else {
        println!("ostree not requested");
    }
    Ok(())
}

fn install_post_boot(
    manifest: &manifest::Manifest,
    explicit_root: bool,
    dry_run: bool,
    do_ostree: bool,
    packages: bool,
    desktop: Option<&str>,
) -> Result<(), String> {
    reject_post_boot(manifest, desktop, explicit_root, do_ostree, packages)?;
    if !manifest.post_boot.images.is_empty() && manifest.post_boot.runtime != "podman" {
        let got = if manifest.post_boot.runtime.is_empty() {
            "none"
        } else {
            manifest.post_boot.runtime.as_str()
        };
        return Err(format!("{} post-boot images use podman (got {got})", manifest.id));
    }
    if dry_run {
        println!("dry-run");
        for line in post_boot_lines(manifest) {
            println!("{line}");
        }
        return Ok(());
    }
    println!("host {} ({})", manifest.id, manifest.variant_id);
    match manifest.packages.manager.as_str() {
        "image" => println!("packages stay in the OS image"),
        "dnf" if packages => {
            println!("{}", hostpkg::dnf_install(&manifest.packages.names).join(" "));
            hostpkg::apply(&manifest.packages.names, &manifest.services.enable)?;
        }
        "dnf" => println!("dnf not requested"),
        other => return Err(format!("unknown package manager {other}")),
    }
    println!("Install one feature with: symboot feature install <name>");
    println!("From a fresh clone: scripts/setup.sh --only <name> --yes");
    Ok(())
}

fn reject_post_boot(
    manifest: &manifest::Manifest,
    desktop: Option<&str>,
    explicit_root: bool,
    do_ostree: bool,
    packages: bool,
) -> Result<(), String> {
    if desktop.is_some() {
        return Err(format!(
            "symboot install --desktop applies sway-atomic. This host is {}.",
            manifest.variant_id
        ));
    }
    if explicit_root {
        return Err("--root is the private desktop tree. This host has no session copy.".into());
    }
    if do_ostree {
        return Err(format!("{} does not layer rpm-ostree packages", manifest.id));
    }
    if packages && manifest.packages.manager != "dnf" {
        return Err(format!("{} keeps packages in the OS image", manifest.id));
    }
    Ok(())
}

fn post_boot_lines(manifest: &manifest::Manifest) -> Vec<String> {
    let mut lines = Vec::new();
    lines.push(format!("host {} ({})", manifest.id, manifest.variant_id));
    lines.push("=== 1. project directory ===".to_string());
    lines.push("would ask: primary project directory [~/worx]".to_string());
    lines.push("=== 2. packages ===".to_string());
    match manifest.packages.manager.as_str() {
        "dnf" => {
            lines.push(format!(
                "would run: {}",
                hostpkg::dnf_install(&manifest.packages.names).join(" ")
            ));
            if !manifest.services.enable.is_empty() {
                lines.push(format!(
                    "would run: {}",
                    hostpkg::enable_units(&manifest.services.enable).join(" ")
                ));
            }
        }
        "image" => lines.push("packages stay in the OS image".to_string()),
        other => lines.push(format!("unknown package manager {other}")),
    }
    lines.push("=== 3. tools ===".to_string());
    if manifest.post_boot.tools.iter().any(|name| name == "ai-cli") {
        lines.push("would ask: tools/install-ai-cli.sh".to_string());
    }
    if manifest.post_boot.tools.iter().any(|name| name == "ollama") {
        lines.push("would ask: tools/install-ollama.sh".to_string());
    } else {
        lines.push("ollama skipped; /usr is immutable. The infer image is the runtime.".to_string());
    }
    lines.push("=== 4. desktop ===".to_string());
    lines.push("desktop skipped".to_string());
    lines.push("=== 5. images ===".to_string());
    for image in &manifest.post_boot.images {
        lines.push(format!("would ask: podman build -t {image} containers/{image}"));
    }
    lines
}

#[derive(Debug)]
enum SessionFiles {
    Private,
    SwayDesktop,
}

fn choose_session(desktop: Option<&str>, explicit_root: bool) -> Result<SessionFiles, String> {
    match (desktop, explicit_root) {
        (Some(_), true) => Err("pass either --root or --desktop, not both".into()),
        (Some("sway"), false) => Ok(SessionFiles::SwayDesktop),
        (Some(name), false) => Err(format!("symboot install --desktop currently applies sway (got {name})")),
        (None, _) => Ok(SessionFiles::Private),
    }
}

fn home_dir() -> Result<PathBuf, String> {
    std::env::var_os("HOME")
        .map(PathBuf::from)
        .filter(|path| !path.as_os_str().is_empty())
        .ok_or_else(|| "HOME is not set".to_string())
}

fn find_assets() -> Result<PathBuf, String> {
    let mut starts = Vec::new();
    if let Ok(cwd) = std::env::current_dir() {
        starts.push(cwd);
    }
    if let Ok(exe) = std::env::current_exe() {
        if let Some(parent) = exe.parent() {
            starts.push(parent.to_path_buf());
        }
    }
    for start in starts {
        let mut dir = start;
        loop {
            if dir.join("hosts/sway.toml").is_file() {
                return Ok(dir);
            }
            if !dir.pop() {
                break;
            }
        }
    }
    Err("hosts/sway.toml not found. Run symboot from a symboot checkout.".into())
}

#[cfg(test)]
mod tests {
    use super::{
        choose_session,
        host_manifest,
        manifest,
        post_boot_lines,
        reject_post_boot,
        update_names,
    };

    #[test]
    fn install_desktop_sway_uses_this_repo() {
        let session = choose_session(Some("sway"), false).unwrap();
        assert!(matches!(session, super::SessionFiles::SwayDesktop));
    }

    #[test]
    fn install_desktop_rejects_a_private_root() {
        let err = choose_session(Some("sway"), true).unwrap_err();
        assert!(err.contains("not both"));
    }

    #[test]
    fn install_desktop_rejects_hyprland() {
        let err = choose_session(Some("hyprland"), false).unwrap_err();
        assert!(err.contains("currently applies sway"));
    }

    #[test]
    fn update_names_follow_the_host() {
        let home = std::env::temp_dir().join(format!("symboot-update-names-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&home);
        assert_eq!(
            update_names("sway-atomic", &home, None).unwrap(),
            vec!["sway".to_string()]
        );
        assert!(update_names("server", &home, None).is_err());
        std::fs::create_dir_all(home.join(".config/hypr")).unwrap();
        std::fs::write(home.join(".config/hypr/hyprland.lua"), "").unwrap();
        assert_eq!(
            update_names("sway-atomic", &home, None).unwrap(),
            vec!["sway".to_string(), "hyprland".to_string()]
        );
        assert_eq!(
            update_names("silverblue", &home, None).unwrap(),
            vec!["hyprland".to_string()]
        );
        assert_eq!(
            update_names("server", &home, Some("gnome")).unwrap(),
            vec!["gnome".to_string()]
        );
        let _ = std::fs::remove_dir_all(&home);
    }

    #[test]
    fn host_manifest_selects_sway_coreos_and_server() {
        assert_eq!(host_manifest("fedora", "sway-atomic").unwrap(), "hosts/sway.toml");
        assert_eq!(host_manifest("fedora", "coreos").unwrap(), "hosts/coreos.toml");
        assert_eq!(host_manifest("fedora", "server").unwrap(), "hosts/server.toml");
        let err = host_manifest("fedora", "silverblue").unwrap_err();
        assert!(err.contains("sway-atomic, coreos, and server"));
    }

    #[test]
    fn coreos_plan_does_not_layer_or_install_ollama() {
        let manifest =
            manifest::load(&std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("hosts/coreos.toml")).unwrap();
        let body = post_boot_lines(&manifest).join("\n");
        assert!(body.contains("would ask: primary project directory [~/worx]"));
        assert!(body.contains("packages stay in the OS image"));
        assert!(body.contains("would ask: tools/install-ai-cli.sh"));
        assert!(body.contains("ollama skipped"));
        assert!(body.contains("podman build -t infer-vulkan containers/infer-vulkan"));
        assert!(!body.contains("infer-rocm"));
        assert!(!body.contains("infer-cuda"));
        assert!(!body.contains("dnf"));
        assert!(!body.contains("toolbox"));
        assert!(!body.contains("butane"));
        assert!(!body.contains("rpm-ostree"));
        let err = reject_post_boot(&manifest, Some("sway"), false, false, false).unwrap_err();
        assert!(err.contains("sway-atomic"));
        let err = reject_post_boot(&manifest, None, false, true, false).unwrap_err();
        assert!(err.contains("does not layer"));
        let err = reject_post_boot(&manifest, None, false, false, true).unwrap_err();
        assert!(err.contains("OS image"));
    }

    #[test]
    fn server_plan_uses_dnf_and_asks_for_ollama() {
        let manifest =
            manifest::load(&std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("hosts/server.toml")).unwrap();
        let body = post_boot_lines(&manifest).join("\n");
        assert!(body.contains("sudo dnf install -y podman cockpit-podman firewalld fwupd git tmux htop vim-enhanced"));
        assert!(body.contains("sudo systemctl enable --now firewalld.service cockpit.socket"));
        assert!(body.contains("would ask: tools/install-ollama.sh"));
        assert!(body.contains("desktop skipped"));
        assert!(!body.contains("butane"));
        assert!(reject_post_boot(&manifest, None, false, false, true).is_ok());
    }
}

#[cfg(test)]
mod script_tests {
    use std::{
        fs,
        io::Write,
        os::unix::fs::PermissionsExt,
        path::PathBuf,
        process::Command,
        time::{
            SystemTime,
            UNIX_EPOCH,
        },
    };

    fn repo() -> PathBuf {
        PathBuf::from(env!("CARGO_MANIFEST_DIR"))
    }

    fn scratch() -> PathBuf {
        let nanos = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
        let dir = std::env::temp_dir().join(format!("symboot-tools-{nanos}"));
        fs::create_dir_all(dir.join("home")).unwrap();
        fs::create_dir_all(dir.join("bin")).unwrap();
        dir
    }

    fn run(script: &str, dir: &std::path::Path, args: &[&str]) -> std::process::Output {
        Command::new("bash")
            .arg(repo().join(script))
            .args(args)
            .env("HOME", dir.join("home"))
            .env("PATH", format!("{}:/usr/bin:/bin", dir.join("bin").display()))
            .env("OLLAMA_BIN", dir.join("bin/ollama"))
            .output()
            .unwrap()
    }

    fn text(output: &std::process::Output) -> String {
        format!(
            "{}{}",
            String::from_utf8_lossy(&output.stdout),
            String::from_utf8_lossy(&output.stderr)
        )
    }

    #[test]
    fn ai_cli_dry_run_installs_only_the_named_tools() {
        let dir = scratch();
        let output = run("tools/install-ai-cli.sh", &dir, &["--dry-run", "grok", "codex"]);
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        assert!(body.contains("would install grok"));
        assert!(body.contains("would install codex"));
        assert!(!body.contains("would install claude"));
        assert!(!body.contains("would install kiro-cli"));
        assert!(body.contains("https://x.ai/cli/install.sh"));
        assert!(body.contains("https://chatgpt.com/codex/install.sh"));
        assert!(!body.contains("https://cli.kiro.dev/install"));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn ai_cli_reports_a_cli_that_is_already_installed() {
        let dir = scratch();
        let grok = dir.join("bin/grok");
        fs::write(&grok, "#!/bin/sh\necho grok 1.2.3\n").unwrap();
        let mut perms = fs::metadata(&grok).unwrap().permissions();
        perms.set_mode(0o755);
        fs::set_permissions(&grok, perms).unwrap();
        let output = run("tools/install-ai-cli.sh", &dir, &["--dry-run", "--all"]);
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        assert!(body.contains("grok already installed"));
        assert!(body.contains("would install claude"));
        assert!(body.contains("would install codex"));
        assert!(body.contains("would install kiro-cli"));
        assert!(body.contains("https://cli.kiro.dev/install"));
        assert!(!body.contains("https://x.ai/cli/install.sh"));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn atomic_setup_order_starts_with_the_project_directory() {
        let dir = scratch();
        fs::write(dir.join("os-release"), "ID=fedora\nVARIANT_ID=sway-atomic\n").unwrap();
        let marker = dir.join("called");
        for name in ["podman", "toolbox", "curl", "cargo", "symboot"] {
            fs::write(
                dir.join("bin").join(name),
                "#!/bin/sh\nprintf '%s\\n' \"$0\" >> \"$SETUP_CALLED\"\nexit 99\n",
            )
            .unwrap();
            let mut perms = fs::metadata(dir.join("bin").join(name)).unwrap().permissions();
            perms.set_mode(0o755);
            fs::set_permissions(dir.join("bin").join(name), perms).unwrap();
        }
        let output = Command::new("bash")
            .arg(repo().join("scripts/setup-atomic.sh"))
            .arg("--dry-run")
            .env("HOME", dir.join("home"))
            .env("PATH", format!("{}:/usr/bin:/bin", dir.join("bin").display()))
            .env("SETUP_OS_RELEASE", dir.join("os-release"))
            .env("SETUP_CALLED", &marker)
            .output()
            .unwrap();
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        let project = body.find("=== 1. project directory ===").unwrap();
        let systools = body.find("=== 2. systools ===").unwrap();
        let tools = body.find("=== 3. tools ===").unwrap();
        let desktop = body.find("=== 4. desktop ===").unwrap();
        let containers = body.find("=== 5. containers ===").unwrap();
        assert!(project < systools && systools < tools && tools < desktop && desktop < containers);
        assert!(body.contains("would ask: primary project directory [~/worx]"));
        assert!(body.contains("would run:") && body.contains("build-systools.sh"));
        assert!(body.contains("would ask: tools/install-ai-cli.sh"));
        assert!(body.contains("would ask: tools/install-ollama.sh"));
        assert!(body.contains("would run: symboot desktop sway"));
        assert!(body.contains("build-boxes.sh"));
        assert!(
            !marker.exists(),
            "dry-run invoked {}",
            fs::read_to_string(&marker).unwrap_or_default()
        );
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn atomic_setup_skips_sway_desktop_on_silverblue() {
        let dir = scratch();
        fs::write(dir.join("os-release"), "ID=fedora\nVARIANT_ID=silverblue\n").unwrap();
        let output = Command::new("bash")
            .arg(repo().join("scripts/setup-atomic.sh"))
            .arg("--dry-run")
            .env("HOME", dir.join("home"))
            .env("PATH", "/usr/bin:/bin")
            .env("SETUP_OS_RELEASE", dir.join("os-release"))
            .output()
            .unwrap();
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        assert!(body.contains("desktop skipped"));
        assert!(!body.contains("would run: symboot desktop sway"));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn atomic_setup_rejects_a_non_atomic_host() {
        let dir = scratch();
        fs::write(dir.join("os-release"), "ID=fedora\nVARIANT_ID=workstation\n").unwrap();
        let output = Command::new("bash")
            .arg(repo().join("scripts/setup-atomic.sh"))
            .arg("--dry-run")
            .env("HOME", dir.join("home"))
            .env("PATH", "/usr/bin:/bin")
            .env("SETUP_OS_RELEASE", dir.join("os-release"))
            .output()
            .unwrap();
        let body = text(&output);
        assert!(!output.status.success());
        assert!(body.contains("setup-atomic is for atomic Fedora"));
        assert!(!body.contains("=== 1. systools ==="));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn ollama_dry_run_asks_before_it_installs() {
        let dir = scratch();
        let mut skipped = Command::new("bash")
            .arg(repo().join("tools/install-ollama.sh"))
            .env("HOME", dir.join("home"))
            .env("PATH", "/usr/bin:/bin")
            .env("OLLAMA_BIN", dir.join("bin/ollama"))
            .env("OLLAMA_CONTAINERENV", dir.join("no-containerenv"))
            .stdin(std::process::Stdio::piped())
            .stdout(std::process::Stdio::piped())
            .stderr(std::process::Stdio::piped())
            .spawn()
            .unwrap();
        skipped.stdin.as_mut().unwrap().write_all(b"n\n").unwrap();
        let skipped = skipped.wait_with_output().unwrap();
        let body = text(&skipped);
        assert!(skipped.status.success(), "{body}");
        assert!(body.contains("No install selected."));
        assert!(!body.contains("would install"));

        let output = Command::new("bash")
            .arg(repo().join("tools/install-ollama.sh"))
            .args(["--yes", "--dry-run"])
            .env("HOME", dir.join("home"))
            .env("PATH", format!("{}:/usr/bin:/bin", dir.join("bin").display()))
            .env("OLLAMA_BIN", dir.join("bin/ollama"))
            .env("OLLAMA_CONTAINERENV", dir.join("no-containerenv"))
            .output()
            .unwrap();
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        assert!(body.contains("would install the latest Ollama release"));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn ollama_refuses_to_run_inside_a_toolbox() {
        let dir = scratch();
        let marker = dir.join("containerenv");
        fs::write(&marker, "").unwrap();
        let output = Command::new("bash")
            .arg(repo().join("tools/install-ollama.sh"))
            .env("HOME", dir.join("home"))
            .env("PATH", "/usr/bin:/bin")
            .env("OLLAMA_BIN", dir.join("bin/ollama"))
            .env("OLLAMA_CONTAINERENV", &marker)
            .output()
            .unwrap();
        let body = text(&output);
        assert!(!output.status.success(), "{body}");
        assert!(body.contains("Inside a toolbox. Install Ollama on the host."));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn hermes_dry_run_describes_the_container_and_does_not_start_it() {
        let dir = scratch();
        let marker = dir.join("podman-ran");
        let podman = dir.join("bin/podman");
        fs::write(
            &podman,
            format!("#!/bin/sh\necho ran >> {}\nexit 99\n", marker.display()),
        )
        .unwrap();
        let mut perms = fs::metadata(&podman).unwrap().permissions();
        perms.set_mode(0o755);
        fs::set_permissions(&podman, perms).unwrap();
        let output = Command::new("bash")
            .arg(repo().join("tools/install-hermes-agent.sh"))
            .args(["--yes", "--dry-run"])
            .env("HOME", dir.join("home"))
            .env("PATH", format!("{}:/usr/bin:/bin", dir.join("bin").display()))
            .env("HERMES_CONTAINERENV", dir.join("no-containerenv"))
            .output()
            .unwrap();
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        assert!(body.contains("would pull docker.io/nousresearch/hermes-agent:stable"));
        assert!(body.contains("gateway run"));
        assert!(body.contains("/opt/data"));
        assert!(body.contains("would write"));
        assert!(body.contains("hermes-agent.service"));
        assert!(body.contains("The API port is not published."));
        assert!(!marker.exists(), "dry-run started podman");
        assert!(!dir.join("home/.config/systemd/user/hermes-agent.service").exists());
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn hermes_skips_when_the_answer_is_no() {
        let dir = scratch();
        let mut skipped = Command::new("bash")
            .arg(repo().join("tools/install-hermes-agent.sh"))
            .env("HOME", dir.join("home"))
            .env("PATH", "/usr/bin:/bin")
            .env("HERMES_CONTAINERENV", dir.join("no-containerenv"))
            .stdin(std::process::Stdio::piped())
            .stdout(std::process::Stdio::piped())
            .stderr(std::process::Stdio::piped())
            .spawn()
            .unwrap();
        skipped.stdin.as_mut().unwrap().write_all(b"n\n").unwrap();
        let skipped = skipped.wait_with_output().unwrap();
        let body = text(&skipped);
        assert!(skipped.status.success(), "{body}");
        assert!(body.contains("No install selected."));
        assert!(!body.contains("would pull"));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn hermes_refuses_to_run_inside_a_toolbox() {
        let dir = scratch();
        let marker = dir.join("containerenv");
        fs::write(&marker, "").unwrap();
        let output = Command::new("bash")
            .arg(repo().join("tools/install-hermes-agent.sh"))
            .env("HOME", dir.join("home"))
            .env("PATH", "/usr/bin:/bin")
            .env("HERMES_CONTAINERENV", &marker)
            .output()
            .unwrap();
        let body = text(&output);
        assert!(!output.status.success(), "{body}");
        assert!(body.contains("Inside a toolbox. Install Hermes from the host."));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn librechat_dry_run_publishes_only_the_tailnet_port() {
        let dir = scratch();
        let marker = dir.join("podman-ran");
        let podman = dir.join("bin/podman");
        fs::write(
            &podman,
            format!("#!/bin/sh\necho ran >> {}\nexit 99\n", marker.display()),
        )
        .unwrap();
        let mut perms = fs::metadata(&podman).unwrap().permissions();
        perms.set_mode(0o755);
        fs::set_permissions(&podman, perms).unwrap();
        let openssl = dir.join("bin/openssl");
        fs::write(&openssl, "#!/bin/sh\nexit 0\n").unwrap();
        let mut perms = fs::metadata(&openssl).unwrap().permissions();
        perms.set_mode(0o755);
        fs::set_permissions(&openssl, perms).unwrap();
        let output = Command::new("bash")
            .arg(repo().join("tools/install-librechat.sh"))
            .args(["--yes", "--dry-run"])
            .env("HOME", dir.join("home"))
            .env("PATH", format!("{}:/usr/bin:/bin", dir.join("bin").display()))
            .env("LIBRECHAT_CONTAINERENV", dir.join("no-containerenv"))
            .env("LIBRECHAT_TAILSCALE_IP", "100.1.2.3")
            .env("LIBRECHAT_UNIT_DIR", dir.join("units"))
            .env("LIBRECHAT_STATE_DIR", dir.join("state"))
            .output()
            .unwrap();
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        assert!(body.contains("would pull registry.librechat.ai/librechat-ai/librechat-api:v0.8.9"));
        assert!(body.contains("would pull docker.io/library/mongo:8.0.20"));
        assert!(body.contains("would publish 100.1.2.3:3080"));
        assert!(body.contains("MongoDB is not published."));
        assert!(body.contains("mode 0600"));
        assert!(body.contains("Secrets are not printed."));
        assert!(body.contains("http://100.1.2.3:11434/v1"));
        assert!(!body.contains("27017"));
        assert!(!body.contains("CREDS_KEY="));
        assert!(!marker.exists(), "dry-run started podman");
        assert!(!dir.join("units/librechat.pod").exists());
        assert!(!dir.join("state/librechat.env").exists());
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn librechat_skips_when_the_answer_is_no() {
        let dir = scratch();
        let mut skipped = Command::new("bash")
            .arg(repo().join("tools/install-librechat.sh"))
            .env("HOME", dir.join("home"))
            .env("PATH", "/usr/bin:/bin")
            .env("LIBRECHAT_CONTAINERENV", dir.join("no-containerenv"))
            .stdin(std::process::Stdio::piped())
            .stdout(std::process::Stdio::piped())
            .stderr(std::process::Stdio::piped())
            .spawn()
            .unwrap();
        skipped.stdin.as_mut().unwrap().write_all(b"n\n").unwrap();
        let skipped = skipped.wait_with_output().unwrap();
        let body = text(&skipped);
        assert!(skipped.status.success(), "{body}");
        assert!(body.contains("No install selected."));
        assert!(!body.contains("would pull"));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn librechat_refuses_to_run_inside_a_toolbox() {
        let dir = scratch();
        let marker = dir.join("containerenv");
        fs::write(&marker, "").unwrap();
        let output = Command::new("bash")
            .arg(repo().join("tools/install-librechat.sh"))
            .env("HOME", dir.join("home"))
            .env("PATH", "/usr/bin:/bin")
            .env("LIBRECHAT_CONTAINERENV", &marker)
            .output()
            .unwrap();
        let body = text(&output);
        assert!(!output.status.success(), "{body}");
        assert!(body.contains("Inside a toolbox. Install LibreChat on the host."));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn librechat_refuses_latest_and_the_github_image() {
        let dir = scratch();
        let latest = Command::new("bash")
            .arg(repo().join("tools/install-librechat.sh"))
            .args(["--yes", "--dry-run"])
            .env("HOME", dir.join("home"))
            .env("PATH", "/usr/bin:/bin")
            .env("LIBRECHAT_CONTAINERENV", dir.join("no-containerenv"))
            .env(
                "LIBRECHAT_IMAGE",
                "registry.librechat.ai/librechat-ai/librechat-api:latest",
            )
            .output()
            .unwrap();
        let body = text(&latest);
        assert!(!latest.status.success(), "{body}");
        assert!(body.contains("Refusing"));
        assert!(body.contains("Pin a release tag."));
        let github = Command::new("bash")
            .arg(repo().join("tools/install-librechat.sh"))
            .args(["--yes", "--dry-run"])
            .env("HOME", dir.join("home"))
            .env("PATH", "/usr/bin:/bin")
            .env("LIBRECHAT_CONTAINERENV", dir.join("no-containerenv"))
            .env("LIBRECHAT_IMAGE", "ghcr.io/danny-avila/librechat:v0.8.9")
            .output()
            .unwrap();
        let body = text(&github);
        assert!(!github.status.success(), "{body}");
        assert!(body.contains("registry.librechat.ai"));
        let _ = fs::remove_dir_all(&dir);
    }

    fn link_bin(dir: &std::path::Path, name: &str) {
        std::os::unix::fs::symlink(format!("/usr/bin/{name}"), dir.join("bin").join(name)).unwrap();
    }

    fn stub_bin(path: &std::path::Path, marker: &std::path::Path) {
        fs::write(path, format!("#!/bin/sh\necho ran >> {}\nexit 99\n", marker.display())).unwrap();
        let mut perms = fs::metadata(path).unwrap().permissions();
        perms.set_mode(0o755);
        fs::set_permissions(path, perms).unwrap();
    }

    #[test]
    fn openssl_dry_run_on_server_does_not_install() {
        let dir = scratch();
        let marker = dir.join("dnf-ran");
        link_bin(&dir, "uname");
        stub_bin(&dir.join("bin/dnf"), &marker);
        fs::write(dir.join("os-release"), "ID=fedora\nVARIANT_ID=server\n").unwrap();
        let output = Command::new("/usr/bin/bash")
            .arg(repo().join("tools/install-openssl.sh"))
            .args(["--yes", "--dry-run"])
            .env("HOME", dir.join("home"))
            .env("PATH", dir.join("bin"))
            .env("OPENSSL_CONTAINERENV", dir.join("no-containerenv"))
            .env("OPENSSL_OS_RELEASE", dir.join("os-release"))
            .output()
            .unwrap();
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        assert!(body.contains("would run: sudo dnf install -y openssl"));
        assert!(!marker.exists(), "dry-run called dnf");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn openssl_dry_run_on_atomic_layers_with_rpm_ostree() {
        let dir = scratch();
        let marker = dir.join("ostree-ran");
        link_bin(&dir, "uname");
        stub_bin(&dir.join("bin/rpm-ostree"), &marker);
        fs::write(dir.join("os-release"), "ID=fedora\nVARIANT_ID=sway-atomic\n").unwrap();
        let output = Command::new("/usr/bin/bash")
            .arg(repo().join("tools/install-openssl.sh"))
            .args(["--yes", "--dry-run"])
            .env("HOME", dir.join("home"))
            .env("PATH", dir.join("bin"))
            .env("OPENSSL_CONTAINERENV", dir.join("no-containerenv"))
            .env("OPENSSL_OS_RELEASE", dir.join("os-release"))
            .output()
            .unwrap();
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        assert!(body.contains("would run: sudo rpm-ostree install --idempotent -y openssl"));
        assert!(body.contains("openssl is on PATH after reboot."));
        assert!(!marker.exists(), "dry-run called rpm-ostree");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn openssl_refuses_coreos() {
        let dir = scratch();
        link_bin(&dir, "uname");
        fs::write(dir.join("os-release"), "ID=fedora\nVARIANT_ID=coreos\n").unwrap();
        let output = Command::new("/usr/bin/bash")
            .arg(repo().join("tools/install-openssl.sh"))
            .args(["--yes"])
            .env("HOME", dir.join("home"))
            .env("PATH", dir.join("bin"))
            .env("OPENSSL_CONTAINERENV", dir.join("no-containerenv"))
            .env("OPENSSL_OS_RELEASE", dir.join("os-release"))
            .output()
            .unwrap();
        let body = text(&output);
        assert!(!output.status.success(), "{body}");
        assert!(body.contains("CoreOS does not layer packages."));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn openssl_skips_when_already_on_path() {
        let dir = scratch();
        let marker = dir.join("dnf-ran");
        stub_bin(&dir.join("bin/openssl"), &marker);
        let output = Command::new("/usr/bin/bash")
            .arg(repo().join("tools/install-openssl.sh"))
            .args(["--yes"])
            .env("HOME", dir.join("home"))
            .env("PATH", dir.join("bin"))
            .env("OPENSSL_CONTAINERENV", dir.join("no-containerenv"))
            .output()
            .unwrap();
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        assert!(body.contains("openssl already on PATH:"));
        assert!(!marker.exists(), "already-installed openssl was executed");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn openssl_refuses_to_run_inside_a_toolbox() {
        let dir = scratch();
        let marker = dir.join("containerenv");
        fs::write(&marker, "").unwrap();
        let output = Command::new("bash")
            .arg(repo().join("tools/install-openssl.sh"))
            .env("HOME", dir.join("home"))
            .env("PATH", "/usr/bin:/bin")
            .env("OPENSSL_CONTAINERENV", &marker)
            .output()
            .unwrap();
        let body = text(&output);
        assert!(!output.status.success(), "{body}");
        assert!(body.contains("Inside a toolbox. Install openssl on the host."));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn librechat_warns_when_openssl_is_missing() {
        let dir = scratch();
        let output = Command::new("/usr/bin/bash")
            .arg(repo().join("tools/install-librechat.sh"))
            .args(["--yes", "--dry-run"])
            .env("HOME", dir.join("home"))
            .env("PATH", dir.join("bin"))
            .env("LIBRECHAT_CONTAINERENV", dir.join("no-containerenv"))
            .env("LIBRECHAT_TAILSCALE_IP", "100.1.2.3")
            .env("LIBRECHAT_UNIT_DIR", dir.join("units"))
            .env("LIBRECHAT_STATE_DIR", dir.join("state"))
            .output()
            .unwrap();
        let body = text(&output);
        assert!(!output.status.success(), "{body}");
        assert!(body
            .contains("openssl is not on PATH. Run tools/install-openssl.sh and reboot, then re-run this installer."));
        assert!(!body.contains("would pull"));
        assert!(!dir.join("state/librechat.env").exists());
        let _ = fs::remove_dir_all(&dir);
    }

    fn setup_dry_run(dir: &std::path::Path, os_release: &str) -> std::process::Output {
        let marker = dir.join("called");
        let stub = dir.join("bin");
        for name in ["sudo", "dnf", "podman", "systemctl", "toolbox"] {
            let path = stub.join(name);
            fs::write(
                &path,
                format!("#!/bin/sh\necho \"$0\" >> \"{}\"\nexit 99\n", marker.display()),
            )
            .unwrap();
            let mut perms = fs::metadata(&path).unwrap().permissions();
            perms.set_mode(0o755);
            fs::set_permissions(&path, perms).unwrap();
        }
        fs::write(dir.join("os-release"), os_release).unwrap();
        Command::new("bash")
            .arg(repo().join("scripts/setup.sh"))
            .arg("--dry-run")
            .env("HOME", dir.join("home"))
            .env("PATH", format!("{}:/usr/bin:/bin", stub.display()))
            .env("SETUP_OS_RELEASE", dir.join("os-release"))
            .output()
            .unwrap()
    }

    #[test]
    fn setup_on_sway_atomic_delegates_to_the_desktop_order() {
        let dir = scratch();
        let output = setup_dry_run(&dir, "ID=fedora\nVARIANT_ID=sway-atomic\n");
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        let project = body.find("=== 1. project directory ===").unwrap();
        let systools = body.find("=== 2. systools ===").unwrap();
        let tools = body.find("=== 3. tools ===").unwrap();
        let desktop = body.find("=== 4. desktop ===").unwrap();
        let containers = body.find("=== 5. containers ===").unwrap();
        assert!(project < systools && systools < tools && tools < desktop && desktop < containers);
        assert!(body.contains("would ask: primary project directory [~/worx]"));
        assert!(!dir.join("home/.config/symboot/project-dir").exists());
        assert!(!dir.join("called").exists(), "{body}");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn setup_on_coreos_is_post_boot_and_skips_ollama() {
        let dir = scratch();
        let output = setup_dry_run(&dir, "ID=fedora\nVARIANT_ID=coreos\n");
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        assert!(body.contains("host fedora (coreos)"));
        assert!(body.contains("would ask: primary project directory [~/worx]"));
        assert!(body.contains("packages stay in the OS image"));
        assert!(!dir.join("home/.config/symboot/project-dir").exists());
        assert!(body.contains("would ask: tools/install-ai-cli.sh"));
        assert!(body.contains("ollama skipped; /usr is immutable. The infer image is the runtime."));
        assert!(body.contains("desktop skipped"));
        assert!(body.contains("would ask: podman build -t infer-vulkan containers/infer-vulkan"));
        assert!(!body.contains("infer-rocm"));
        assert!(!body.contains("infer-cuda"));
        assert!(!body.contains("dnf"));
        assert!(!body.contains("butane"));
        assert!(!body.contains("=== 1. systools ==="));
        assert!(!dir.join("called").exists(), "{body}");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn setup_on_server_installs_with_dnf_and_asks_for_ollama() {
        let dir = scratch();
        let output = setup_dry_run(&dir, "ID=fedora\nVARIANT_ID=server\n");
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        assert!(body.contains("host fedora (server)"));
        assert!(body.contains("would ask: primary project directory [~/worx]"));
        assert!(body.contains(
            "would run: sudo dnf install -y podman cockpit-podman firewalld fwupd git tmux htop vim-enhanced"
        ));
        assert!(body.contains("would run: sudo systemctl enable --now firewalld.service cockpit.socket"));
        assert!(body.contains("would ask: tools/install-ai-cli.sh"));
        assert!(body.contains("would ask: tools/install-ollama.sh"));
        assert!(body.contains("desktop skipped"));
        assert!(body.contains("would ask: podman build -t infer-rocm containers/infer-rocm"));
        assert!(!body.contains("butane"));
        assert!(!body.contains("tailscale"));
        assert!(!dir.join("called").exists(), "{body}");
        let _ = fs::remove_dir_all(&dir);
    }

    fn project_dir(
        dir: &std::path::Path,
        args: &[&str],
        preset: Option<&str>,
        stdin: Option<&[u8]>,
    ) -> std::process::Output {
        let mut cmd = Command::new("bash");
        cmd.arg(repo().join("scripts/project-dir.sh"))
            .args(args)
            .env("HOME", dir.join("home"))
            .env("PATH", "/usr/bin:/bin")
            .env_remove("XDG_CONFIG_HOME")
            .env_remove("SYMBOOT_PROJECT_DIR");
        if let Some(path) = preset {
            cmd.env("SYMBOOT_PROJECT_DIR", path);
        }
        if stdin.is_some() {
            cmd.stdin(std::process::Stdio::piped());
        }
        let mut child = cmd
            .stdout(std::process::Stdio::piped())
            .stderr(std::process::Stdio::piped())
            .spawn()
            .unwrap();
        if let Some(bytes) = stdin {
            child.stdin.as_mut().unwrap().write_all(bytes).unwrap();
        }
        child.wait_with_output().unwrap()
    }

    #[test]
    fn project_dir_dry_run_does_not_create() {
        let dir = scratch();
        let output = project_dir(&dir, &["--dry-run"], None, None);
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        assert!(body.contains("would ask: primary project directory [~/worx]"));
        assert!(body.contains("would write:"));
        assert!(body.contains("project-dir"));
        assert!(!dir.join("home/worx").exists());
        assert!(!dir.join("home/.config/symboot/project-dir").exists());
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn project_dir_preset_creates_and_records_the_absolute_path() {
        let dir = scratch();
        let output = project_dir(&dir, &[], Some("~/lab"), None);
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        let recorded = dir.join("home/.config/symboot/project-dir");
        let path = fs::read_to_string(&recorded).unwrap();
        assert_eq!(path.trim(), dir.join("home/lab").to_str().unwrap());
        assert!(dir.join("home/lab").is_dir());
        assert!(body.contains("created "));
        assert!(body.contains("wrote "));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn project_dir_empty_answer_uses_worx() {
        let dir = scratch();
        let output = project_dir(&dir, &[], None, Some(b"\n"));
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        let path = fs::read_to_string(dir.join("home/.config/symboot/project-dir")).unwrap();
        assert_eq!(path.trim(), dir.join("home/worx").to_str().unwrap());
        assert!(dir.join("home/worx").is_dir());
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn project_dir_relative_name_lands_under_home() {
        let dir = scratch();
        let output = project_dir(&dir, &[], None, Some(b"notes\n"));
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        let path = fs::read_to_string(dir.join("home/.config/symboot/project-dir")).unwrap();
        assert_eq!(path.trim(), dir.join("home/notes").to_str().unwrap());
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn project_dir_rejects_a_parent_segment_and_a_file() {
        let dir = scratch();
        let dots = project_dir(&dir, &[], Some("~/../tmp"), None);
        let body = text(&dots);
        assert!(!dots.status.success(), "{body}");
        assert!(body.contains("Path cannot contain"));
        assert!(!dir.join("home/.config/symboot/project-dir").exists());

        let file = dir.join("home/not-a-dir");
        fs::write(&file, "x").unwrap();
        let blocked = project_dir(&dir, &[], Some(file.to_str().unwrap()), None);
        let body = text(&blocked);
        assert!(!blocked.status.success(), "{body}");
        assert!(body.contains("is not a directory"));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn setup_atomic_sends_coreos_and_server_to_setup_sh() {
        let dir = scratch();
        for variant in ["coreos", "server"] {
            fs::write(dir.join("os-release"), format!("ID=fedora\nVARIANT_ID={variant}\n")).unwrap();
            let output = Command::new("bash")
                .arg(repo().join("scripts/setup-atomic.sh"))
                .arg("--dry-run")
                .env("HOME", dir.join("home"))
                .env("PATH", "/usr/bin:/bin")
                .env("SETUP_OS_RELEASE", dir.join("os-release"))
                .output()
                .unwrap();
            let body = text(&output);
            assert!(!output.status.success(), "{variant}: {body}");
            assert!(
                body.contains("Post-boot setup is scripts/setup.sh"),
                "{variant}: {body}"
            );
            assert!(!body.contains("=== 1. systools ==="), "{variant}: {body}");
        }
        let _ = fs::remove_dir_all(&dir);
    }

    fn setup_with(dir: &std::path::Path, os_release: &str, args: &[&str]) -> std::process::Output {
        fs::write(dir.join("os-release"), os_release).unwrap();
        Command::new("bash")
            .arg(repo().join("scripts/setup.sh"))
            .args(args)
            .env("HOME", dir.join("home"))
            .env("PATH", format!("{}:/usr/bin:/bin", dir.join("bin").display()))
            .env("SETUP_OS_RELEASE", dir.join("os-release"))
            .output()
            .unwrap()
    }

    #[test]
    fn setup_only_installs_infer_vulkan_on_coreos() {
        let dir = scratch();
        let output = setup_with(
            &dir,
            "ID=fedora\nVARIANT_ID=coreos\n",
            &["--dry-run", "--yes", "--only", "infer-vulkan"],
        );
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        assert!(body.contains("feature infer-vulkan"));
        assert!(body.contains("would run: podman build -t infer-vulkan containers/infer-vulkan"));
        assert!(!body.contains("project directory"));
        assert!(!body.contains("install-ai-cli"));
        assert!(!body.contains("infer-rocm"));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn setup_only_refuses_a_server_image_on_coreos() {
        let dir = scratch();
        let output = setup_with(
            &dir,
            "ID=fedora\nVARIANT_ID=coreos\n",
            &["--dry-run", "--only", "infer-rocm"],
        );
        let body = text(&output);
        assert!(!output.status.success(), "{body}");
        assert!(body.contains("Unknown feature infer-rocm"));
        assert!(body.contains("infer-vulkan"));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn setup_only_refuses_an_atomic_host() {
        let dir = scratch();
        let output = setup_with(
            &dir,
            "ID=fedora\nVARIANT_ID=sway-atomic\n",
            &["--dry-run", "--only", "infer-vulkan"],
        );
        let body = text(&output);
        assert!(!output.status.success(), "{body}");
        assert!(body.contains("--only applies to coreos and server"));
        let _ = fs::remove_dir_all(&dir);
    }

    const AGENT_MENU_CHECK: &str = r#"
import importlib.machinery
import importlib.util
import os
import subprocess
import time

path = os.environ["SYMBBOOT_AGENTS"]
loader = importlib.machinery.SourceFileLoader("sway_agents", path)
spec = importlib.util.spec_from_loader("sway_agents", loader)
mod = importlib.util.module_from_spec(spec)
loader.exec_module(mod)

def expect(cond, message):
    if not cond:
        raise SystemExit(message)

expect(mod.symserve_installed(), "symserve should be on PATH")
expect(mod.argv_is_symserve(["/venv/bin/python", "/home/me/.local/bin/symserve", "tui"]), "script argv")
expect(mod.argv_is_symserve(["symserve-tui"]), "hyphenated argv0")
expect(mod.argv_is_symserve(["python3", "-m", "symserve.tui.app"]), "python -m")
expect(mod.argv_is_symserve(["/usr/bin/env", "python3", "/tmp/bin/symserve", "talk"]), "env shebang")
expect(not mod.argv_is_symserve(["nvim", "/worx/symworx/symserve/src/app.py"]), "editor file")
expect(not mod.argv_is_symserve(["git", "-C", "/worx/symworx/symserve", "status"]), "git -C")
expect(not mod.is_symserve_basename("symserveance"), "longer word")
expect(not mod.is_symserve_basename("python"), "python")

checkout = os.path.join(os.environ["CHECK_DIR"], "symserve")
os.makedirs(checkout, exist_ok=True)
expect(not mod.argv_is_symserve(["python3", checkout]), "checkout directory")

script = os.path.join(os.environ["CHECK_DIR"], "bin", "symserve")
holder = subprocess.Popen([script], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
other = subprocess.Popen(["sleep", "30"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
try:
    seen = False
    for _ in range(50):
        if holder.poll() is not None:
            raise SystemExit(f"symserve helper exited {holder.returncode}")
        if mod.pid_is_symserve(holder.pid):
            seen = True
            break
        time.sleep(0.02)
    expect(seen, "running symserve script")
    time.sleep(0.05)
    expect(mod.pid_is_symserve(holder.pid), "symserve cmdline settled")
    expect(not mod.pid_is_symserve(other.pid), "sleep is not symserve")
    window = {
        "id": 7,
        "pid": holder.pid,
        "app": "foot",
        "name": "symserve tui",
        "workspace": "2",
        "focused": True,
        "order": 3,
        "parent_layout": "splith",
        "sibling_index": 1,
        "sibling_count": 2,
        "pids": {holder.pid},
    }
    used = set()
    found = mod.symserve_entries([window], [], [], [], used)
    expect(len(found) == 1, "one symserve window")
    expect(found[0]["section"] == "symserve", "section")
    expect(found[0]["id"] == 7, "window id")
    expect(found[0]["spot"] == "right", "split position")
    expect(7 in used, "claimed so editors do not repeat it")
    ignored = {
        "id": 8,
        "pid": other.pid,
        "app": "foot",
        "name": "shell",
        "workspace": "1",
        "focused": False,
        "order": 1,
        "parent_layout": "none",
        "sibling_index": 0,
        "sibling_count": 1,
        "pids": {other.pid},
    }
    expect(mod.symserve_entries([ignored], [], [], [], set()) == [], "sleep window")
    slot = {
        "session": "af-demo",
        "index": 1,
        "name": "talk",
        "agents": [],
        "paths": [],
        "symserve": True,
        "symserve_at": (0, 0),
    }
    detached = mod.symserve_entries([], [slot], [], [], set())
    expect(len(detached) == 1 and detached[0]["id"] is None, "detached tmux session")
    expect(detached[0]["tmux"]["session"] == "af-demo", "tmux target")
    slot["agents"] = ["grok"]
    expect(mod.symserve_entries([], [slot], [], [], set()) == [], "agent row keeps the window")
    labels, targets = mod.format_rows(
        [
            {
                "agents": ["grok"],
                "name": "grok here",
                "workspace": "1",
                "focused": False,
                "spot": "",
                "place": "",
            },
            found[0],
            {
                "agents": [],
                "name": "init.el",
                "workspace": "3",
                "focused": False,
                "spot": "",
                "place": "",
                "section": "emacs",
            },
        ]
    )
    expect("SymServe" in labels and "Emacs" in labels, "headings")
    expect(labels.index("SymServe") < labels.index("Emacs"), "symserve before editors")
    expect(targets[labels.index("SymServe")] is None, "heading is not a window")
    body = labels[labels.index("SymServe") + 1]
    expect("symserve" in body and "symserve tui" in body, body)
    expect("grok" in labels[0], labels[0])
    agent_only, _targets = mod.format_rows(
        [
            {
                "agents": ["grok"],
                "name": "grok here",
                "workspace": "1",
                "focused": False,
                "spot": "",
                "place": "",
            }
        ]
    )
    expect("SymServe" not in agent_only, "no empty heading")
    os.environ["PATH"] = "/usr/bin:/bin"
    expect(not mod.symserve_installed(), "removed from PATH")
    stale = set()
    expect(mod.symserve_entries([window], [slot], [], [], stale) == [], "hidden when not installed")
    expect(stale == set(), "does not claim windows when symserve is absent")
finally:
    holder.terminate()
    other.terminate()
    holder.wait(timeout=5)
    other.wait(timeout=5)
"#;

    #[test]
    fn agent_menu_lists_symserve_windows_only_when_installed() {
        let dir = scratch();
        let symserve = dir.join("bin/symserve");
        fs::write(&symserve, "#!/usr/bin/env python3\nimport time\ntime.sleep(30)\n").unwrap();
        let mut perms = fs::metadata(&symserve).unwrap().permissions();
        perms.set_mode(0o755);
        fs::set_permissions(&symserve, perms).unwrap();
        let check = dir.join("check_agents.py");
        fs::write(&check, AGENT_MENU_CHECK).unwrap();
        let output = Command::new("python3")
            .arg(&check)
            .env("HOME", dir.join("home"))
            .env("PATH", format!("{}:/usr/bin:/bin", dir.join("bin").display()))
            .env("SYMBBOOT_AGENTS", repo().join("desktops/sway/bin/sway-agents"))
            .env("CHECK_DIR", &dir)
            .output()
            .unwrap();
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        let _ = fs::remove_dir_all(&dir);
    }

    fn run_bar(dir: &std::path::Path, args: &[&str]) -> std::process::Output {
        fs::create_dir_all(dir.join("bin")).unwrap();
        Command::new("bash")
            .arg(repo().join("desktops/waybar/bin/bar-tools"))
            .args(args)
            .env("HOME", dir.join("home"))
            .env_remove("XDG_CONFIG_HOME")
            .env_remove("SWAYSOCK")
            .env_remove("HYPRLAND_INSTANCE_SIGNATURE")
            .env_remove("SPACE_OUTPUTS")
            .env_remove("SPACE_COMPOSITOR")
            .env("XDG_RUNTIME_DIR", dir.join("run"))
            .env("XDG_CACHE_HOME", dir.join("cache"))
            .env("PATH", format!("{}:/usr/bin:/bin", dir.join("bin").display()))
            .env("GH_LOG", dir.join("gh.log"))
            .output()
            .unwrap()
    }

    fn write_gh(dir: &std::path::Path, script: &str) {
        let path = dir.join("bin/gh");
        fs::create_dir_all(dir.join("bin")).unwrap();
        fs::write(&path, script).unwrap();
        let mut perms = fs::metadata(&path).unwrap().permissions();
        perms.set_mode(0o755);
        fs::set_permissions(&path, perms).unwrap();
    }

    #[test]
    fn space_names_the_ends_and_remembers_normal() {
        let dir = scratch();
        let middle = run_bar(&dir, &["space", "rows", "--normal", "1.5", "--current", "1"]);
        let body = text(&middle);
        assert!(middle.status.success(), "{body}");
        let lines: Vec<&str> = body.lines().collect();
        assert_eq!(lines.first().copied(), Some("0"));
        assert_eq!(
            &lines[1..],
            ["More space", "1.25", "Normal space", "1.75", "2", "2.25", "Less space",]
        );
        let low = run_bar(&dir, &["space", "rows", "--normal", "1", "--current", "1"]);
        let low_body = text(&low);
        assert!(low.status.success(), "{low_body}");
        assert!(low_body.lines().any(|line| line == "Normal space"));
        assert!(!low_body.contains("More space"));
        let high = run_bar(&dir, &["space", "rows", "--normal", "2.5", "--current", "2.5"]);
        assert!(!text(&high).contains("Less space"), "{}", text(&high));

        let less = run_bar(&dir, &["space", "factor", "--normal", "1.5", "--label", "Less space"]);
        assert_eq!(text(&less).trim(), "2.5");
        let step = run_bar(&dir, &["space", "factor", "--normal", "1.5", "--label", "1.25"]);
        assert_eq!(text(&step).trim(), "1.25");
        let missing = run_bar(&dir, &["space", "factor", "--normal", "1", "--label", "More space"]);
        assert!(!missing.status.success());

        let rejected = run_bar(
            &dir,
            &[
                "space",
                "set",
                "--key",
                "Dell U2720Q",
                "--normal",
                "1.5",
                "--scale",
                "1.6",
                "--save-only",
            ],
        );
        assert!(!rejected.status.success(), "{}", text(&rejected));

        let saved = run_bar(
            &dir,
            &[
                "space",
                "set",
                "--key",
                "Dell U2720Q",
                "--normal",
                "1.5",
                "--scale",
                "2",
                "--save-only",
            ],
        );
        assert!(saved.status.success(), "{}", text(&saved));
        let again = run_bar(
            &dir,
            &["space", "set", "--key", "Dell U2720Q", "--scale", "1.25", "--save-only"],
        );
        assert!(again.status.success(), "{}", text(&again));
        let file = fs::read_to_string(dir.join("home/.config/desktop/space.json")).unwrap();
        assert!(file.contains("\"normal\": 1.5"), "{file}");
        assert!(file.contains("\"scale\": 1.25"), "{file}");
        assert!(!file.contains("\"scale\": 2"), "{file}");

        let shown = Command::new("bash")
            .arg(repo().join("desktops/waybar/bin/bar-tools"))
            .args(["space", "outputs"])
            .env("HOME", dir.join("home"))
            .env_remove("XDG_CONFIG_HOME")
            .env_remove("SWAYSOCK")
            .env_remove("HYPRLAND_INSTANCE_SIGNATURE")
            .env(
                "SPACE_OUTPUTS",
                r#"[{"name":"DP-1","make":"Dell","model":"U2720Q","serial":"","scale":1.25,"active":true},{"name":"eDP-1","make":"Dell","model":"U2720Q","serial":"ABCD","scale":1,"active":false}]"#,
            )
            .output()
            .unwrap();
        let listed = text(&shown);
        assert!(shown.status.success(), "{listed}");
        assert!(listed.contains("Dell U2720Q\tU2720Q\n"), "{listed}");
        assert!(!listed.contains("eDP-1"), "{listed}");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn todo_list_adds_marks_done_and_restores() {
        let dir = scratch();
        let added = run_bar(&dir, &["todo", "add", "write the notes"]);
        assert!(added.status.success(), "{}", text(&added));
        let second = run_bar(&dir, &["todo", "add", "order coffee"]);
        assert!(second.status.success(), "{}", text(&second));
        let empty = run_bar(&dir, &["todo", "add", "   "]);
        assert!(!empty.status.success(), "{}", text(&empty));
        assert!(text(&empty).contains("empty item"));

        let rows = run_bar(&dir, &["todo", "rows"]);
        let body = text(&rows);
        assert!(rows.status.success(), "{body}");
        let new_at = body.find("New\n").unwrap();
        let notes_at = body.find("write the notes\n").unwrap();
        let coffee_at = body.find("order coffee\n").unwrap();
        let issues_at = body.find("Issues ›\n").unwrap();
        assert!(new_at < notes_at && notes_at < coffee_at && coffee_at < issues_at);
        assert!(!body.contains("Done ("));

        let status = run_bar(&dir, &["todo", "status"]);
        assert_eq!(text(&status).trim(), "2");
        let missing = run_bar(&dir, &["todo", "done", "not there"]);
        assert!(!missing.status.success());
        assert!(text(&missing).contains("not in the list"));

        let done = run_bar(&dir, &["todo", "done", "write the notes"]);
        assert!(done.status.success(), "{}", text(&done));
        let after = text(&run_bar(&dir, &["todo", "rows"]));
        assert!(after.contains("order coffee\n"));
        assert!(after.contains("Done (1) ›"));
        assert!(!after.contains("write the notes\n"));
        assert_eq!(text(&run_bar(&dir, &["todo", "status"])).trim(), "1");
        assert_eq!(text(&run_bar(&dir, &["todo", "done-rows"])).trim(), "write the notes");

        let undone = run_bar(&dir, &["todo", "undo", "write the notes"]);
        assert!(undone.status.success(), "{}", text(&undone));
        assert_eq!(text(&run_bar(&dir, &["todo", "status"])).trim(), "2");
        let stored = fs::read_to_string(dir.join("home/.config/desktop/todos")).unwrap();
        assert!(stored.contains("write the notes\n"));
        assert!(!stored.contains("x write the notes"));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn todo_issues_default_to_the_assignee_and_drop_pull_requests() {
        let dir = scratch();
        write_gh(
            &dir,
            r#"#!/bin/sh
printf '%s\n' "$*" > "$GH_LOG"
cat <<'EOF'
[{"number":7,"title":"Ship the list","url":"https://github.com/symworx/symboot/issues/7","repository":{"nameWithOwner":"symworx/symboot"},"isPullRequest":false},{"number":8,"title":"Not an issue","url":"https://github.com/symworx/symboot/pull/8","repository":{"nameWithOwner":"symworx/symboot"},"isPullRequest":true}]
EOF
"#,
        );
        let refreshed = run_bar(&dir, &["todo", "refresh"]);
        let body = text(&refreshed);
        assert!(refreshed.status.success(), "{body}");
        assert_eq!(body.trim(), "1 open");
        let log = fs::read_to_string(dir.join("gh.log")).unwrap();
        assert!(log.contains("--assignee=@me"));
        assert!(log.contains("--include-prs=false"));
        assert!(!log.contains("--repo"));
        let rows = text(&run_bar(&dir, &["todo", "rows"]));
        assert!(rows.contains("Issues (1) ›"));
        let issues = text(&run_bar(&dir, &["todo", "issue-rows"]));
        assert!(issues.starts_with("Refresh\n"));
        assert!(issues.contains("symworx/symboot #7 Ship the list"));
        assert!(!issues.contains("Not an issue"));
        let url = text(&run_bar(&dir, &["todo", "open", "symworx/symboot #7 Ship the list"]));
        assert_eq!(url.trim(), "https://github.com/symworx/symboot/issues/7");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn todo_watch_file_selects_repos_and_a_failed_refresh_keeps_the_cache() {
        let dir = scratch();
        fs::create_dir_all(dir.join("home/.config/desktop")).unwrap();
        fs::write(
            dir.join("home/.config/desktop/issues.watch"),
            "# notes\nnot a repo\nsymworx/symboot\nntberry/sysmgmt\n",
        )
        .unwrap();
        write_gh(
            &dir,
            r#"#!/bin/sh
printf '%s\n' "$*" > "$GH_LOG"
printf '%s\n' '[]'
"#,
        );
        let refreshed = run_bar(&dir, &["todo", "refresh"]);
        let body = text(&refreshed);
        assert!(refreshed.status.success(), "{body}");
        assert!(String::from_utf8_lossy(&refreshed.stderr).contains("skipping not a repo"));
        assert_eq!(String::from_utf8_lossy(&refreshed.stdout).trim(), "0 open");
        let log = fs::read_to_string(dir.join("gh.log")).unwrap();
        assert!(log.contains("repo:symworx/symboot OR repo:ntberry/sysmgmt"));
        assert!(!log.contains("--assignee=@me"));

        let cache = dir.join("cache/waybar/issues.tsv");
        fs::write(
            &cache,
            "symworx/symboot #3 Keep\thttps://github.com/symworx/symboot/issues/3\n",
        )
        .unwrap();
        write_gh(&dir, "#!/bin/sh\necho auth failed >&2\nexit 1\n");
        let failed = run_bar(&dir, &["todo", "refresh"]);
        assert!(!failed.status.success(), "{}", text(&failed));
        assert!(text(&failed).contains("auth failed"));
        let kept = fs::read_to_string(&cache).unwrap();
        assert!(kept.contains("symworx/symboot #3 Keep"));
        assert!(text(&run_bar(&dir, &["todo", "rows"])).contains("Issues (1) ›"));
        let _ = fs::remove_dir_all(&dir);
    }

    fn write_exe(path: &std::path::Path, body: &str) {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent).unwrap();
        }
        fs::write(path, body).unwrap();
        let mut perms = fs::metadata(path).unwrap().permissions();
        perms.set_mode(0o755);
        fs::set_permissions(path, perms).unwrap();
    }

    fn remote_sample() -> &'static str {
        "\
MemTotal:       11861416 kB
MemAvailable:    5569508 kB
busy 0
vram_used 99983360
vram_total 4294967296
## cpu
cpu  50 0 50 100 0 0 0 0
cpu0 10 0 0 90 0 0 0 0
cpu1 40 0 50 10 0 0 0 0
## cpu
cpu  100 0 100 150 0 0 0 0
cpu0 20 0 0 170 0 0 0 0
cpu1 80 0 100 20 0 0 0 0
"
    }

    fn run_remote(dir: &std::path::Path) -> std::process::Output {
        Command::new("python3")
            .arg(repo().join("desktops/waybar/bin/waybar-remote"))
            .env("HOME", dir.join("home"))
            .env("XDG_CONFIG_HOME", dir.join("home/.config"))
            .env("PATH", format!("{}:/usr/bin:/bin", dir.join("bin").display()))
            .env("FAKE_SSH_DIR", dir.join("ssh"))
            .env("FAKE_SSH_LOG", dir.join("ssh.log"))
            .env("FAKE_TAILSCALE", dir.join("tailscale.json"))
            .output()
            .unwrap()
    }

    fn battery_notice(dir: &std::path::Path, percent: &str, status: &str) -> std::process::Output {
        Command::new("bash")
            .arg(repo().join("desktops/waybar/bin/bar-tools"))
            .args(["battery", "check"])
            .env("HOME", dir.join("home"))
            .env_remove("XDG_CONFIG_HOME")
            .env("XDG_RUNTIME_DIR", dir.join("run"))
            .env("PATH", format!("{}:/usr/bin:/bin", dir.join("bin").display()))
            .env("NOTIFY_LOG", dir.join("notify.log"))
            .env("BATTERY_PERCENT", percent)
            .env("BATTERY_STATUS", status)
            .output()
            .unwrap()
    }

    #[test]
    fn battery_alerts_once_per_level_on_the_way_down() {
        let dir = scratch();
        fs::create_dir_all(dir.join("run")).unwrap();
        write_exe(
            &dir.join("bin/notify-send"),
            "#!/bin/sh\nprintf '%s\\n' \"$*\" >> \"$NOTIFY_LOG\"\n",
        );

        let quiet = battery_notice(&dir, "21", "Discharging");
        assert!(quiet.status.success(), "{}", text(&quiet));
        assert_eq!(text(&quiet).trim(), "");

        let low = battery_notice(&dir, "20", "Discharging");
        assert!(low.status.success(), "{}", text(&low));
        assert_eq!(text(&low).trim(), "Battery at 20%");
        let again = battery_notice(&dir, "19", "Discharging");
        assert_eq!(text(&again).trim(), "");

        assert_eq!(
            text(&battery_notice(&dir, "10", "Discharging")).trim(),
            "Battery at 10%"
        );
        assert_eq!(text(&battery_notice(&dir, "9", "Discharging")).trim(), "");
        assert_eq!(text(&battery_notice(&dir, "5", "Discharging")).trim(), "Battery at 5%");
        assert_eq!(text(&battery_notice(&dir, "4", "Discharging")).trim(), "");
        assert_eq!(text(&battery_notice(&dir, "2", "Discharging")).trim(), "Battery at 2%");
        assert_eq!(text(&battery_notice(&dir, "1", "Discharging")).trim(), "");

        let plugged = battery_notice(&dir, "100", "Charging");
        assert_eq!(text(&plugged).trim(), "");
        assert_eq!(
            text(&battery_notice(&dir, "18", "Discharging")).trim(),
            "Battery at 20%"
        );

        assert_eq!(text(&battery_notice(&dir, "100", "Full")).trim(), "");
        let held = battery_notice(&dir, "3", "Not charging");
        assert_eq!(text(&held).trim(), "");
        assert_eq!(text(&battery_notice(&dir, "3", "Discharging")).trim(), "Battery at 5%");
        assert_eq!(text(&battery_notice(&dir, "2", "Discharging")).trim(), "Battery at 2%");

        let log = fs::read_to_string(dir.join("notify.log")).unwrap();
        assert!(log.contains("-a Battery -u normal -- Battery at 20% 20% left"), "{log}");
        assert!(log.contains("-a Battery -u critical -- Battery at 2% 2% left"), "{log}");
        assert!(!log.contains("Not charging"));

        let none = Command::new("bash")
            .arg(repo().join("desktops/waybar/bin/bar-tools"))
            .args(["battery", "check"])
            .env("HOME", dir.join("home"))
            .env("XDG_RUNTIME_DIR", dir.join("run"))
            .env("PATH", format!("{}:/usr/bin:/bin", dir.join("bin").display()))
            .env("BATTERY_SUPPLY", "none")
            .env_remove("BATTERY_PERCENT")
            .output()
            .unwrap();
        assert!(none.status.success(), "{}", text(&none));
        assert_eq!(text(&none).trim(), "");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn remote_usage_self_test() {
        let output = Command::new("python3")
            .arg(repo().join("desktops/waybar/bin/waybar-remote"))
            .arg("--self-test")
            .output()
            .unwrap();
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        assert!(body.contains("waybar-remote self-test ok"));
    }

    #[test]
    fn remote_usage_shows_cores_for_an_online_host() {
        let dir = scratch();
        fs::create_dir_all(dir.join("home/.config/desktop")).unwrap();
        fs::write(
            dir.join("home/.config/desktop/usage.hosts"),
            "# note\ngpuhost core@gpuhost\nother core@other\nbare\n",
        )
        .unwrap();
        fs::write(
            dir.join("tailscale.json"),
            r#"{"Peer":{"a":{"HostName":"gpuhost","Online":true,"DNSName":"gpuhost.example.ts.net."},"b":{"HostName":"other","Online":false,"DNSName":"other.example.ts.net."}}}"#,
        )
        .unwrap();
        fs::create_dir_all(dir.join("ssh")).unwrap();
        fs::write(dir.join("ssh/core@gpuhost"), remote_sample()).unwrap();
        write_exe(&dir.join("bin/tailscale"), "#!/bin/sh\ncat \"$FAKE_TAILSCALE\"\n");
        write_exe(
            &dir.join("bin/ssh"),
            r#"#!/bin/sh
printf '%s\n' "$*" >> "$FAKE_SSH_LOG"
target=""
prev=""
for arg in "$@"; do
  if [ "$prev" = "-o" ]; then
    prev=""
    continue
  fi
  case "$arg" in
    -o) prev=-o; continue ;;
    -*) continue ;;
  esac
  target=$arg
  break
done
if [ -f "$FAKE_SSH_DIR/$target.fail" ]; then
  cat "$FAKE_SSH_DIR/$target.fail" >&2
  exit 1
fi
cat "$FAKE_SSH_DIR/$target"
"#,
        );
        let output = run_remote(&dir);
        let body = text(&output);
        assert!(output.status.success(), "{body}");
        assert!(body.contains("\"class\": \"on\""), "{body}");
        assert!(body.contains("RAM   6.0/ 11.3G"), "{body}");
        assert!(body.contains("GPU   0%    0.1/4.0G"), "{body}");
        assert!(body.contains("0.1/4.0G"), "{body}");
        assert!(body.contains("CPU 67%"), "{body}");
        assert!(body.contains("■"), "{body}");
        assert!(!body.contains("other"), "{body}");
        let log = fs::read_to_string(dir.join("ssh.log")).unwrap();
        assert!(log.contains("core@gpuhost"), "{log}");
        assert!(!log.contains("core@other"), "{log}");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn remote_usage_marks_a_failed_ssh_and_hides_when_tailscale_is_down() {
        let dir = scratch();
        fs::create_dir_all(dir.join("home/.config/desktop")).unwrap();
        fs::write(dir.join("home/.config/desktop/usage.hosts"), "gpuhost core@gpuhost\n").unwrap();
        fs::write(
            dir.join("tailscale.json"),
            r#"{"Peer":{"a":{"HostName":"gpuhost","Online":true}}}"#,
        )
        .unwrap();
        fs::create_dir_all(dir.join("ssh")).unwrap();
        fs::write(dir.join("ssh/core@gpuhost.fail"), "Permission denied\n").unwrap();
        write_exe(&dir.join("bin/tailscale"), "#!/bin/sh\ncat \"$FAKE_TAILSCALE\"\n");
        write_exe(
            &dir.join("bin/ssh"),
            r#"#!/bin/sh
target=""
prev=""
for arg in "$@"; do
  if [ "$prev" = "-o" ]; then
    prev=""
    continue
  fi
  case "$arg" in
    -o) prev=-o; continue ;;
    -*) continue ;;
  esac
  target=$arg
  break
done
if [ -f "$FAKE_SSH_DIR/$target.fail" ]; then
  cat "$FAKE_SSH_DIR/$target.fail" >&2
  exit 1
fi
cat "$FAKE_SSH_DIR/$target"
"#,
        );
        let failed = run_remote(&dir);
        let body = text(&failed);
        assert!(failed.status.success(), "{body}");
        assert!(body.contains("\"class\": \"on\""), "{body}");
        assert!(body.contains(r#"font_size=\"9216\">gpuhost"#), "{body}");
        assert!(body.contains("RAM     —/    — "), "{body}");
        assert!(body.contains("GPU    —"), "{body}");
        assert!(body.contains("Permission denied"), "{body}");
        assert_eq!(body.matches(r#"alpha=\"1\""#).count(), 8, "{body}");
        assert!(!body.contains("foreground="), "{body}");

        write_exe(&dir.join("bin/tailscale"), "#!/bin/sh\nexit 1\n");
        let down = run_remote(&dir);
        let quiet = text(&down);
        assert!(down.status.success(), "{quiet}");
        assert!(quiet.contains("\"class\": \"off\""), "{quiet}");
        assert!(quiet.contains("No remote hosts"), "{quiet}");
        let _ = fs::remove_dir_all(&dir);
    }
}
