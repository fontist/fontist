//! The fontist product kernel's operation dispatcher: one JSON request /
//! response protocol over fontist-rs, shared by the Ruby `:native` (magnus)
//! and `:ffi` (C ABI cdylib) tiers. The Ruby `:ruby` tier mirrors the same
//! surfaces in pure Ruby; the conformance goldens pin all three to the same
//! answers.
//!
//! Operations (`OP_*`):
//!    1 canonical_for              JSON string -> number|null
//!    2 pure_weight_name           JSON string -> bool
//!    3 declared_weights_from_yaml JSON string (YAML) -> [[family, type, weight], ...]
//!    4 build_indexes              {"files": [[path, yaml], ...], "formulas_dir": String}
//!                                  -> {"default_family": [[key, [path]], ...],
//!                                      "preferred_family": [...], "filename": [...],
//!                                      "unreadable": [[path, message], ...]}
//!    5 css_faces                  [name, ...] -> [[weight, italic, style_index], ...]
//!    6 file_weight                {"path": String, "font_index": int|null} -> number|null
//!    7 weights_for                {"family": String, "located": [LocatedFont],
//!                                  "declared": [[family, type, weight], ...]}
//!                                  -> [{family, style, path, weight}, ...]
//!    8 manifest_locate            {"family": String, "styles": [String],
//!                                  "located": [LocatedFont], "spec": SpecFields}
//!                                  -> [{type, full_name, weight, paths}, ...]
//!    9 manifest_select_located    {"located": [LocatedFont], "spec": SpecFields}
//!                                  -> [LocatedFont, ...]
//!   10 manifest_group_paths       {"located": [LocatedFont]}
//!                                  -> [{type, full_name, weight, paths}, ...]
//!   11 plan_install               {"formula": String (YAML), "family": String,
//!                                  "requested": [int], "present": [int]}
//!                                  -> {styles: [...], instances: [...], unreachable: [int]}
//!   12 format_spec                {"options": {FormatSpecOptions fields...}}
//!                                  -> {field: value, ..., derived predicates}
//!   13 parse_instance_coordinates {"instance": String}
//!                                  -> [[tag, value], ...]
//!   14 font_dirs                 FontEnv -> {font_dirs: [path], office_dirs: [path]}
//!   15 generic_family            {generic, os?, service, sans_service, own, faces}
//!                                  -> String|null
//!   16 scoped_canonical_family   {family, own, faces} -> String|null
//!   17 scoped_has_style          {family, style, own, faces} -> bool
//!   18 scoped_face               {family, style, own, faces} -> Resolution
//!   19 scoped_exact_face         {family, style, own, faces} -> LocatedFont|null
//!   20 scoped_traits_of          {family, style, own, faces} -> [weight, italic]
//!   21 scoped_linked_style       {family, current, bold, italic, own, faces} -> String|null
//!   22 scoped_axes               {family, style, own, faces} -> [AxisFact]
//!   23 scoped_substitute_family  {family, own, faces} -> {family, original, original_missing}
//!   24 scoped_replacement_face   {family, style, characters, own, faces, coverage}
//!                                  -> LocatedFont
//!   25 scoped_fallback           {c, exclude?, language?, prefer_sans?, own, faces, coverage}
//!                                  -> LocatedFont|null
//!   26 scoped_postscript_face    {name, own, faces} -> [family, style]|null
//!   27 scoped_families           {own, faces} -> [String]
//!   28 scoped_family_infos       {own, faces} -> [{family, group, native}]
//!   29 scoped_styles             {family, own, faces} -> [String]
//!   30 metric_family_candidates  {family} -> [String]
//!   31 scoped_has_family         {family, own, faces} -> bool
//!   32 platform_listing          {} -> {available, fonts: [LocatedFont],
//!                                      files: [path]}
//!   33 catalog_refresh           {dirs, files, platform, previous,
//!                                  generation, with_faces}
//!                                  -> {generation, platform_available,
//!                                      files, added, changed, removed}
//!                                  (each file: {key, path, len, modified_ns,
//!                                  faces})
//!
//! Pairs (not JSON objects) carry every ordered map so the caller's insertion
//! order survives JSON decoding: index keys and paths are first-seen ordered.

use std::collections::{HashMap, HashSet};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::{Path, PathBuf};
use std::time::UNIX_EPOCH;

use fontist::catalog::{is_font_file, FileStamp};
use fontist::format_spec::{FormatSpec, FormatSpecOptions, VariableAxesInput};
use fontist::formulas::{DeclaredWeights, Formula};
use fontist::located::LocatedFont;
use fontist::plan::plan_install as rust_plan_install;
use serde::{Deserialize, Serialize};

pub use fontist;

/// The fontist-rs rev this kernel is compiled against.
pub const KERNEL_REV: &str = env!("FONTIST_KERNEL_REV");

