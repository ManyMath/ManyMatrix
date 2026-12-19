//! The app bundles a font with only the emoji of the verification table
//! (apps/ManyMatrix/fonts/noto-emoji-sas). This checks that the table the
//! font was cut from is the one the matrix-sdk-crypto in the build uses.

use std::path::{Path, PathBuf};
use std::process::Command;

const APP_TABLE: &str =
    include_str!("../../../apps/ManyMatrix/fonts/noto-emoji-sas/sas-emoji.json");

fn crypto_crate_dir() -> PathBuf {
    let cargo = std::env::var("CARGO").unwrap_or_else(|_| "cargo".into());
    let output = Command::new(cargo)
        .args(["metadata", "--format-version", "1", "--offline", "--locked"])
        .current_dir(env!("CARGO_MANIFEST_DIR"))
        .output()
        .expect("cargo metadata runs");
    assert!(
        output.status.success(),
        "{}",
        String::from_utf8_lossy(&output.stderr)
    );
    let metadata: serde_json::Value = serde_json::from_slice(&output.stdout).unwrap();
    let manifest = metadata["packages"]
        .as_array()
        .unwrap()
        .iter()
        .find(|package| package["name"] == "matrix-sdk-crypto")
        .expect("matrix-sdk-crypto is a dependency")["manifest_path"]
        .as_str()
        .unwrap()
        .to_owned();
    Path::new(&manifest).parent().unwrap().to_owned()
}

/// The `n => Emoji { symbol: "...", description: "..." }` arms of
/// `emoji_from_index` in matrix-sdk-crypto.
fn crypto_table() -> Vec<(u64, String, String)> {
    let source =
        std::fs::read_to_string(crypto_crate_dir().join("src/verification/sas/helpers.rs"))
            .expect("matrix-sdk-crypto keeps the table in sas/helpers.rs");
    let mut table = Vec::new();
    for line in source.lines() {
        let Some((number, rest)) = line.trim().split_once(" => Emoji { symbol: \"") else {
            continue;
        };
        let (symbol, rest) = rest.split_once("\", description: \"").unwrap();
        let description = rest.strip_suffix("\" },").unwrap();
        table.push((
            number.parse().unwrap(),
            symbol.to_owned(),
            description.to_owned(),
        ));
    }
    table
}

#[test]
fn the_bundled_emoji_table_is_the_one_verification_uses() {
    let app: Vec<(u64, String, String)> = serde_json::from_str::<Vec<serde_json::Value>>(APP_TABLE)
        .unwrap()
        .into_iter()
        .map(|entry| {
            (
                entry["number"].as_u64().unwrap(),
                entry["emoji"].as_str().unwrap().to_owned(),
                entry["description"].as_str().unwrap().to_owned(),
            )
        })
        .collect();
    let crypto = crypto_table();
    assert_eq!(crypto.len(), 64);
    assert_eq!(app, crypto);
}
