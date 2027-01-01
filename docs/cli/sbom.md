# fontist sbom

Export a CycloneDX 1.7 or SPDX 3.0.1 SBOM for a font selection or lockfile.

## Syntax

```sh
fontist sbom write FONT... [options]
```

FONT arguments may be font family names or formula keys. Use `--lockfile` to
export from an existing lockfile instead.

## Options

| Option | Alias | Type | Description |
|--------|-------|------|-------------|
| `--format FORMAT` | | string | `cyclonedx-json` (default), `cyclonedx-xml`, `spdx-json`, or `spdx-xml` |
| `--output PATH` | | string | Write the SBOM to PATH (default: stdout) |
| `--lockfile PATH` | | string | Read fonts from an existing lockfile |
| `--formula` | `-F` | boolean | Select whole formulas instead of matching font families |
| `--installed` | | boolean | Use installed font files for OS/2 `fsType` and file SHA-256 |

## Examples

```sh
fontist sbom write "Acme Script" --format cyclonedx-json --output fonts.cdx.json
fontist sbom write "Acme Script" --format cyclonedx-xml --output fonts.cdx.xml
fontist sbom write "Acme Script" --format spdx-json --output fonts.spdx.json
fontist sbom write "Acme Script" --format spdx-xml --output fonts.spdx.xml
fontist sbom write --lockfile fontist.lock.json --format cyclonedx-json
```

Output is deterministic: serial numbers, document identifiers and timestamps
derive from the lockfile and pinned formula repository state. Set
`SOURCE_DATE_EPOCH` to pin the timestamp explicitly.

See [Compliance, Lockfiles and SBOMs](/guide/compliance) for the field
mapping and Ruby API.