pub const OP_CANONICAL_FOR: u32 = 1;
pub const OP_PURE_WEIGHT_NAME: u32 = 2;
pub const OP_DECLARED_WEIGHTS_FROM_YAML: u32 = 3;
pub const OP_BUILD_INDEXES: u32 = 4;
pub const OP_CSS_FACES: u32 = 5;
pub const OP_FILE_WEIGHT: u32 = 6;
pub const OP_WEIGHTS_FOR: u32 = 7;
pub const OP_MANIFEST_LOCATE: u32 = 8;
pub const OP_MANIFEST_SELECT_LOCATED: u32 = 9;
pub const OP_MANIFEST_GROUP_PATHS: u32 = 10;
pub const OP_PLAN_INSTALL: u32 = 11;
pub const OP_FORMAT_SPEC: u32 = 12;
pub const OP_PARSE_INSTANCE_COORDINATES: u32 = 13;
pub const OP_FONT_DIRS: u32 = 14;
pub const OP_GENERIC_FAMILY: u32 = 15;
pub const OP_SCOPED_CANONICAL_FAMILY: u32 = 16;
pub const OP_SCOPED_HAS_STYLE: u32 = 17;
pub const OP_SCOPED_FACE: u32 = 18;
pub const OP_SCOPED_EXACT_FACE: u32 = 19;
pub const OP_SCOPED_TRAITS_OF: u32 = 20;
pub const OP_SCOPED_LINKED_STYLE: u32 = 21;
pub const OP_SCOPED_AXES: u32 = 22;
pub const OP_SCOPED_SUBSTITUTE_FAMILY: u32 = 23;
pub const OP_SCOPED_REPLACEMENT_FACE: u32 = 24;
pub const OP_SCOPED_FALLBACK: u32 = 25;
pub const OP_SCOPED_POSTSCRIPT_FACE: u32 = 26;
pub const OP_SCOPED_FAMILIES: u32 = 27;
pub const OP_SCOPED_FAMILY_INFOS: u32 = 28;
pub const OP_SCOPED_STYLES: u32 = 29;
pub const OP_METRIC_FAMILY_CANDIDATES: u32 = 30;
pub const OP_SCOPED_HAS_FAMILY: u32 = 31;
pub const OP_PLATFORM_LISTING: u32 = 32;
pub const OP_CATALOG_REFRESH: u32 = 33;

/// Why a kernel operation failed: a kernel error message, or a caught panic.
#[derive(Debug)]
pub enum Failure {
    Error(String),
    Panic,
}

impl Failure {
    pub fn message(&self) -> &str {
        match self {
            Failure::Error(message) => message,
            Failure::Panic => "fontist kernel panicked",
        }
    }
}

/// Run one kernel operation, catching panics so a bad input never unwinds
/// across the magnus or C ABI boundary.
pub fn call(op: u32, input: &[u8]) -> Result<Vec<u8>, Failure> {
    match catch_unwind(AssertUnwindSafe(|| dispatch(op, input))) {
        Ok(Ok(payload)) => Ok(payload),
        Ok(Err(message)) => Err(Failure::Error(message)),
        Err(_) => Err(Failure::Panic),
    }
}

fn dispatch(op: u32, input: &[u8]) -> Result<Vec<u8>, String> {
    match op {
        OP_CANONICAL_FOR => canonical_for(input),
        OP_PURE_WEIGHT_NAME => pure_weight_name(input),
        OP_DECLARED_WEIGHTS_FROM_YAML => declared_weights_from_yaml(input),
        OP_BUILD_INDEXES => build_indexes(input),
        OP_CSS_FACES => css_faces(input),
        OP_FILE_WEIGHT => file_weight(input),
        OP_WEIGHTS_FOR => weights_for(input),
        OP_MANIFEST_LOCATE => manifest_locate(input),
        OP_MANIFEST_SELECT_LOCATED => manifest_select_located(input),
        OP_MANIFEST_GROUP_PATHS => manifest_group_paths(input),
        OP_PLAN_INSTALL => plan_install(input),
        OP_FORMAT_SPEC => format_spec(input),
        OP_PARSE_INSTANCE_COORDINATES => parse_instance_coordinates(input),
        OP_FONT_DIRS => font_dirs(input),
        OP_GENERIC_FAMILY => generic_family(input),
        OP_SCOPED_CANONICAL_FAMILY => scoped_canonical_family(input),
        OP_SCOPED_HAS_STYLE => scoped_has_style(input),
        OP_SCOPED_FACE => scoped_face(input),
        OP_SCOPED_EXACT_FACE => scoped_exact_face(input),
        OP_SCOPED_TRAITS_OF => scoped_traits_of(input),
        OP_SCOPED_LINKED_STYLE => scoped_linked_style(input),
        OP_SCOPED_AXES => scoped_axes(input),
        OP_SCOPED_SUBSTITUTE_FAMILY => scoped_substitute_family(input),
        OP_SCOPED_REPLACEMENT_FACE => scoped_replacement_face(input),
        OP_SCOPED_FALLBACK => scoped_fallback(input),
        OP_SCOPED_POSTSCRIPT_FACE => scoped_postscript_face(input),
        OP_SCOPED_FAMILIES => scoped_families(input),
        OP_SCOPED_FAMILY_INFOS => scoped_family_infos(input),
        OP_SCOPED_STYLES => scoped_styles(input),
        OP_METRIC_FAMILY_CANDIDATES => metric_family_candidates(input),
        OP_SCOPED_HAS_FAMILY => scoped_has_family(input),
        OP_PLATFORM_LISTING => platform_listing(input),
        OP_CATALOG_REFRESH => catalog_refresh(input),
        other => Err(format!("unknown fontist kernel operation {other}")),
    }
}

fn json_string(input: &[u8]) -> Result<String, String> {
    serde_json::from_slice::<String>(input).map_err(|e| format!("invalid request: {e}"))
}

fn to_json<T: Serialize>(value: &T) -> Result<Vec<u8>, String> {
    serde_json::to_vec(value).map_err(|e| format!("invalid response: {e}"))
}

