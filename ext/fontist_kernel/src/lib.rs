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
//!
//! Pairs (not JSON objects) carry every ordered map so the caller's insertion
//! order survives JSON decoding: index keys and paths are first-seen ordered.

use std::panic::{catch_unwind, AssertUnwindSafe};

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
