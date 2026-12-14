// Copyright (c) 2026, Nathaniel T. Berry
// Licensed under the Apache License, Version 2.0.

use std::{
    fs,
    path::{
        Path,
        PathBuf,
    },
};

use crate::manifest::{
    CopySpec,
    Manifest,
    RemoveSpec,
};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Report {
    pub lines: Vec<String>,
    pub copied: usize,
    pub skipped: usize,
    pub removed: usize,
}

pub fn sources_present(manifest: &Manifest, files_root: &Path) -> bool {
    manifest.copy.iter().all(|spec| files_root.join(&spec.src).exists())
}

pub fn run(manifest: &Manifest, files_root: &Path, home: &Path, dry_run: bool) -> Result<Report, String> {
    let mut report = Report {
        lines: Vec::new(),
        copied: 0,
        skipped: 0,
        removed: 0,
    };
    for spec in &manifest.copy {
        apply_copy(spec, files_root, home, dry_run, &mut report)?;
    }
    for spec in &manifest.remove {
        apply_remove(spec, home, dry_run, &mut report)?;
    }
    Ok(report)
}

fn apply_copy(
    spec: &CopySpec,
    files_root: &Path,
    home: &Path,
    dry_run: bool,
    report: &mut Report,
) -> Result<(), String> {
    let src = files_root.join(&spec.src);
    if !src.exists() {
        return Err(format!(
            "missing {}. Pass --root to the tree that contains {}.",
            src.display(),
            spec.src
        ));
    }
    let dest_root = home.join(&spec.dest);
    if spec.if_missing && dest_root.exists() {
        report.lines.push(format!("skip {} present", spec.dest));
        report.skipped += 1;
        return Ok(());
    }
    if src.is_file() {
        copy_file(&src, &dest_root, &spec.dest, dry_run, report)?;
        return Ok(());
    }
    if !src.is_dir() {
        return Err(format!("{} is not a file or directory", src.display()));
    }
    let mut files = Vec::new();
    collect_files(&src, &mut files)?;
    files.sort();
    for file in files {
        let rel = file.strip_prefix(&src).map_err(|err| err.to_string())?;
        let dest = dest_root.join(rel);
        let label = Path::new(&spec.dest).join(rel);
        let label = label.to_string_lossy().replace('\\', "/");
        copy_file(&file, &dest, &label, dry_run, report)?;
    }
    Ok(())
}

fn collect_files(dir: &Path, out: &mut Vec<PathBuf>) -> Result<(), String> {
    let entries = fs::read_dir(dir).map_err(|err| format!("read {}: {err}", dir.display()))?;
    for entry in entries {
        let entry = entry.map_err(|err| err.to_string())?;
        let path = entry.path();
        let name = entry.file_name();
        let name = name.to_string_lossy();
        if name == "elpa"
            || name == "eln-cache"
            || name == "auto-save-list"
            || name == "tree-sitter"
            || name == "__pycache__"
        {
            continue;
        }
        let kind = entry
            .file_type()
            .map_err(|err| format!("stat {}: {err}", path.display()))?;
        if kind.is_dir() {
            collect_files(&path, out)?;
        } else if kind.is_file() {
            out.push(path);
        }
    }
    Ok(())
}

fn copy_file(src: &Path, dest: &Path, label: &str, dry_run: bool, report: &mut Report) -> Result<(), String> {
    if dest.is_file() && same_bytes(src, dest)? {
        report.lines.push(format!("skip {label}"));
        report.skipped += 1;
        return Ok(());
    }
    report.lines.push(format!("copy {label}"));
    report.copied += 1;
    if dry_run {
        return Ok(());
    }
    if let Some(parent) = dest.parent() {
        fs::create_dir_all(parent).map_err(|err| format!("mkdir {}: {err}", parent.display()))?;
    }
    let bytes = fs::read(src).map_err(|err| format!("read {}: {err}", src.display()))?;
    let tmp = tmp_path(dest);
    fs::write(&tmp, &bytes).map_err(|err| format!("write {}: {err}", tmp.display()))?;
    let mode = fs::metadata(src)
        .map_err(|err| format!("stat {}: {err}", src.display()))?
        .permissions();
    fs::set_permissions(&tmp, mode).map_err(|err| format!("chmod {}: {err}", tmp.display()))?;
    fs::rename(&tmp, dest).map_err(|err| format!("rename {}: {err}", dest.display()))?;
    Ok(())
}

fn apply_remove(spec: &RemoveSpec, home: &Path, dry_run: bool, report: &mut Report) -> Result<(), String> {
    let path = home.join(&spec.path);
    if !path.exists() {
        return Ok(());
    }
    if !path.is_file() {
        return Err(format!("refusing to remove non-file {}", path.display()));
    }
    report.lines.push(format!("remove {}", spec.path));
    report.removed += 1;
    if dry_run {
        return Ok(());
    }
    fs::remove_file(&path).map_err(|err| format!("remove {}: {err}", path.display()))?;
    Ok(())
}

fn same_bytes(src: &Path, dest: &Path) -> Result<bool, String> {
    let left = fs::read(src).map_err(|err| format!("read {}: {err}", src.display()))?;
    let right = fs::read(dest).map_err(|err| format!("read {}: {err}", dest.display()))?;
    Ok(left == right)
}

fn tmp_path(dest: &Path) -> PathBuf {
    let mut name = dest.as_os_str().to_os_string();
    name.push(".symboot-tmp");
    PathBuf::from(name)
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

    use super::run;
    use crate::manifest::load;

    fn fixture() -> (PathBuf, PathBuf) {
        let nanos = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
        let root = std::env::temp_dir().join(format!("symboot-apply-{nanos}"));
        let files = root.join("files");
        let home = root.join("home");
        fs::create_dir_all(files.join("session")).unwrap();
        fs::create_dir_all(&home).unwrap();
        fs::write(files.join("session/init.txt"), b"sample\n").unwrap();
        let mut manifest_text = String::from(
            "id = \"sway\"\nvariant_id = \"sway-atomic\"\n\n[[copy]]\nsrc = \"session\"\ndest = \".config/sample\"\n",
        );
        manifest_text.push_str("\n[[remove]]\npath = \".local/bin/old-helper\"\n");
        fs::write(files.join("manifest.toml"), manifest_text).unwrap();
        (files, home)
    }

    #[test]
    fn second_run_skips_identical_files() {
        let (files, home) = fixture();
        let manifest = load(&files.join("manifest.toml")).unwrap();
        let first = run(&manifest, &files, &home, false).unwrap();
        assert_eq!(first.copied, 1);
        assert!(home.join(".config/sample/init.txt").is_file());
        let second = run(&manifest, &files, &home, false).unwrap();
        assert_eq!(second.copied, 0);
        assert_eq!(second.skipped, 1);
        assert!(second.lines.iter().any(|line| line == "skip .config/sample/init.txt"));
        let _ = fs::remove_dir_all(files.parent().unwrap());
    }

    #[test]
    fn dry_run_does_not_write() {
        let (files, home) = fixture();
        let manifest = load(&files.join("manifest.toml")).unwrap();
        let report = run(&manifest, &files, &home, true).unwrap();
        assert_eq!(report.copied, 1);
        assert!(!home.join(".config/sample/init.txt").exists());
        let _ = fs::remove_dir_all(files.parent().unwrap());
    }
}
