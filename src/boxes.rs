// Copyright (c) 2026, Nathaniel T. Berry
// Licensed under the Apache License, Version 2.0.

use std::{
    fs,
    os::unix::fs::{
        OpenOptionsExt,
        PermissionsExt,
    },
    path::{
        Path,
        PathBuf,
    },
    process::{
        Command,
        Stdio,
    },
};

const BASE_TAG: &str = "base";
const TOOLS_TAG: &str = "systools";
const TOOLS_IMAGE: &str = "localhost/systools:latest";

/// Binaries the systools image installs into /usr/bin.
/// That path is on sudo's secure_path, and the image grants wheel
/// NOPASSWD for these commands.
pub const TOOLS: &[&str] = &[
    "butane",
    "coreos-installer",
    "htop",
    "lynx",
    "nmap",
    "pwgen",
    "gh",
    "sjmp",
    "symkit",
    "symcourse",
    "symproject",
];

pub fn ensure(assets: &Path, home: &Path, dry_run: bool) -> Result<(), String> {
    let base_dir = assets.join("containers/base");
    let tools_dir = assets.join("containers/systools");
    if !base_dir.join("Containerfile").is_file() {
        return Err(format!("missing {}", base_dir.join("Containerfile").display()));
    }
    if !tools_dir.join("Containerfile").is_file() {
        return Err(format!("missing {}", tools_dir.join("Containerfile").display()));
    }
    if dry_run {
        println!("podman build -t {BASE_TAG} {}", base_dir.display());
        println!("podman build -t {TOOLS_TAG} {}", tools_dir.display());
        println!("toolbox create -c {TOOLS_TAG} --image {TOOLS_IMAGE}");
        for name in TOOLS {
            if is_host_binary(name) {
                println!("host binary ~/.local/bin/{name}");
            } else {
                println!("wrapper ~/.local/bin/{name}");
            }
        }
        return Ok(());
    }
    require_on_path("podman")?;
    require_on_path("toolbox")?;
    println!("podman build -t {BASE_TAG} {}", base_dir.display());
    run(Command::new("podman").args(["build", "-t", BASE_TAG]).arg(&base_dir))?;
    println!("podman build -t {TOOLS_TAG} {}", tools_dir.display());
    run(Command::new("podman").args(["build", "-t", TOOLS_TAG]).arg(&tools_dir))?;
    let wanted = image_id(TOOLS_IMAGE)?;
    if container_exists(TOOLS_TAG)? {
        let current = container_image_id(TOOLS_TAG)?;
        if same_image(&current, &wanted) {
            println!("toolbox {TOOLS_TAG} uses {TOOLS_IMAGE}");
        } else {
            println!("toolbox {TOOLS_TAG} is not {TOOLS_IMAGE}; replacing it");
            run(Command::new("toolbox").args(["rm", "-f", TOOLS_TAG]))?;
            run(Command::new("toolbox").args(["create", "-c", TOOLS_TAG, "--image", TOOLS_IMAGE]))?;
        }
    } else {
        println!("toolbox create -c {TOOLS_TAG} --image {TOOLS_IMAGE}");
        run(Command::new("toolbox").args(["create", "-c", TOOLS_TAG, "--image", TOOLS_IMAGE]))?;
    }
    install_wrappers(home)?;
    verify_root_tool()?;
    println!("systools ready");
    Ok(())
}

/// Tools the host shell calls often enough that a toolbox wrapper is
/// the wrong shape. The image still has the binary. The host copy is
/// what `~/.local/bin` runs.
pub fn is_host_binary(name: &str) -> bool {
    name == "sjmp"
}

pub fn wrapper_script(name: &str) -> String {
    if name == "gh" {
        return String::from(
            r#"#!/usr/bin/env bash
toolbox run --container systools /usr/bin/gh "$@"
status=$?
# setup-git records the gh path it is running, which is /usr/bin/gh
# inside the toolbox. The host git config has to call this wrapper.
if [[ "${1:-}" == auth && "${2:-}" == setup-git && "$status" -eq 0 ]]; then
    sed -i "s|!/usr/bin/gh auth git-credential|!${HOME}/.local/bin/gh auth git-credential|g" "${HOME}/.gitconfig"
fi
exit "$status"
"#,
        );
    }
    format!("#!/usr/bin/env bash\ntoolbox run --container systools /usr/bin/{name} \"$@\"\n")
}