fn canonical_for(input: &[u8]) -> Result<Vec<u8>, String> {
    let name = json_string(input)?;
    to_json(&fontist::weights::canonical_for(&name))
}

fn pure_weight_name(input: &[u8]) -> Result<Vec<u8>, String> {
    let suffix = json_string(input)?;
    to_json(&fontist::weights::pure_weight_name(&suffix))
}

fn declared_weights_from_yaml(input: &[u8]) -> Result<Vec<u8>, String> {
    let yaml = json_string(input)?;
    let formula = Formula::from_yaml_str(&yaml).map_err(|e| format!("invalid formula: {e}"))?;
    let entries: Vec<(String, String, i32)> = formula
        .declared()
        .entries()
        .iter()
        .cloned()
        .collect();
    to_json(&entries)
}

#[derive(Serialize)]
struct IndexResponse {
    default_family: Vec<(String, Vec<String>)>,
    preferred_family: Vec<(String, Vec<String>)>,
    filename: Vec<(String, Vec<String>)>,
    unreadable: Vec<(String, String)>,
}

fn build_indexes(input: &[u8]) -> Result<Vec<u8>, String> {
    #[derive(Deserialize)]
    struct Request {
        files: Vec<(String, String)>,
        #[serde(default)]
        formulas_dir: String,
    }

    let request: Request =
        serde_json::from_slice(input).map_err(|e| format!("invalid build_indexes request: {e}"))?;
    let (indexes, unreadable) =
        fontist::index::build_indexes(&request.files, &request.formulas_dir);
    let response = IndexResponse {
        default_family: indexes.default_family,
        preferred_family: indexes.preferred_family,
        filename: indexes.filename,
        unreadable: unreadable
            .into_iter()
            .map(|entry| (entry.path, entry.message))
            .collect(),
    };
    to_json(&response)
}

fn css_faces(input: &[u8]) -> Result<Vec<u8>, String> {
    let names: Vec<String> =
        serde_json::from_slice(input).map_err(|e| format!("invalid css_faces request: {e}"))?;
    let faces: Vec<(i32, bool, usize)> = fontist::styles::faces(&names)
        .into_iter()
        .map(|face| (face.weight, face.italic, face.style_index))
        .collect();
    to_json(&faces)
}

fn file_weight(input: &[u8]) -> Result<Vec<u8>, String> {
    #[derive(Deserialize)]
    struct Request {
        path: String,
        #[serde(default)]
        font_index: Option<i64>,
    }

    let request: Request =
        serde_json::from_slice(input).map_err(|e| format!("invalid file_weight request: {e}"))?;
    let font_index = request
        .font_index
        .and_then(|index| usize::try_from(index).ok());
    to_json(&fontist::weights::file_weight(&request.path, font_index))
}

fn weights_for(input: &[u8]) -> Result<Vec<u8>, String> {
    #[derive(Deserialize)]
    struct Request {
        family: String,
        located: Vec<LocatedFont>,
        #[serde(default)]
        declared: Vec<(String, String, i32)>,
    }

    let request: Request =
        serde_json::from_slice(input).map_err(|e| format!("invalid weights_for request: {e}"))?;
    let declared = DeclaredWeights::new(request.declared);
    let cuts = fontist::weights::weights_for(&request.family, &request.located, Some(&declared));
    to_json(&cuts)
}

/// The FormatSpec fields as the Ruby FormatSpec model carries them.
#[derive(Debug, Clone, Deserialize)]
#[serde(default)]
struct SpecFields {
    format: Option<String>,
    variable_axes: Option<Vec<String>>,
    prefer_variable: bool,
    variable: Option<bool>,
    all_variants: bool,
    prefer_format: Option<String>,
    transcode_path: Option<String>,
    keep_original: bool,
    collection_index: Option<i64>,
    subset_unicodes: Option<String>,
    subset_text: Option<String>,
    instance: Option<String>,
    weights: Vec<i32>,
    fallback_to_original: bool,
}

impl Default for SpecFields {
    fn default() -> Self {
        Self {
            format: None,
            variable_axes: None,
            prefer_variable: false,
            variable: None,
            all_variants: false,
            prefer_format: None,
            transcode_path: None,
            keep_original: true,
            collection_index: None,
            subset_unicodes: None,
            subset_text: None,
            instance: None,
            weights: Vec::new(),
            fallback_to_original: false,
        }
    }
}

impl From<SpecFields> for FormatSpec {
    fn from(fields: SpecFields) -> Self {
        FormatSpec {
            format: fields.format,
            variable_axes: fields.variable_axes,
            prefer_variable: fields.prefer_variable,
            variable: fields.variable,
            all_variants: fields.all_variants,
            prefer_format: fields.prefer_format,
            transcode_path: fields.transcode_path,
            keep_original: fields.keep_original,
            collection_index: fields.collection_index,
            subset_unicodes: fields.subset_unicodes,
            subset_text: fields.subset_text,
            instance: fields.instance,
            weights: fields.weights,
            fallback_to_original: fields.fallback_to_original,
        }
    }
}

fn manifest_locate(input: &[u8]) -> Result<Vec<u8>, String> {
    #[derive(Deserialize)]
    struct Request {
        family: String,
        #[serde(default)]
        styles: Vec<String>,
        located: Vec<LocatedFont>,
        #[serde(default)]
        spec: SpecFields,
    }

    let request: Request = serde_json::from_slice(input)
        .map_err(|e| format!("invalid manifest_locate request: {e}"))?;
    let spec: FormatSpec = request.spec.into();
    let cuts = fontist::manifest::locate(
        &request.family,
        &request.styles,
        &request.located,
        &spec,
    );
    to_json(&cuts)
}

