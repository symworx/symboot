// Copyright (c) 2026, Nathaniel T. Berry
// Licensed under the Apache License, Version 2.0.

use std::{
    fs,
    path::Path,
};

use serde::Deserialize;

#[derive(Debug, Deserialize)]
pub struct Manifest {
    pub id: String,
    pub variant_id: String,
    #[serde(default)]
    pub copy: Vec<CopySpec>,
    #[serde(default)]
    pub remove: Vec<RemoveSpec>,
    #[serde(default)]
    pub ostree: OstreeSpec,
    #[serde(default)]
    pub packages: PackageSpec,
    #[serde(default)]
    pub services: ServiceSpec,
    #[serde(default)]
    pub post_boot: PostBootSpec,
}

#[derive(Debug, Deserialize)]
pub struct CopySpec {
    pub src: String,
    pub dest: String,
    #[serde(default)]
    pub if_missing: bool,
}

#[derive(Debug, Deserialize)]
pub struct RemoveSpec {
    pub path: String,
}

#[derive(Debug, Deserialize, Default)]
pub struct OstreeSpec {
    #[serde(default)]
    pub packages: Vec<String>,
}

#[derive(Debug, Deserialize, Default)]
pub struct PackageSpec {
    #[serde(default)]
    pub manager: String,
    #[serde(default)]
    pub names: Vec<String>,
}

#[derive(Debug, Deserialize, Default)]
pub struct ServiceSpec {
    #[serde(default)]
    pub enable: Vec<String>,
}

#[derive(Debug, Deserialize, Default)]
pub struct PostBootSpec {
    #[serde(default)]
    pub runtime: String,
    #[serde(default)]
    pub tools: Vec<String>,
    #[serde(default)]
    pub images: Vec<String>,
}

pub fn load(path: &Path) -> Result<Manifest, String> {
    let text = fs::read_to_string(path).map_err(|err| format!("read {}: {err}", path.display()))?;
    toml::from_str(&text).map_err(|err| format!("parse {}: {err}", path.display()))
}

#[cfg(test)]
mod tests {
    use std::path::PathBuf;

    use super::load;

    #[test]
    fn sway_manifest_lists_neovim() {
        let path = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("hosts/sway.toml");
        let manifest = load(&path).unwrap();
        assert_eq!(manifest.id, "sway");
        assert_eq!(manifest.variant_id, "sway-atomic");
        assert!(manifest.ostree.packages.iter().any(|pkg| pkg == "emacs-pgtk"));
        assert!(manifest.ostree.packages.iter().any(|pkg| pkg == "neovim"));
        assert!(!manifest
            .copy
            .iter()
            .any(|item| item.src.contains("emacs") || item.dest.contains("emacs")));
        assert!(!manifest.remove.iter().any(|item| item.path.contains("emacs")));
        assert!(manifest.packages.names.is_empty());
        assert!(manifest.post_boot.images.is_empty());
    }

    #[test]
    fn coreos_manifest_is_post_boot_only() {
        let path = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("hosts/coreos.toml");
        let manifest = load(&path).unwrap();
        assert_eq!(manifest.id, "coreos");
        assert_eq!(manifest.variant_id, "coreos");
        assert_eq!(manifest.packages.manager, "image");
        assert!(manifest.packages.names.is_empty());
        assert!(manifest.ostree.packages.is_empty());
        assert!(manifest.copy.is_empty());
        assert_eq!(manifest.post_boot.runtime, "podman");
        assert_eq!(manifest.post_boot.tools, ["ai-cli"]);
        assert_eq!(manifest.post_boot.images, ["infer-vulkan"]);
    }

    #[test]
    fn server_manifest_uses_dnf_and_asks_for_ollama() {
        let path = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("hosts/server.toml");
        let manifest = load(&path).unwrap();
        assert_eq!(manifest.id, "server");
        assert_eq!(manifest.variant_id, "server");
        assert_eq!(manifest.packages.manager, "dnf");
        assert!(manifest.ostree.packages.is_empty());
        assert!(manifest.copy.is_empty());
        for name in [
            "podman",
            "cockpit-podman",
            "firewalld",
            "fwupd",
            "git",
            "tmux",
            "htop",
            "vim-enhanced",
        ] {
            assert!(manifest.packages.names.iter().any(|pkg| pkg == name), "{name}");
        }
        for absent in ["butane", "coreos-installer", "tailscale", "mesa-vulkan-drivers"] {
            assert!(!manifest.packages.names.iter().any(|pkg| pkg == absent), "{absent}");
        }
        assert_eq!(manifest.services.enable, ["firewalld.service", "cockpit.socket"]);
        assert_eq!(manifest.post_boot.tools, ["ai-cli", "ollama"]);
        assert_eq!(manifest.post_boot.images, ["infer-rocm", "infer-cuda"]);
    }
}
