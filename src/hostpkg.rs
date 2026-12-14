// Copyright (c) 2026, Nathaniel T. Berry
// Licensed under the Apache License, Version 2.0.

use std::process::Command;

pub fn dnf_install(names: &[String]) -> Vec<String> {
    let mut cmd = vec![
        "sudo".to_string(),
        "dnf".to_string(),
        "install".to_string(),
        "-y".to_string(),
    ];
    cmd.extend(names.iter().cloned());
    cmd
}

pub fn enable_units(units: &[String]) -> Vec<String> {
    let mut cmd = vec![
        "sudo".to_string(),
        "systemctl".to_string(),
        "enable".to_string(),
        "--now".to_string(),
    ];
    cmd.extend(units.iter().cloned());
    cmd
}

pub fn apply(names: &[String], units: &[String]) -> Result<(), String> {
    if names.is_empty() {
        return Err("the server manifest lists no dnf packages".into());
    }
    run(&dnf_install(names))?;
    if !units.is_empty() {
        run(&enable_units(units))?;
    }
    Ok(())
}

fn run(args: &[String]) -> Result<(), String> {
    let status = Command::new(&args[0])
        .args(&args[1..])
        .status()
        .map_err(|err| format!("{}: {err}", args.join(" ")))?;
    if status.success() {
        Ok(())
    } else {
        Err(format!("{} exited {status}", args.join(" ")))
    }
}

#[cfg(test)]
mod tests {
    use super::{
        dnf_install,
        enable_units,
    };

    #[test]
    fn server_commands_match_the_manifest_shape() {
        let names = vec!["podman".to_string(), "git".to_string()];
        let units = vec!["firewalld.service".to_string()];
        assert_eq!(dnf_install(&names), ["sudo", "dnf", "install", "-y", "podman", "git"]);
        assert_eq!(
            enable_units(&units),
            ["sudo", "systemctl", "enable", "--now", "firewalld.service"]
        );
    }
}
