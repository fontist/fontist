//! Embeds the fontist-rs rev this kernel is compiled against, read from the
//! `fontist` dependency's `rev = "..."` in this crate's own Cargo.toml, as
//! `FONTIST_KERNEL_REV`. The Ruby side compares it with
//! `Fontist::Native::KERNEL_REV`, so a binary built from an older pin counts
//! as unavailable instead of serving old behaviour.
use std::{env, fs, path::PathBuf};

fn main() {
    let manifest = PathBuf::from(env::var("CARGO_MANIFEST_DIR").expect("CARGO_MANIFEST_DIR"))
        .join("Cargo.toml");
    println!("cargo:rerun-if-changed={}", manifest.display());
    let text = fs::read_to_string(&manifest).expect("read Cargo.toml");
    let rev = text
        .lines()
        .filter(|line| line.trim_start().starts_with("fontist") && line.contains("git"))
        .find_map(|line| {
            let tail = line.split("rev").nth(1)?;
            tail.split('"').nth(1).map(str::to_owned)
        })
        .expect("the fontist dependency in Cargo.toml must carry `rev = \"<sha>\"`");
    println!("cargo:rustc-env=FONTIST_KERNEL_REV={rev}");
}
