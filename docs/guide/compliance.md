---
title: Compliance, Lockfiles and SBOMs
---

# Compliance, Lockfiles and SBOMs

Fontist can pin the fonts a project resolves to, export standards-based
software bills of materials (SBOMs), enforce a compliance policy
non-interactively, and generate attribution notices.

## Lockfiles

`fontist lock write` resolves one or more font families or formula keys and
writes a deterministic JSON lockfile (YAML is also supported with
`--format yaml` or a `.yml`/`.yaml` output path). The lockfile records:

- The pinned formula repository commit (`formula_repo_commit`)
- Each selected formula's license category (`open`, `proprietary`, `unknown`),
  SPDX license expression, RFN flag (`rfn`, `no-rfn`, `mixed`,
  `unspecified`), license URL, license text and copyright
- Resolved resource names, source provenance (`google`, `apple_cdn`,
  `windows_fod`, `archive`, or `manual`), URLs, SHA-256 checksums, file sizes,
  formats and contained files
- Selected fonts and styles, their files, formats, variable axes and
  per-style resource assignment
- OS/2 `fsType` bits (`fs_type`) and decoded embedding restriction labels
  (`embedding`)

No timestamps or machine-local paths are written, and formulas, resources,
fonts and styles are sorted deterministically, so the same inputs always
produce byte-identical output. With `--installed`, installed font files in
the Fontist library supply the actual OS/2 `fsType`, decoded embedding labels
and file SHA-256 checksums instead of values derived from formula metadata.

```sh
# Write a lockfile for a family or formula key
fontist lock write "Acme Script" --output fontist.lock.json
fontist lock write acme_serif --output fontist.lock.json

# Include installed file checksums and OS/2 fsType
fontist lock write "Installed Sample" --installed --output fontist.lock.json

# Write a lockfile for every formula owning installed fonts
fontist lock write --installed --output fontist.lock.json

# Verify later against the current formula repository and installed files
fontist lock verify fontist.lock.json
fontist lock verify fontist.lock.json --installed
fontist lock verify fontist.lock.json --ignore-repo-commit
```

`fontist lock verify` compares the pinned commit (unless
`--ignore-repo-commit` is passed) and every recorded formula, resource,
font, style, license, provenance, `fsType` and RFN field with the current
formula repository. Drift is reported with the exact field path, and the
command exits with code `19` (`STATUS_LOCKFILE_MISMATCH`).

### Ruby API

```ruby
lockfile = Fontist::Lockfile.build(["Acme Script"])
json = Fontist::Lockfile.serialize(lockfile)          # canonical JSON
Fontist::Lockfile.write(["Acme Script"], "fontist.lock.json")

restored = Fontist::Lockfile.from_file("fontist.lock.json")
verification = restored.verify
verification.ok?      # => true
verification.issues   # => [] or issues with path/expected/actual
```

## SBOM export

`fontist sbom write` emits a CycloneDX 1.7 or SPDX 3.0.1 SBOM for a font
selection or an existing lockfile. All output is deterministic: serial
numbers, document identifiers and timestamps derive from the lockfile and
pinned formula repository state rather than the wall clock. Set
`SOURCE_DATE_EPOCH` to pin the timestamp explicitly.

| Format | Option |
|--------|--------|
| CycloneDX 1.7 JSON | `--format cyclonedx-json` (default) |
| CycloneDX 1.7 XML | `--format cyclonedx-xml` |
| SPDX 3.0.1 JSON-LD | `--format spdx-json` |
| SPDX 3.0.1 XML | `--format spdx-xml` |

```sh
fontist sbom write "Acme Script" --format cyclonedx-json --output fonts.cdx.json
fontist sbom write "Acme Script" --format cyclonedx-xml --output fonts.cdx.xml
fontist sbom write "Acme Script" --format spdx-json --output fonts.spdx.json
fontist sbom write --lockfile fontist.lock.json --format spdx-xml --output fonts.spdx.xml
```