fn manifest_select_located(input: &[u8]) -> Result<Vec<u8>, String> {
    #[derive(Deserialize)]
    struct Request {
        located: Vec<LocatedFont>,
        #[serde(default)]
        spec: SpecFields,
    }

    let request: Request = serde_json::from_slice(input)
        .map_err(|e| format!("invalid manifest_select_located request: {e}"))?;
    let spec: FormatSpec = request.spec.into();
    let selected = fontist::manifest::select_located(&spec, &request.located);
    to_json(&selected)
}

fn manifest_group_paths(input: &[u8]) -> Result<Vec<u8>, String> {
    #[derive(Deserialize)]
    struct Request {
        located: Vec<LocatedFont>,
    }

    let request: Request = serde_json::from_slice(input)
        .map_err(|e| format!("invalid manifest_group_paths request: {e}"))?;
    to_json(&fontist::manifest::group_paths(&request.located))
}

fn plan_install(input: &[u8]) -> Result<Vec<u8>, String> {
    #[derive(Deserialize)]
    struct Request {
        formula: String,
        family: String,
        #[serde(default)]
        requested: Vec<i32>,
        #[serde(default)]
        present: Vec<i32>,
    }

    let request: Request =
        serde_json::from_slice(input).map_err(|e| format!("invalid plan_install request: {e}"))?;
    let formula =
        Formula::from_yaml_str(&request.formula).map_err(|e| format!("invalid formula: {e}"))?;
    let plan = rust_plan_install(
        &formula,
        &request.family,
        &request.requested,
        &request.present,
    );
    to_json(&plan)
}

#[derive(Serialize)]
struct FormatSpecView {
    format: Option<String>,
    variable_axes: Option<Vec<String>>,
    prefer_variable: bool,
    variable: Option<bool>,
    all_variants: bool,
    prefer_format: Option<String>,
    transcode_path: Option<String>,
    keep_original: bool,
    collection_index: Option<i64>,
    subset_unicodes: Option<String>,
    subset_text: Option<String>,
    instance: Option<String>,
    weights: Vec<i32>,
    fallback_to_original: bool,
    has_constraints: bool,
    variable_requested: bool,
    static_requested: bool,
    axes: Vec<String>,
    subset_requested: bool,
    instance_requested: bool,
    specific_collection_index: bool,
}

fn format_spec(input: &[u8]) -> Result<Vec<u8>, String> {
    #[derive(Deserialize)]
    struct Request {
        #[serde(default)]
        options: OptionOptions,
    }

    #[derive(Deserialize, Default)]
    #[serde(default)]
    struct OptionOptions {
        format: Option<String>,
        variable_axes: Option<serde_json::Value>,
        prefer_variable: bool,
        variable: bool,
        static_only: bool,
        both: bool,
        prefer_format: Option<String>,
        transcode_path: Option<String>,
        keep_original: Option<bool>,
        collection_index: Option<i64>,
        weights: Option<Vec<i32>>,
        subset_unicodes: Option<String>,
        subset_text: Option<String>,
        instance: Option<String>,
        fallback_to_original: bool,
    }

    let request: Request =
        serde_json::from_slice(input).map_err(|e| format!("invalid format_spec request: {e}"))?;
    let options = request.options;
    let variable_axes = match options.variable_axes {
        None | Some(serde_json::Value::Null) => None,
        Some(serde_json::Value::String(text)) => Some(VariableAxesInput::Text(text)),
        Some(serde_json::Value::Array(values)) => {
            let mut list = Vec::with_capacity(values.len());
            for value in values {
                let text = value
                    .as_str()
                    .ok_or_else(|| "variable_axes entries must be strings".to_string())?;
                list.push(text.to_string());
            }
            Some(VariableAxesInput::List(list))
        }
        Some(_) => return Err("variable_axes must be a string or a list".to_string()),
    };
    let spec = FormatSpec::from_options(&FormatSpecOptions {
        format: options.format,
        variable_axes,
        prefer_variable: options.prefer_variable,
        variable: options.variable,
        static_only: options.static_only,
        both: options.both,
        prefer_format: options.prefer_format,
        transcode_path: options.transcode_path,
        keep_original: options.keep_original,
        collection_index: options.collection_index,
        weights: options.weights,
        subset_unicodes: options.subset_unicodes,
        subset_text: options.subset_text,
        instance: options.instance,
        fallback_to_original: options.fallback_to_original,
    });
    let view = FormatSpecView {
        format: spec.format.clone(),
        variable_axes: spec.variable_axes.clone(),
        prefer_variable: spec.prefer_variable,
        variable: spec.variable,
        all_variants: spec.all_variants,
        prefer_format: spec.prefer_format.clone(),
        transcode_path: spec.transcode_path.clone(),
        keep_original: spec.keep_original,
        collection_index: spec.collection_index,
        subset_unicodes: spec.subset_unicodes.clone(),
        subset_text: spec.subset_text.clone(),
        instance: spec.instance.clone(),
        weights: spec.weights.clone(),
        fallback_to_original: spec.fallback_to_original,
        has_constraints: spec.has_constraints(),
        variable_requested: spec.variable_requested(),
        static_requested: spec.static_requested(),
        axes: spec.axes().to_vec(),
        subset_requested: spec.subset_requested(),
        instance_requested: spec.instance_requested(),
        specific_collection_index: spec.specific_collection_index(),
    };
    to_json(&view)
}

