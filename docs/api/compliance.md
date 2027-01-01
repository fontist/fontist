---
title: Compliance API
---

# Compliance API

Fontist exposes lockfile, SBOM, policy and attribution generation as Ruby
APIs under `Fontist::Lockfile`, `Fontist::Sbom`, `Fontist::Policy`,
`Fontist::Notice` and `Fontist::Licenses`.

## Fontist::Lockfile

### `.build(names = [], formulas: false, installed: false, formula_repo_commit: nil)`

Resolve font family names or formula keys into a deterministic lockfile.
With `installed: true`, installed files in the Fontist library supply actual
OS/2 `fsType` bits, embedding labels and file SHA-256 checksums; with no
names and `installed: true`, all formulas owning installed fonts are selected.

```ruby
lockfile = Fontist::Lockfile.build(["Acme Script"])
lockfile.formulas.first.rfn           # => "no-rfn"
lockfile.formulas.first.resources.first.sha256
```

### `.build_for_formula(formula, font_name: nil, installed: false)`

Build a one-formula lockfile from an existing `Fontist::Formula` instance.

### `.write(names, path, formulas: false, installed: false, format: nil)`

Write the lockfile to `path` (JSON by default; YAML for `.yml`/`.yaml` or
`format: :yaml`) and return the lockfile.

### `.from_file(path)` / `.from_json(json)` / `.from_yaml(yaml)`

Read and validate a lockfile. Invalid content raises
`Fontist::Errors::InvalidLockfileError`.

### `#verify(installed: false, ignore_repo_commit: false)`

Returns `Fontist::LockfileVerification` with `#ok?`, `#issues` and
`#summary`. Issues expose `#path`, `#expected`, `#actual` and `#message`.

## Fontist::Sbom

### `.generate(lockfile_or_path, format:)`

Return the SBOM string for one of `cyclonedx-json`, `cyclonedx-xml`,
`spdx-json` or `spdx-xml`.

### `.write(lockfile_or_path, format:, output: nil)`

Return the SBOM string or write it to `output`.

```ruby
lockfile = Fontist::Lockfile.from_file("fontist.lock.json")
Fontist::Sbom.generate(lockfile, format: "cyclonedx-json")
Fontist::Sbom.generate(lockfile, format: "spdx-json")
Fontist::Sbom::CycloneDx.document(lockfile) # CycloneDX 1.7 model
Fontist::Sbom::Spdx.document(lockfile)      # SPDX 3.0.1 JSON-LD model
```

## Fontist::Policy

### `.from_file(path)`

Load and validate a YAML or JSON policy. Validation failures raise
`Fontist::Errors::InvalidPolicyError`.

### `#evaluate(lockfile)` / `#evaluate_formula(formula, font_name: nil, installed: false)`

Return `Fontist::Policy::Evaluation` with `#allowed?`, `#denied?`,
`#results`, `#allowed_results`, `#denied_results`, `#summary_line` and
`#text_report`.

### `#authorize_license!(formula, font_name: nil, installed: false)`

Evaluate the formula and raise `Fontist::Errors::PolicyViolationError` when
any style is denied; otherwise return the allowed evaluation. Used by
`Fontist::Font.install` when a policy is configured.

### `.render_report(evaluation, format: "text")`

Render `text`, `sarif` (SARIF 2.1.0 JSON) or `junit` (JUnit XML).

### `.load_from_env`

Load the policy path from `FONTIST_POLICY`, or return `nil` when unset.

## Fontist::Notice

### `.notice(lockfile_or_path)`

Return the NOTICE attribution text.

### `.ofl_attributions(lockfile_or_path)`

Return `Fontist::Notice::AttributionFile` structs (`name`, `content`) for
OFL formulas only.

### `.combined_ofl(lockfile_or_path)`

Return a combined OFL attribution text.

### `.write(lockfile_or_path, output: nil, ofl: nil, ofl_dir: nil)`

Write NOTICE, combined OFL, and/or per-formula OFL files. Returns the paths
written.

## Fontist::Licenses

Helpers shared by the compliance features:

- `.rfn_flag(spdx_license)` — `"rfn"`, `"no-rfn"`, `"mixed"` or
  `"unspecified"`
- `.spdx_match?(expression, selector)` — case-insensitive, glob and base-id
  SPDX selector matching
- `.fs_type_from_embedding(labels)` / `.embedding_labels(fs_type)` — OS/2
  `fsType` bit encoding/decoding
- `.ofl_license?(spdx_license:, license_url:, text:)` — OFL detection

See [Compliance, Lockfiles and SBOMs](/guide/compliance) for concepts and
CLI usage.
