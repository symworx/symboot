// Copyright (c) 2026, Nathaniel T. Berry
// Licensed under the Apache License, Version 2.0.

//! One post-boot tool or infer image from the host manifest.
//!
//! CoreOS installs `infer-vulkan`. Fedora Server installs `infer-rocm`,
//! `infer-cuda`, and the host Ollama tool. A name from another host is
//! refused.

use std::{
    path::Path,
    process::Command,
};

use crate::manifest::Manifest;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Feature {
    AiCli,
    Ollama,
    Image(String),
}

pub fn names(manifest: &Manifest) -> Vec<String> {
    let mut listed = manifest.post_boot.tools.clone();
    listed.extend(manifest.post_boot.images.iter().cloned());
    listed
}

pub fn classify(manifest: &Manifest, name: &str) -> Result<Feature, String> {
    if manifest.post_boot.tools.iter().any(|tool| tool == name) {
        return match name {
            "ai-cli" => Ok(Feature::AiCli),
            "ollama" => Ok(Feature::Ollama),
            other => Err(format!("unknown tool {other}")),
        };
    }
    if manifest.post_boot.images.iter().any(|image| image == name) {
        return Ok(Feature::Image(name.to_string()));
    }
    let listed = names(manifest);
    let have = if listed.is_empty() {
        "this host has no post-boot features".to_string()
    } else {
        format!("this host has {}", listed.join(", "))
    };
    Err(format!("{name} is not a feature of this host; {have}"))
}

/// Command to install the feature, relative to the symboot checkout.
/// `yes` installs every AI CLI. Ollama and the infer images do not prompt.
pub fn install_argv(feature: &Feature, yes: bool) -> Vec<String> {
    match feature {
        Feature::AiCli if yes => vec!["tools/install-ai-cli.sh".into(), "--all".into()],
        Feature::AiCli => vec!["tools/install-ai-cli.sh".into()],
        Feature::Ollama => vec!["tools/install-ollama.sh".into(), "--yes".into()],
        Feature::Image(name) => vec![
            "podman".into(),
            "build".into(),
            "-t".into(),
            name.clone(),
            format!("containers/{name}"),
        ],
    }
}

/// Command that publishes an infer image on the Tailscale address.
pub fn start_argv(feature: &Feature) -> Result<Vec<String>, String> {
    match feature {
        Feature::Image(name) => Ok(vec![format!("containers/{name}/run.sh")]),
        Feature::AiCli | Feature::Ollama => Err("start applies to an infer image, not a host tool".into()),
    }
}

pub fn run(assets: &Path, argv: &[String]) -> Result<(), String> {
    let (program, args) = argv
        .split_first()
        .ok_or_else(|| "feature command is empty".to_string())?;
    let program_path = if program.contains('/') {
        assets.join(program)
    } else {
        Path::new(program).to_path_buf()
    };
    let status = Command::new(&program_path)
        .args(args)
        .current_dir(assets)
        .status()
        .map_err(|err| format!("{}: {err}", program_path.display()))?;
    if status.success() {
        Ok(())
    } else {
        Err(format!("{} exited {status}", program_path.display()))
    }
}

#[cfg(test)]
mod tests {
    use std::path::PathBuf;

    use super::{
        classify,
        install_argv,
        names,
        start_argv,
        Feature,
    };
    use crate::manifest;

    fn manifest(name: &str) -> manifest::Manifest {
        manifest::load(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join(name)).unwrap()
    }

    #[test]
    fn coreos_installs_infer_vulkan_and_refuses_the_server_images() {
        let manifest = manifest("hosts/coreos.toml");
        assert_eq!(names(&manifest), ["ai-cli", "infer-vulkan"]);
        let feature = classify(&manifest, "infer-vulkan").unwrap();
        assert_eq!(
            install_argv(&feature, false),
            ["podman", "build", "-t", "infer-vulkan", "containers/infer-vulkan"]
        );
        assert_eq!(start_argv(&feature).unwrap(), ["containers/infer-vulkan/run.sh"]);
        let err = classify(&manifest, "infer-rocm").unwrap_err();
        assert!(err.contains("infer-vulkan"));
        assert!(err.contains("not a feature"));
    }

    #[test]
    fn server_ollama_does_not_prompt_and_start_refuses_a_tool() {
        let manifest = manifest("hosts/server.toml");
        assert_eq!(names(&manifest), ["ai-cli", "ollama", "infer-rocm", "infer-cuda"]);
        let ollama = classify(&manifest, "ollama").unwrap();
        assert_eq!(ollama, Feature::Ollama);
        assert_eq!(install_argv(&ollama, false), ["tools/install-ollama.sh", "--yes"]);
        assert!(start_argv(&ollama).unwrap_err().contains("infer image"));
        let cli = classify(&manifest, "ai-cli").unwrap();
        assert_eq!(install_argv(&cli, false), ["tools/install-ai-cli.sh"]);
        assert_eq!(install_argv(&cli, true), ["tools/install-ai-cli.sh", "--all"]);
    }

    #[test]
    fn sway_has_no_post_boot_feature() {
        let manifest = manifest("hosts/sway.toml");
        assert!(names(&manifest).is_empty());
        let err = classify(&manifest, "infer-vulkan").unwrap_err();
        assert!(err.contains("no post-boot features"));
    }
}