fn parse_instance_coordinates(input: &[u8]) -> Result<Vec<u8>, String> {
    let instance = json_string(input)?;
    let coords = fontist::format_spec::parse_instance_coordinates(&instance)?;
    to_json(&coords)
}


// ---- discovery, generic families and the scoped policy (fontist#706) ------

#[derive(Debug, Default, serde::Deserialize)]
#[serde(default)]
struct EnvFields {
    os: Option<String>,
    root: Option<String>,
    home: Option<String>,
    xdg_data_home: Option<String>,
    xdg_data_dirs: Option<String>,
    xdg_config_home: Option<String>,
    fontconfig_file: Option<String>,
    fontconfig_path: Option<String>,
    flatpak: bool,
    windir: Option<String>,
    local_app_data: Option<String>,
}

impl EnvFields {
    fn env(&self) -> Result<fontist::env::FontEnv, String> {
        let os = match &self.os {
            Some(name) => fontist::env::Os::from_name(name)
                .ok_or_else(|| format!("unknown platform: {name}"))?,
            None => fontist::env::Os::current(),
        };
        let path = |value: &Option<String>| value.as_ref().map(std::path::PathBuf::from);
        Ok(fontist::env::FontEnv {
            os,
            root: path(&self.root).unwrap_or_else(|| std::path::PathBuf::from("/")),
            home: path(&self.home),
            xdg_data_home: path(&self.xdg_data_home),
            xdg_data_dirs: self.xdg_data_dirs.as_ref().map(std::ffi::OsString::from),
            xdg_config_home: path(&self.xdg_config_home),
            fontconfig_file: path(&self.fontconfig_file),
            fontconfig_path: self
                .fontconfig_path
                .as_ref()
                .map(std::ffi::OsString::from),
            flatpak: self.flatpak,
            windir: path(&self.windir),
            local_app_data: path(&self.local_app_data),
        })
    }
}

#[derive(Serialize)]
struct FontDirsOut {
    font_dirs: Vec<String>,
    office_dirs: Vec<String>,
}

