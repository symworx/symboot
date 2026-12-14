// Copyright (c) 2026, Nathaniel T. Berry
// Licensed under the Apache License, Version 2.0.

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OsRelease {
    pub id: String,
    pub variant_id: String,
}

pub fn parse(text: &str) -> OsRelease {
    let mut id = String::new();
    let mut variant_id = String::new();
    for line in text.lines() {
        let line = line.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        if let Some(value) = line.strip_prefix("ID=") {
            id = unquote(value);
        } else if let Some(value) = line.strip_prefix("VARIANT_ID=") {
            variant_id = unquote(value);
        }
    }
    OsRelease { id, variant_id }
}

pub fn load() -> Result<OsRelease, String> {
    let text = std::fs::read_to_string("/etc/os-release").map_err(|err| format!("read /etc/os-release: {err}"))?;
    Ok(parse(&text))
}

fn unquote(value: &str) -> String {
    value.trim().trim_matches('"').to_string()
}

#[cfg(test)]
mod tests {
    use super::parse;

    #[test]
    fn reads_sway_atomic() {
        let os = parse("ID=fedora\nVARIANT_ID=sway-atomic\n");
        assert_eq!(os.id, "fedora");
        assert_eq!(os.variant_id, "sway-atomic");
    }

    #[test]
    fn strips_quotes() {
        let os = parse("ID=\"fedora\"\nVARIANT_ID=\"silverblue\"\n");
        assert_eq!(os.variant_id, "silverblue");
    }
}