CycloneDX output includes a deterministic `serialNumber`, metadata timestamp,
tool component, BOM author, a root component with lockfile metadata
properties, one `file` component per resource and per selected font style,
SHA-256 hashes (resource checksums, plus installed file checksums in
`--installed` mode), SPDX license expressions or named license categories,
external references for resource URLs, homepage and license URL, supplier
information, and a dependency graph from the root to every component.
Font-specific metadata is carried in CycloneDX `properties`:
`fontist:formula`, `fontist:family`, `fontist:style`,
`fontist:license_category`, `fontist:spdx_license`, `fontist:rfn`,
`fontist:fs_type`, `fontist:embedding`, `fontist:sources`,
`fontist:source`, `fontist:resource`, `fontist:resource_sha256`,
`fontist:resource_urls`, `fontist:formula_repo_commit` and copyright fields.

SPDX output is an SPDX 3.0.1 JSON-LD graph containing `CreationInfo`, `Tool`,
`Organization`, `SpdxDocument`, `software_Sbom`, `software_Package`,
`software_File`, `simplelicensing_LicenseExpression` and `Relationship`
elements (`contains`, `hasDeclaredLicense`). Packages carry version,
download location, homepage, supplier, copyright, attribution text, source
info, resource SHA-256 `verifiedUsing` hashes and a `comment` property with
the license category, RFN flag, `fsType` values and embedding labels. Files
carry content type, copyright, installed file hashes and the per-style
`fontist:` metadata comment (`fs_type`, `embedding`, `rfn`, source, resource
SHA-256 and URLs). The `spdx-xml` format renders the same graph as XML (SPDX
3.0.1 defines JSON-LD as its normative serialization).

This covers the CISA 2026 SBOM minimum elements: supplier, component name,
component version, unique identifiers, dependency relationships, SBOM author
and timestamp, hashes, licenses and provenance.

### Ruby API

```ruby
lockfile = Fontist::Lockfile.from_file("fontist.lock.json")
sbom = Fontist::Sbom.generate(lockfile, format: "cyclonedx-json")
Fontist::Sbom.write(lockfile, format: "spdx-xml", output: "fonts.spdx.xml")

# Models are available for programmatic use
cdx = Fontist::Sbom::CycloneDx.document(lockfile)
spdx = Fontist::Sbom::Spdx.document(lockfile)
```

## Compliance policy

A policy is a YAML or JSON document that evaluates license category, SPDX
license expression, RFN flag, OS/2 `fsType` bits/embedding, source
provenance, formula and font selectors.

```yaml
schema_version: 1
name: Open Fonts Policy
description: Allow open non-RFN fonts from trusted sources.
default: deny
rules:
  - id: deny-restricted-embedding
    description: Deny fonts restricted by OS/2 fsType embedding bits
    action: deny
    embedding: [restricted-license, no-subsetting]
  - id: allow-open-no-rfn
    description: Allow open non-RFN fonts from google or archive provenance
    action: allow
    license_category: open
    rfn: no-rfn
    sources_allowlist: [google, archive]
```

Rule condition fields accept either a scalar or a list:

| Field | Matches when |
|-------|--------------|
| `license_category` | Any value equals the formula's category (`open`, `proprietary`, `unknown`, or `*`) |
| `spdx_license` | Any value matches the SPDX expression (case-insensitive, `*` wildcards, or the suffix-less base of `OFL-1.1-RFN`/`OFL-1.1-no-RFN`) |
| `rfn` | Any value equals `rfn`, `no-rfn`, `mixed`, `unspecified`, or `*` |
| `embedding` | Any listed restriction label is present in the style's `fsType` embedding labels |
| `fs_type_bits` | Any named or numeric bit is set in the OS/2 `fsType` (e.g. `restricted-license`, `no-subsetting`, `0x0100`) |
| `fs_type` | The exact `fsType` value matches (e.g. `0x0200`, `0`, `installable`) |
| `source` | Any of the formula's provenance sources matches the list (glob supported) |
| `sources_allowlist` | The formula has at least one source and every source is in the list |
| `formula` | The formula key or name matches (glob) |
| `font` | The font family name matches (glob) |

All condition fields present in a rule must match (AND); values inside one
field match with OR semantics. Rules are evaluated in order and the first
matching rule wins; if no rule matches, `default` (`allow` or `deny`) applies.
A rule with no conditions matches every target. Every rule must have an `id`
and an `action` (`allow` or `deny`); invalid values fail validation with
`Fontist::Errors::InvalidPolicyError`.

