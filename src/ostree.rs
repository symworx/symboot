// Copyright (c) 2026, Nathaniel T. Berry
// Licensed under the Apache License, Version 2.0.

use std::process::{
    Command,
    Stdio,
};

pub fn classify(packages: &[String]) -> Vec<(String, bool)> {
    packages
        .iter()
        .map(|pkg| (pkg.clone(), package_installed(pkg)))
        .collect()
}

pub fn apply(packages: &[String]) -> Result<(), String> {
    if deployment_pending()? {
        println!("a deployment is already staged. Reboot to boot it.");
        return Ok(());
    }
    let missing: Vec<&str> = packages
        .iter()
        .filter(|pkg| !package_installed(pkg))
        .map(String::as_str)
        .collect();
    let upgrade = upgrade_available()?;
    if upgrade && !missing.is_empty() {
        let mut cmd = Command::new("sudo");
        cmd.arg("rpm-ostree").arg("upgrade");
        for pkg in &missing {
            cmd.arg("--install").arg(pkg);
        }
        run_cmd(&mut cmd)?;
        queued();
        return Ok(());
    }
    if upgrade {
        let mut cmd = Command::new("sudo");
        cmd.args(["rpm-ostree", "upgrade"]);
        run_cmd(&mut cmd)?;
        queued();
        return Ok(());
    }
    if !missing.is_empty() {
        let mut cmd = Command::new("sudo");
        cmd.args(["rpm-ostree", "install", "--idempotent", "-y"]);
        for pkg in &missing {
            cmd.arg(pkg);
        }
        run_cmd(&mut cmd)?;
        queued();
        return Ok(());
    }
    println!("ostree base is current and the listed packages are installed");
    Ok(())
}

fn queued() {
    println!("deployment queued. Reboot to boot it:");
    println!("  systemctl reboot");
}

fn package_installed(pkg: &str) -> bool {
    Command::new("rpm")
        .args(["-q", pkg])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|status| status.success())
        .unwrap_or(false)
}

fn upgrade_available() -> Result<bool, String> {
    let status = Command::new("rpm-ostree")
        .args(["upgrade", "--check"])
        .status()
        .map_err(|err| format!("rpm-ostree upgrade --check: {err}"))?;
    match status.code() {
        Some(0) => Ok(true),
        Some(77) => Ok(false),
        Some(code) => Err(format!("rpm-ostree upgrade --check failed ({code})")),
        None => Err("rpm-ostree upgrade --check did not exit".into()),
    }
}

fn deployment_pending() -> Result<bool, String> {
    let output = Command::new("rpm-ostree")
        .args(["status", "--json"])
        .output()
        .map_err(|err| format!("rpm-ostree status: {err}"))?;
    if !output.status.success() {
        return Err("rpm-ostree status --json failed".into());
    }
    let text = String::from_utf8(output.stdout).map_err(|err| err.to_string())?;
    let value: serde_json::Value =
        serde_json::from_str(&text).map_err(|err| format!("rpm-ostree status json: {err}"))?;
    let booted = value
        .get("deployments")
        .and_then(|items| items.get(0))
        .and_then(|item| item.get("booted"))
        .and_then(|flag| flag.as_bool())
        .ok_or("rpm-ostree status has no deployments[0].booted")?;
    Ok(!booted)
}

fn run_cmd(cmd: &mut Command) -> Result<(), String> {
    let status = cmd.status().map_err(|err| format!("{cmd:?}: {err}"))?;
    if status.success() {
        Ok(())
    } else {
        Err(format!("{cmd:?} exited {status}"))
    }
}
