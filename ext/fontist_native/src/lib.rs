//! Magnus binding: fontist-rs's declared-weight parsing and canonical
//! weight lookup as `Fontist::Native`. The Ruby implementations in
//! lib/fontist/weights.rb and lib/fontist/font.rb remain the reference
//! and the fallback; the Rust is ported from them (fontist-rs
//! crates/fontist) and must produce identical results.
#![forbid(unsafe_code)]

use fontist::index::build_indexes as rust_build_indexes;
use fontist::styles::faces as rust_css_faces;
use fontist::weights::canonical_for as rust_canonical_for;
use fontist::formulas::Formula;
use magnus::r_hash::ForEach;
use magnus::{function, prelude::*, Error, RArray, RString, Ruby};

/// Canonical CSS number for a style name, or nil.
fn canonical_for(style_name: RString) -> Option<i32> {
    let name = String::from_utf8_lossy(style_name.to_bytes().as_ref()).into_owned();
    rust_canonical_for(&name)
}

/// Whether a family-name suffix names a weight and nothing else
/// ("Light" -> true, "Condensed Light" -> false). Mirrors
/// Weights.pure_weight_name? in Ruby.
fn pure_weight_name(suffix: RString) -> bool {
    const NON_WEIGHT_TOKENS: [&str; 2] = ["italic", "oblique"];
    let lowered = String::from_utf8_lossy(suffix.to_bytes().as_ref()).into_owned();
    let lowered = lowered.to_lowercase();
    let words: Vec<&str> = lowered
        .split_whitespace()
        .filter(|w| !NON_WEIGHT_TOKENS.contains(w))
        .collect();
    let joined = words.join(" ");
    canonical_table_key(&joined)
}

fn canonical_table_key(name: &str) -> bool {
    // The CANONICAL table's keys, exactly as in lib/fontist/weights.rb.
    matches!(
        name,
        "thin" | "hairline"
            | "extra light"
            | "extralight"
            | "ultra light"
            | "ultralight"
            | "light"
            | "regular"
            | "normal"
            | "medium"
            | "semi bold"
            | "semibold"
            | "demi bold"
            | "demibold"
            | "bold"
            | "extra bold"
            | "extrabold"
            | "ultra bold"
            | "ultrabold"
            | "black"
            | "heavy"
    )
}

/// Declared weight per `[family, style-type]` (both lowercased) from one
/// formula YAML document — the hot path Font#declared_weights_by_family_and_type
/// serves by walking Fontist::Formula objects.
fn declared_weights_from_yaml(ruby: &Ruby, yaml: RString) -> Result<magnus::RHash, Error> {
    let yaml = String::from_utf8_lossy(yaml.to_bytes().as_ref()).into_owned();
    let formula = Formula::from_yaml_str(&yaml)
        .map_err(|e| Error::new(ruby.exception_runtime_error(), format!("invalid formula: {e}")))?;
    let hash = ruby.hash_new();
    for ((family, style_type), weight) in formula.declared_weights() {
        let key = ruby.ary_new();
        key.push(family)?;
        key.push(style_type)?;
        let value: i64 = i64::from(weight);
        hash.aset(key, value)?;
    }
    Ok(hash)
}

/// The three formula indexes built from `(relative path, YAML)` pairs.
/// `formulas_dir` is the prefix stripped from each relative path (the
/// gem's Fontist.formulas_path). Returns
/// `{default_family: {...}, preferred_family: {...}, filename: {...},
///   unreadable: [[path, message], ...]}` — the same key/first-seen
/// order/de-dup semantics as the Ruby index build.
fn build_indexes(ruby: &Ruby, files: magnus::RHash, formulas_dir: RString) -> Result<magnus::RHash, Error> {
    let formulas_dir = String::from_utf8_lossy(formulas_dir.to_bytes().as_ref()).into_owned();
    let mut vec: Vec<(String, String)> = Vec::with_capacity(files.len() as usize);
    files
        .foreach(|path: RString, yaml: RString| {
            vec.push((
                String::from_utf8_lossy(path.to_bytes().as_ref()).into_owned(),
                String::from_utf8_lossy(yaml.to_bytes().as_ref()).into_owned(),
            ));
            Ok(ForEach::Continue)
        })
        .map_err(|e| Error::new(ruby.exception_runtime_error(), format!("files hash: {e}")))?;

    let (indexes, unreadable) = rust_build_indexes(&vec, &formulas_dir);

    let out = ruby.hash_new();
    for (name, entries) in [
        ("default_family", &indexes.default_family),
        ("preferred_family", &indexes.preferred_family),
        ("filename", &indexes.filename),
    ] {
        let inner = ruby.hash_new();
        for (key, paths) in entries {
            let arr = ruby.ary_new();
            for path in paths {
                arr.push(ruby.str_new(path))?;
            }
            inner.aset(ruby.str_new(key), arr)?;
        }
        out.aset(ruby.str_new(name), inner)?;
    }

    let unreadable_arr = ruby.ary_new();
    for entry in &unreadable {
        let pair = ruby.ary_new();
        pair.push(ruby.str_new(&entry.path))?;
        pair.push(ruby.str_new(&entry.message))?;
        unreadable_arr.push(pair)?;
    }
    out.aset(ruby.str_new("unreadable"), unreadable_arr)?;

    Ok(out)
}

/// Style matching: `Fontist::Css::Styles.faces` over style names
/// (`preferred_type || type`, in `Formula#all_fonts` order). Returns
/// `[[weight, italic, style_index], ...]`: the first style of each
/// (italic, weight) tuple, upright first by weight.
fn css_faces(ruby: &Ruby, names: RArray) -> Result<RArray, Error> {
    let mut style_names: Vec<String> = Vec::with_capacity(names.len());
    for index in 0..names.len() {
        let name: RString = names.entry(index as isize)?;
        style_names.push(String::from_utf8_lossy(name.to_bytes().as_ref()).into_owned());
    }
    let faces = rust_css_faces(&style_names);
    let out = ruby.ary_new_capa(faces.len());
    for face in faces {
        let entry = ruby.ary_new_capa(3);
        entry.push(i64::from(face.weight))?;
        entry.push(face.italic)?;
        entry.push(face.style_index as i64)?;
        out.push(entry)?;
    }
    Ok(out)
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let module = ruby.define_module("Fontist")?;
    let native = module.define_module("Native")?;
    native.define_module_function("canonical_for", function!(canonical_for, 1))?;
    native.define_module_function("pure_weight_name", function!(pure_weight_name, 1))?;
    native
        .define_module_function("declared_weights_from_yaml", function!(declared_weights_from_yaml, 1))?;
    native.define_module_function("build_indexes", function!(build_indexes, 2))?;
    native.define_module_function("css_faces", function!(css_faces, 1))?;
    Ok(())
}