fn font_dirs(input: &[u8]) -> Result<Vec<u8>, String> {
    let fields: EnvFields =
        serde_json::from_slice(input).map_err(|e| format!("invalid font_dirs request: {e}"))?;
    let env = fields.env()?;
    let font_dirs = fontist::env::font_dirs(&env)
        .into_iter()
        .map(|p| p.to_string_lossy().into_owned())
        .collect();
    let office_dirs = fontist::env::office_font_dirs(&env)
        .into_iter()
        .map(|p| p.to_string_lossy().into_owned())
        .collect();
    to_json(&FontDirsOut {
        font_dirs,
        office_dirs,
    })
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
struct ScopedBase {
    own: Vec<LocatedFont>,
    faces: Vec<LocatedFont>,
}

#[derive(Debug, Deserialize)]
struct GenericFamilyRequest {
    generic: String,
    #[serde(default)]
    os: Option<String>,
    #[serde(default)]
    service: Vec<String>,
    #[serde(default)]
    sans_service: Vec<String>,
    #[serde(flatten)]
    base: ScopedBase,
}

fn generic_family(input: &[u8]) -> Result<Vec<u8>, String> {
    let request: GenericFamilyRequest = serde_json::from_slice(input)
        .map_err(|e| format!("invalid generic_family request: {e}"))?;
    let generic = fontist::generic::Generic::from_css_name(&request.generic)
        .ok_or_else(|| format!("unknown generic family: {}", request.generic))?;
    let os = match &request.os {
        Some(name) => fontist::env::Os::from_name(name)
            .ok_or_else(|| format!("unknown platform: {name}"))?,
        None => fontist::env::Os::current(),
    };
    let scope = fontist::scoped::ScopedFonts::new(&request.base.own, &request.base.faces);
    to_json(&scope.generic_family(generic, os, &request.service, &request.sans_service))
}

#[derive(Debug, Deserialize)]
struct ScopedFamilyRequest {
    family: String,
    #[serde(default)]
    style: Option<String>,
    #[serde(flatten)]
    base: ScopedBase,
}

fn scoped_canonical_family(input: &[u8]) -> Result<Vec<u8>, String> {
    let request: ScopedFamilyRequest = serde_json::from_slice(input)
        .map_err(|e| format!("invalid scoped_canonical_family request: {e}"))?;
    let scope = fontist::scoped::ScopedFonts::new(&request.base.own, &request.base.faces);
    to_json(&scope.canonical_family(&request.family))
}

fn scoped_has_family(input: &[u8]) -> Result<Vec<u8>, String> {
    let request: ScopedFamilyRequest = serde_json::from_slice(input)
        .map_err(|e| format!("invalid scoped_has_family request: {e}"))?;
    let scope = fontist::scoped::ScopedFonts::new(&request.base.own, &request.base.faces);
    to_json(&scope.has_family(&request.family))
}

fn scoped_has_style(input: &[u8]) -> Result<Vec<u8>, String> {
    let request: ScopedFamilyRequest = serde_json::from_slice(input)
        .map_err(|e| format!("invalid scoped_has_style request: {e}"))?;
    let scope = fontist::scoped::ScopedFonts::new(&request.base.own, &request.base.faces);
    to_json(&scope.has_style(
        &request.family,
        request.style.as_deref().unwrap_or("Regular"),
    ))
}

fn scoped_face(input: &[u8]) -> Result<Vec<u8>, String> {
    let request: ScopedFamilyRequest = serde_json::from_slice(input)
        .map_err(|e| format!("invalid scoped_face request: {e}"))?;
    let scope = fontist::scoped::ScopedFonts::new(&request.base.own, &request.base.faces);
    to_json(&scope.face(
        &request.family,
        request.style.as_deref().unwrap_or("Regular"),
    ))
}

fn scoped_exact_face(input: &[u8]) -> Result<Vec<u8>, String> {
    let request: ScopedFamilyRequest = serde_json::from_slice(input)
        .map_err(|e| format!("invalid scoped_exact_face request: {e}"))?;
    let scope = fontist::scoped::ScopedFonts::new(&request.base.own, &request.base.faces);
    to_json(&scope.exact_face(
        &request.family,
        request.style.as_deref().unwrap_or("Regular"),
    ))
}

fn scoped_traits_of(input: &[u8]) -> Result<Vec<u8>, String> {
    let request: ScopedFamilyRequest = serde_json::from_slice(input)
        .map_err(|e| format!("invalid scoped_traits_of request: {e}"))?;
    let scope = fontist::scoped::ScopedFonts::new(&request.base.own, &request.base.faces);
    to_json(&scope.traits_of(
        &request.family,
        request.style.as_deref().unwrap_or("Regular"),
    ))
}

#[derive(Debug, Deserialize)]
struct ScopedLinkedStyleRequest {
    family: String,
    current: String,
    #[serde(default)]
    bold: Option<bool>,
    #[serde(default)]
    italic: Option<bool>,
    #[serde(flatten)]
    base: ScopedBase,
}

fn scoped_linked_style(input: &[u8]) -> Result<Vec<u8>, String> {
    let request: ScopedLinkedStyleRequest = serde_json::from_slice(input)
        .map_err(|e| format!("invalid scoped_linked_style request: {e}"))?;
    let scope = fontist::scoped::ScopedFonts::new(&request.base.own, &request.base.faces);
    to_json(&scope.linked_style(
        &request.family,
        &request.current,
        request.bold,
        request.italic,
    ))
}

fn scoped_axes(input: &[u8]) -> Result<Vec<u8>, String> {
    let request: ScopedFamilyRequest = serde_json::from_slice(input)
        .map_err(|e| format!("invalid scoped_axes request: {e}"))?;
    let scope = fontist::scoped::ScopedFonts::new(&request.base.own, &request.base.faces);
    to_json(&scope.axes(
        &request.family,
        request.style.as_deref().unwrap_or("Regular"),
    ))
}

fn scoped_substitute_family(input: &[u8]) -> Result<Vec<u8>, String> {
    let request: ScopedFamilyRequest = serde_json::from_slice(input)
        .map_err(|e| format!("invalid scoped_substitute_family request: {e}"))?;
    let scope = fontist::scoped::ScopedFonts::new(&request.base.own, &request.base.faces);
    to_json(&scope.substitute_family(&request.family))
}

/// Host-supplied per-face coverage ranges: `(path, collection_index,
/// [[start, end], ...])`.
type CoverageInput = Vec<(String, Option<i64>, Vec<(u32, u32)>)>;

#[derive(Debug, Deserialize)]
struct ScopedReplacementRequest {
    family: String,
    style: String,
    characters: String,
    #[serde(default)]
    coverage: CoverageInput,
    #[serde(flatten)]
    base: ScopedBase,
}

fn scoped_replacement_face(input: &[u8]) -> Result<Vec<u8>, String> {
    let request: ScopedReplacementRequest = serde_json::from_slice(input)
        .map_err(|e| format!("invalid scoped_replacement_face request: {e}"))?;
    let scope = fontist::scoped::ScopedFonts::new(&request.base.own, &request.base.faces);
    let coverage = fontist::scoped::RangeCoverage::new(request.coverage);
    let characters: Vec<char> = request.characters.chars().collect();
    to_json(&scope.replacement_face(
        &request.family,
        &request.style,
        &characters,
        &coverage,
    ))
}

#[derive(Debug, Deserialize)]
struct ScopedFallbackRequest {
    c: String,
    #[serde(default)]
    exclude: Option<(String, Option<i64>)>,
    #[serde(default)]
    language: Option<String>,
    #[serde(default)]
    prefer_sans: Option<bool>,
    #[serde(default)]
    coverage: CoverageInput,
    #[serde(flatten)]
    base: ScopedBase,
}

fn scoped_fallback(input: &[u8]) -> Result<Vec<u8>, String> {
    let request: ScopedFallbackRequest = serde_json::from_slice(input)
        .map_err(|e| format!("invalid scoped_fallback request: {e}"))?;
    let scope = fontist::scoped::ScopedFonts::new(&request.base.own, &request.base.faces);
    let coverage = fontist::scoped::RangeCoverage::new(request.coverage);
    let mut chars = request.c.chars();
    let c = match (chars.next(), chars.next()) {
        (Some(c), None) => c,
        _ => return Err(format!("expected one character, got {:?}", request.c)),
    };
    to_json(&scope.fallback_for(
        c,
        request.exclude.as_ref(),
        request.language.as_deref(),
        request.prefer_sans,
        &coverage,
    ))
}

#[derive(Debug, Deserialize)]
struct ScopedPostscriptRequest {
    name: String,
    #[serde(flatten)]
    base: ScopedBase,
}

fn scoped_postscript_face(input: &[u8]) -> Result<Vec<u8>, String> {
    let request: ScopedPostscriptRequest = serde_json::from_slice(input)
        .map_err(|e| format!("invalid scoped_postscript_face request: {e}"))?;
    let scope = fontist::scoped::ScopedFonts::new(&request.base.own, &request.base.faces);
    to_json(&scope.postscript_face(&request.name))
}

#[derive(Debug, Deserialize)]
struct ScopedOnlyRequest {
    #[serde(flatten)]
    base: ScopedBase,
}

fn scoped_families(input: &[u8]) -> Result<Vec<u8>, String> {
    let request: ScopedOnlyRequest = serde_json::from_slice(input)
        .map_err(|e| format!("invalid scoped_families request: {e}"))?;
    let scope = fontist::scoped::ScopedFonts::new(&request.base.own, &request.base.faces);
    to_json(&scope.families())
}

fn scoped_family_infos(input: &[u8]) -> Result<Vec<u8>, String> {
    let request: ScopedOnlyRequest = serde_json::from_slice(input)
        .map_err(|e| format!("invalid scoped_family_infos request: {e}"))?;
    let scope = fontist::scoped::ScopedFonts::new(&request.base.own, &request.base.faces);
    to_json(&scope.family_infos())
}

fn scoped_styles(input: &[u8]) -> Result<Vec<u8>, String> {
    let request: ScopedFamilyRequest = serde_json::from_slice(input)
        .map_err(|e| format!("invalid scoped_styles request: {e}"))?;
    let scope = fontist::scoped::ScopedFonts::new(&request.base.own, &request.base.faces);
    to_json(&scope.styles(&request.family))
}

#[derive(Debug, Deserialize)]
struct FamilyCandidatesRequest {
    family: String,
}

fn metric_family_candidates(input: &[u8]) -> Result<Vec<u8>, String> {
    let request: FamilyCandidatesRequest = serde_json::from_slice(input)
        .map_err(|e| format!("invalid metric_family_candidates request: {e}"))?;
    to_json(&fontist::metric::metric_family_candidates(&request.family))
}

// ---- optional platform font listing and incremental catalog reload --------
// (fontist/fontist#711; mirrors fontist-rs 0.1.6 `platform.rs` and
// `catalog.rs`)

#[derive(Serialize)]
struct PlatformListingOut {
    available: bool,
    fonts: Vec<LocatedFont>,
    files: Vec<String>,
}

fn platform_listing(_input: &[u8]) -> Result<Vec<u8>, String> {
    let fonts = fontist::platform::list_fonts();
    // The same sorted, deduplicated PathBuf list as `platform::list_files`.
    let mut paths: Vec<PathBuf> = fonts
        .iter()
        .filter(|face| !face.path.is_empty())
        .map(|face| PathBuf::from(&face.path))
        .collect();
    paths.sort();
    paths.dedup();
    let files: Vec<String> = paths
        .into_iter()
        .map(|path| path.to_string_lossy().into_owned())
        .collect();
    to_json(&PlatformListingOut {
        available: fontist::platform::is_available(),
        fonts,
        files,
    })
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
struct CatalogRefreshRequest {
    dirs: Vec<String>,
    files: Vec<String>,
    platform: bool,
    previous: Vec<CatalogFileIn>,
    generation: u64,
    with_faces: bool,
}

#[derive(Debug, Deserialize)]
struct CatalogFileIn {
    #[serde(default)]
    key: String,
    path: String,
    #[serde(default)]
    len: u64,
    #[serde(default)]
    modified_ns: Option<i64>,
    #[serde(default)]
    faces: Vec<LocatedFont>,
}

#[derive(Debug, Clone, Serialize)]
struct CatalogFileOut {
    key: String,
    path: String,
    len: u64,
    modified_ns: Option<i64>,
    faces: Vec<LocatedFont>,
}

#[derive(Serialize)]
struct CatalogRefreshOut {
    generation: u64,
    platform_available: bool,
    files: Vec<CatalogFileOut>,
    added: Vec<CatalogFileOut>,
    changed: Vec<CatalogFileOut>,
    removed: Vec<CatalogFileOut>,
}

struct DiscoveredCatalogFile {
    key: String,
    path: String,
    stamp: FileStamp,
}

fn catalog_refresh(input: &[u8]) -> Result<Vec<u8>, String> {
    let request: CatalogRefreshRequest = serde_json::from_slice(input)
        .map_err(|e| format!("invalid catalog_refresh request: {e}"))?;

    let (discovered, platform_available) =
        discover_catalog(&request.dirs, &request.files, request.platform);

    let mut previous: HashMap<String, CatalogFileIn> = HashMap::new();
    let mut previous_order: Vec<String> = Vec::new();
    for mut file in request.previous {
        if file.key.is_empty() {
            file.key = catalog_file_key(Path::new(&file.path));
        }
        if !previous.contains_key(&file.key) {
            previous_order.push(file.key.clone());
        }
        previous.insert(file.key.clone(), file);
    }

    let mut next: Vec<CatalogFileOut> = Vec::with_capacity(discovered.len());
    let mut added: Vec<CatalogFileOut> = Vec::new();
    let mut changed: Vec<CatalogFileOut> = Vec::new();

    for found in discovered {
        let modified_ns = system_time_ns(found.stamp.modified);
        let old = previous.remove(&found.key);
        match old {
            Some(old)
                if old.len == found.stamp.len
                    && old.modified_ns == modified_ns
                    && old.path == found.path =>
            {
                // Unchanged: keep the faces read before (fontist-rs
                // `FontCatalog::refresh`).
                next.push(CatalogFileOut {
                    key: found.key,
                    path: found.path,
                    len: found.stamp.len,
                    modified_ns,
                    faces: old.faces,
                });
            }
            Some(_) => {
                let faces = read_catalog_faces(&found.path, request.with_faces);
                let out = CatalogFileOut {
                    key: found.key,
                    path: found.path,
                    len: found.stamp.len,
                    modified_ns,
                    faces,
                };
                changed.push(out.clone());
                next.push(out);
            }
            None => {
                let faces = read_catalog_faces(&found.path, request.with_faces);
                let out = CatalogFileOut {
                    key: found.key,
                    path: found.path,
                    len: found.stamp.len,
                    modified_ns,
                    faces,
                };
                added.push(out.clone());
                next.push(out);
            }
        }
    }

    let mut removed: Vec<CatalogFileOut> = Vec::new();
    for key in previous_order {
        if let Some(old) = previous.remove(&key) {
            removed.push(CatalogFileOut {
                key: old.key,
                path: old.path,
                len: old.len,
                modified_ns: old.modified_ns,
                faces: old.faces,
            });
        }
    }

    let changed_snapshot =
        !added.is_empty() || !changed.is_empty() || !removed.is_empty();
    let generation = if changed_snapshot {
        request.generation.wrapping_add(1)
    } else {
        request.generation
    };

    to_json(&CatalogRefreshOut {
        generation,
        platform_available,
        files: next,
        added,
        changed,
        removed,
    })
}

/// The files currently discoverable from `dirs`, explicit `files` and (when
/// asked) the platform's font service, in the deterministic source order of
/// fontist-rs's `FontCatalog`: directories in order (each sorted), explicit
/// files in order, then platform files sorted; deduplicated by canonical
/// path at the first occurrence.
fn discover_catalog(
    dirs: &[String],
    files: &[String],
    platform: bool,
) -> (Vec<DiscoveredCatalogFile>, bool) {
    let mut seen_files: HashSet<String> = HashSet::new();
    let mut seen_dirs: HashSet<String> = HashSet::new();
    let mut found: Vec<DiscoveredCatalogFile> = Vec::new();

    for dir in dirs {
        let mut collected = Vec::new();
        collect_catalog_dir(Path::new(dir), true, &mut seen_dirs, &mut collected);
        collected.sort();
        for path in collected {
            push_catalog_file(&path, &mut seen_files, &mut found);
        }
    }
    for file in files {
        push_catalog_file(Path::new(file), &mut seen_files, &mut found);
    }
    let platform_available = fontist::platform::is_available();
    if platform {
        for path in fontist::platform::list_files() {
            push_catalog_file(&path, &mut seen_files, &mut found);
        }
    }
    (found, platform_available)
}

fn push_catalog_file(
    path: &Path,
    seen: &mut HashSet<String>,
    out: &mut Vec<DiscoveredCatalogFile>,
) {
    let Some(stamp) = FileStamp::of(path) else {
        return;
    };
    let key = catalog_file_key(path);
    if !seen.insert(key.clone()) {
        return;
    }
    out.push(DiscoveredCatalogFile {
        key,
        path: path.to_string_lossy().into_owned(),
        stamp,
    });
}

/// Recursively collect font files under `dir`, skipping a top-level
/// `.staging` folder and looping links, like fontist-rs's private
/// `FontCatalog::collect_dir`.
fn collect_catalog_dir(
    dir: &Path,
    top: bool,
    seen_dirs: &mut HashSet<String>,
    out: &mut Vec<PathBuf>,
) {
    if !seen_dirs.insert(catalog_file_key(dir)) {
        return;
    }
    let Ok(entries) = std::fs::read_dir(dir) else {
        return;
    };
    let mut children: Vec<PathBuf> = entries.flatten().map(|entry| entry.path()).collect();
    children.sort();
    for path in children {
        let Ok(meta) = std::fs::metadata(&path) else {
            continue;
        };
        if meta.is_dir() {
            if top && path.file_name().is_some_and(|name| name == ".staging") {
                continue;
            }
            collect_catalog_dir(&path, false, seen_dirs, out);
        } else if meta.is_file() && is_font_file(&path) {
            out.push(path);
        }
    }
}

/// A file's identity for deduplication: its canonical path (case-folded on
/// Windows), matching fontist-rs's `FontCatalog::file_key`.
fn catalog_file_key(path: &Path) -> String {
    let canonical = std::fs::canonicalize(path).unwrap_or_else(|_| path.to_path_buf());
    #[cfg(windows)]
    let canonical = PathBuf::from(canonical.to_string_lossy().to_lowercase());
    canonical.to_string_lossy().into_owned()
}

fn system_time_ns(time: Option<std::time::SystemTime>) -> Option<i64> {
    let time = time?;
    match time.duration_since(UNIX_EPOCH) {
        Ok(duration) => i64::try_from(duration.as_nanos()).ok(),
        Err(error) => i64::try_from(error.duration().as_nanos())
            .ok()
            .map(|nanos| -nanos),
    }
}

fn read_catalog_faces(path: &str, with_faces: bool) -> Vec<LocatedFont> {
    if !with_faces {
        return Vec::new();
    }
    fontist::face_facts::read_located_file(Path::new(path))
}