```sh
# Check resolved fonts (or an existing lockfile)
fontist policy check "Acme Script" --policy policy.yml
fontist policy check --lockfile fontist.lock.json --policy policy.yml

# Machine-readable reports
fontist policy check "Acme Script" --policy policy.yml --report sarif --output policy.sarif
fontist policy check "Acme Script" --policy policy.yml --report junit --output policy.xml

# Check installed fonts (no FONT arguments: all installed formulas)
fontist policy check --installed --policy policy.yml

# FONTIST_POLICY provides the policy path when --policy is omitted
FONTIST_POLICY=policy.yml fontist policy check "Acme Script"
```

The command exits `0` when every evaluated style is allowed and `18`
(`STATUS_POLICY_VIOLATION`) when any style is denied. Reports are still
written before returning the violation status. `--report text` (default)
prints a human-readable table; `--report sarif` emits SARIF 2.1.0 with a rule
descriptor per referenced rule, `error` results for denials, physical
locations at the font file and `fontist` result properties; `--report junit`
emits JUnit XML with one testcase per evaluated style and a `failure` element
for denials.

### License confirmation integration

A policy can be applied to installation:

```sh
fontist install --policy policy.yml "Proprietary Sans"
FONTIST_POLICY=policy.yml fontist install "Proprietary Sans"
```

The policy is evaluated before the existing license confirmation step. A
denial raises `Fontist::Errors::PolicyViolationError` (CLI exit code `18`).
When the policy allows a font that requires a license agreement, the policy
approval is treated as non-interactive license acceptance, so compliant
installs can run in CI without `--accept-all-licenses` or prompts. Without a
policy the existing interactive/`--accept-all-licenses` behavior is unchanged.

### Ruby API

```ruby
policy = Fontist::Policy.from_file("policy.yml")
lockfile = Fontist::Lockfile.build(["Acme Script"])
evaluation = policy.evaluate(lockfile)
evaluation.allowed?        # => true / false
evaluation.denied_results  # => Array<Fontist::Policy::EvaluationResult>
evaluation.text_report
Fontist::Policy.render_report(evaluation, format: "sarif")
Fontist::Policy.render_report(evaluation, format: "junit")

# During a custom install flow
policy.authorize_license!(formula, font_name: "Proprietary Sans")
```

## Attribution notices and OFL files

`fontist policy notice` generates a `NOTICE` file from the lockfile and OFL
1.1 attribution files for every formula detected as OFL (via SPDX identifier,
license URL or license text):

```sh
# Print NOTICE to stdout
fontist policy notice "Acme Script"

# Write NOTICE, a combined OFL file, and per-formula OFL files
fontist policy notice "Acme Script" \
  --output NOTICE --ofl OFL.txt --ofl-dir OFL

# From an existing lockfile
fontist policy notice --lockfile fontist.lock.json --output NOTICE --ofl-dir OFL
```

The NOTICE lists each formula's license category, SPDX expression, RFN flag,
license URL, copyright, sources, selected fonts/styles with `fsType` and
embedding bits, and license text. Each OFL file carries the copyright
notices, RFN flag, SPDX identifier, covered font files and the full SIL Open
Font License 1.1 text (using the formula's own license text when it contains
the complete license, otherwise the bundled canonical text).

```ruby
lockfile = Fontist::Lockfile.from_file("fontist.lock.json")
Fontist::Notice.notice(lockfile)
Fontist::Notice.ofl_attributions(lockfile) # => [AttributionFile(name, content)]
Fontist::Notice.write(lockfile, output: "NOTICE", ofl_dir: "OFL")
```

## Example CI gate

A ready-to-use GitHub Actions workflow is included at
`examples/compliance/github-actions-gate.yml`. It writes and verifies a
lockfile, exports CycloneDX and SPDX SBOMs, enforces the policy with SARIF and
JUnit reports, generates NOTICE/OFL files and uploads the results as
artifacts. A minimal gate:

```yaml
- run: fontist update
- run: fontist lock write "Acme Script" --output fontist.lock.json
- run: fontist lock verify fontist.lock.json
- run: fontist sbom write --lockfile fontist.lock.json --format cyclonedx-json --output fonts.cdx.json
- run: fontist policy check --lockfile fontist.lock.json --policy policy.yml --report sarif --output fontist-policy.sarif
- run: fontist policy notice --lockfile fontist.lock.json --output NOTICE --ofl-dir OFL
```

`fontist lock verify` (exit `19`) and `fontist policy check` (exit `18`) fail
the job when drift or policy violations are detected.