pub fn same_image(current: &str, wanted: &str) -> bool {
    let current = current.trim().trim_start_matches("sha256:");
    let wanted = wanted.trim().trim_start_matches("sha256:");
    !current.is_empty() && current == wanted
}

fn install_wrappers(home: &Path) -> Result<(), String> {
    let bin = home.join(".local/bin");
    fs::create_dir_all(&bin).map_err(|err| format!("mkdir {}: {err}", bin.display()))?;
    for name in TOOLS {
        let dest = bin.join(name);
        if is_host_binary(name) {
            copy_host_binary(name, &dest)?;
            continue;
        }
        if dest.exists() && !is_systools_wrapper(&dest)? {
            println!("skip {name} wrapper; {} is not a systools wrapper", dest.display());
            continue;
        }
        let body = wrapper_script(name);
        if dest.is_file() && fs::read(&dest).ok().as_deref() == Some(body.as_bytes()) {
            println!("skip {name} wrapper");
            continue;
        }
        write_exec(&dest, &body)?;
        println!("wrapper {}", dest.display());
    }
    Ok(())
}

fn copy_host_binary(name: &str, dest: &Path) -> Result<(), String> {
    let tmp = sibling_tmp(dest);
    let source = format!("{TOOLS_TAG}:/usr/bin/{name}");
    let status = Command::new("podman")
        .args(["cp", &source, &tmp.to_string_lossy()])
        .status()
        .map_err(|err| format!("podman cp {source}: {err}"))?;
    if !status.success() {
        let _ = fs::remove_file(&tmp);
        return Err(format!("podman cp {source} failed"));
    }
    if dest.is_file() && files_match(dest, &tmp)? {
        let _ = fs::remove_file(&tmp);
        println!("skip {name}; host binary matches systools");
        return Ok(());
    }
    fs::set_permissions(&tmp, fs::Permissions::from_mode(0o755))
        .map_err(|err| format!("chmod {}: {err}", tmp.display()))?;
    fs::rename(&tmp, dest).map_err(|err| format!("rename {} -> {}: {err}", tmp.display(), dest.display()))?;
    println!("host binary {}", dest.display());
    Ok(())
}

fn files_match(left: &Path, right: &Path) -> Result<bool, String> {
    let a = fs::read(left).map_err(|err| format!("read {}: {err}", left.display()))?;
    let b = fs::read(right).map_err(|err| format!("read {}: {err}", right.display()))?;
    Ok(a == b)
}

fn is_systools_wrapper(path: &Path) -> Result<bool, String> {
    let text = fs::read_to_string(path).map_err(|err| format!("read {}: {err}", path.display()))?;
    Ok(text.contains("toolbox run --container systools"))
}

fn write_exec(dest: &Path, body: &str) -> Result<(), String> {
    let tmp = sibling_tmp(dest);
    {
        let mut file = fs::OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(true)
            .mode(0o755)
            .open(&tmp)
            .map_err(|err| format!("write {}: {err}", tmp.display()))?;
        use std::io::Write;
        file.write_all(body.as_bytes())
            .map_err(|err| format!("write {}: {err}", tmp.display()))?;
    }
    fs::rename(&tmp, dest).map_err(|err| format!("rename {} -> {}: {err}", tmp.display(), dest.display()))?;
    Ok(())
}

fn sibling_tmp(dest: &Path) -> PathBuf {
    let mut name = dest.as_os_str().to_os_string();
    name.push(".symboot-tmp");
    PathBuf::from(name)
}

fn verify_root_tool() -> Result<(), String> {
    let status = Command::new("toolbox")
        .args(["run", "-c", TOOLS_TAG, "sudo", "-n", "/usr/bin/pwgen", "-1"])
        .stdout(Stdio::null())
        .status()
        .map_err(|err| format!("toolbox run sudo pwgen: {err}"))?;
    if status.success() {
        println!("root pwgen ok");
        Ok(())
    } else {
        Err("sudo -n /usr/bin/pwgen failed inside systools".into())
    }
}

