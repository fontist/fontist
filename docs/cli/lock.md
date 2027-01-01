# fontist lock

Write and verify deterministic lockfiles for resolved fonts.

## Syntax

```sh
fontist lock write FONT... [options]
fontist lock verify LOCKFILE [options]
```

FONT arguments may be font family names or formula keys. A formula key selects
every font in that formula; a family name selects the matching family's fonts
and styles.

## `write` options

| Option | Alias | Type | Description |
|--------|-------|------|-------------|
| `--output PATH` | | string | Lockfile path (default: `fontist.lock.json`; `.yml`/`.yaml` writes YAML) |
| `--formula` | `-F` | boolean | Select whole formulas instead of matching font families |
| `--installed` | | boolean | Use installed font files for OS/2 `fsType`, embedding labels and file SHA-256; with no FONT, select all formulas owning installed fonts |
| `--format json\|yaml` | | string | Force the lockfile format |

## `verify` options

| Option | Type | Description |
|--------|------|-------------|
| `--installed` | boolean | Also verify installed files' OS/2 `fsType` and SHA-256 against the lockfile |
| `--ignore-repo-commit` | boolean | Do not compare the pinned formula repository commit |

## Examples

```sh
fontist lock write "Acme Script" --output fontist.lock.json
fontist lock write acme_serif --output fontist.lock.json
fontist lock write "Installed Sample" --installed --output fontist.lock.json
fontist lock verify fontist.lock.json
fontist lock verify fontist.lock.json --installed
fontist lock verify fontist.lock.json --ignore-repo-commit
```

## Exit codes

| Code | Meaning |
|------|---------|
| `0` | Lockfile written or verified successfully |
| `19` | Lockfile verification found mismatches (`STATUS_LOCKFILE_MISMATCH`) |
| `1` | Invalid or unreadable lockfile, or invalid arguments |
| `2` | Requested font/formula not found |

See [Compliance, Lockfiles and SBOMs](/guide/compliance) for the lockfile
fields and verification behavior.
