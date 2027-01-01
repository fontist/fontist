# fontist policy

Check fonts against a compliance policy and generate attribution notices.

## Syntax

```sh
fontist policy check FONT... [options]
fontist policy notice FONT... [options]
```

FONT arguments may be font family names or formula keys.

## `check` options

| Option | Alias | Type | Description |
|--------|-------|------|-------------|
| `--policy PATH` | | string | Policy YAML/JSON file (default: `FONTIST_POLICY` environment variable) |
| `--lockfile PATH` | | string | Check an existing lockfile instead of resolving fonts |
| `--report FORMAT` | | string | `text` (default), `sarif`, or `junit` |
| `--output PATH` | | string | Write the report to PATH (default: stdout) |
| `--formula` | `-F` | boolean | Select whole formulas instead of matching font families |
| `--installed` | | boolean | Use installed font files for OS/2 `fsType`; with no FONT, evaluate all installed formulas |

## `notice` options

| Option | Alias | Type | Description |
|--------|-------|------|-------------|
| `--lockfile PATH` | | string | Read fonts from an existing lockfile |
| `--output PATH` | | string | Write the NOTICE file to PATH |
| `--ofl PATH` | | string | Write a combined OFL attribution file to PATH |
| `--ofl-dir DIR` | | string | Write per-formula `OFL-<formula-key>.txt` files into DIR |
| `--formula` | `-F` | boolean | Select whole formulas instead of matching font families |
| `--installed` | | boolean | Use installed font files for OS/2 `fsType` |

Without `--output`/`--ofl`/`--ofl-dir`, `notice` prints NOTICE to stdout.

## Examples

```sh
fontist policy check "Acme Script" --policy policy.yml
fontist policy check --lockfile fontist.lock.json --policy policy.yml
fontist policy check "Acme Script" --policy policy.yml --report sarif --output policy.sarif
fontist policy check "Acme Script" --policy policy.yml --report junit --output policy.xml
fontist policy check --installed --policy policy.yml

FONTIST_POLICY=policy.yml fontist policy check "Acme Script"

fontist policy notice "Acme Script" --output NOTICE --ofl OFL.txt --ofl-dir OFL
fontist policy notice --lockfile fontist.lock.json --output NOTICE
```

## Exit codes

| Code | Meaning |
|------|---------|
| `0` | Policy passed or notice generated |
| `18` | Policy denied one or more fonts (`STATUS_POLICY_VIOLATION`) |
| `1` | Invalid policy, invalid lockfile, or missing `--policy` |
| `2` | Requested font/formula not found |

`fontist install --policy PATH` (or `FONTIST_POLICY=PATH`) enforces a policy
before license confirmation; a denied install exits `18`, while an allowed
policy authorizes the license acceptance non-interactively.

See [Compliance, Lockfiles and SBOMs](/guide/compliance) for the policy
schema, rule matching semantics, report formats and attribution files.