fn image_id(name: &str) -> Result<String, String> {
    let output = Command::new("podman")
        .args(["image", "inspect", name, "--format", "{{.Id}}"])
        .output()
        .map_err(|err| format!("podman image inspect {name}: {err}"))?;
    if !output.status.success() {
        return Err(format!("podman image inspect {name} failed"));
    }
    let text = String::from_utf8(output.stdout).map_err(|err| err.to_string())?;
    let id = text.trim().to_string();
    if id.is_empty() {
        return Err(format!("podman image inspect {name} returned an empty id"));
    }
    Ok(id)
}

fn container_image_id(name: &str) -> Result<String, String> {
    let output = Command::new("podman")
        .args(["container", "inspect", name, "--format", "{{.Image}}"])
        .output()
        .map_err(|err| format!("podman container inspect {name}: {err}"))?;
    if !output.status.success() {
        return Err(format!("podman container inspect {name} failed"));
    }
    String::from_utf8(output.stdout).map_err(|err| err.to_string())
}

fn container_exists(name: &str) -> Result<bool, String> {
    let status = Command::new("podman")
        .args(["container", "exists", name])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map_err(|err| format!("podman container exists {name}: {err}"))?;
    Ok(status.success())
}

fn require_on_path(name: &str) -> Result<(), String> {
    let status = Command::new("bash")
        .args(["-lc", &format!("command -v {name}")])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map_err(|err| format!("command -v {name}: {err}"))?;
    if status.success() {
        Ok(())
    } else {
        Err(format!("{name} is not on PATH"))
    }
}

fn run(cmd: &mut Command) -> Result<(), String> {
    let status = cmd.status().map_err(|err| format!("{cmd:?}: {err}"))?;
    if status.success() {
        Ok(())
    } else {
        Err(format!("{cmd:?} exited {status}"))
    }
}

#[cfg(test)]
mod tests {
    use std::{
        fs,
        os::unix::fs::PermissionsExt,
        time::{
            SystemTime,
            UNIX_EPOCH,
        },
    };

    use super::{
        is_host_binary,
        same_image,
        wrapper_script,
        write_exec,
        TOOLS,
    };

    #[test]
    fn systools_image_installs_neovim_without_a_host_wrapper() {
        let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("containers/systools/Containerfile");
        let text = fs::read_to_string(path).unwrap();
        assert!(text.contains("neovim"));
        assert!(!TOOLS.contains(&"neovim"));
        assert!(!TOOLS.contains(&"nvim"));
    }

    #[test]
    fn wrapper_calls_usr_bin_inside_systools() {
        let text = wrapper_script("butane");
        assert!(text.contains("toolbox run --container systools /usr/bin/butane"));
        assert!(TOOLS.contains(&"sjmp"));
        assert!(is_host_binary("sjmp"));
        assert!(!is_host_binary("gh"));
        assert!(!is_host_binary("pwgen"));
        assert!(TOOLS.contains(&"pwgen"));
        let gh = wrapper_script("gh");
        assert!(gh.contains("setup-git"));
        assert!(gh.contains("${HOME}/.local/bin/gh"));
    }

    #[test]
    fn image_ids_match_with_or_without_prefix() {
        assert!(same_image("sha256:abc", "abc"));
        assert!(same_image("abc", "sha256:abc"));
        assert!(!same_image("sha256:abc", "sha256:def"));
        assert!(!same_image("", "abc"));
    }

    #[test]
    fn wrapper_file_is_executable() {
        let nanos = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
        let dest = std::env::temp_dir().join(format!("symboot-wrap-{nanos}"));
        write_exec(&dest, "#!/usr/bin/env bash\ntrue\n").unwrap();
        let mode = fs::metadata(&dest).unwrap().permissions().mode();
        assert_eq!(mode & 0o111, 0o111);
        let _ = fs::remove_file(dest);
    }
}
