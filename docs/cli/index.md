# Fontist CLI Reference

Complete command-line interface reference for Fontist.

## Quick Reference

| Command | Description |
|---------|-------------|
| [`fontist install`](/cli/install) | Install fonts |
| [`fontist uninstall`](/cli/uninstall) | Uninstall fonts |
| [`fontist list`](/cli/list) | List font status |
| [`fontist status`](/cli/status) | Show font paths |
| [`fontist update`](/cli/update) | Update formulas |
| [`fontist version`](/cli/version) | Show version info |
| [`fontist lock`](/cli/lock) | Write and verify deterministic font lockfiles |
| [`fontist sbom`](/cli/sbom) | Export CycloneDX 1.7 or SPDX 3.0.1 SBOMs |
| [`fontist policy`](/cli/policy) | Enforce compliance policies and generate notices |

## Subcommands

| Command | Description |
|---------|-------------|
| [`fontist manifest`](/cli/manifest) | Manifest management |
| [`fontist cache`](/cli/cache) | Cache management |
| [`fontist config`](/cli/config) | Configuration |
| [`fontist repo`](/cli/repo) | Custom repositories |
| [`fontist fontconfig`](/cli/fontconfig) | Fontconfig integration |
| [`fontist import`](/cli/import) | Import fonts |
| [`fontist convert`](/cli/convert) | Convert, extract, instance or subset a font file |
| [`fontist css`](/cli/css) | Google Fonts CSS URL or self-hosted CSS with subsets |
| [`fontist mcp`](/cli/mcp) | MCP agent server and one-shot tool client |
| [`fontist index`](/cli/index-cmd) | System font index |
| [`fontist create-formula`](/cli/create-formula) | Create formulas |
| [`fontist foundry`](/cli/foundry) | Build, sign, publish and audit foundry packages |
| [`fontist provenance`](/cli/provenance) | Generate and verify build provenance metadata |
| `fontist archive create/install/list` | Pack or install redistributable font archives |
| `fontist relationships FONT` | Show declared font relationships (substitutes, compatibility) |
| `fontist lock write/verify` | Reproducible lockfile and drift verification |
| `fontist sbom write` | CycloneDX 1.7 / SPDX 3.0.1 JSON or XML export |
| `fontist policy check/notice` | Policy enforcement (SARIF/JUnit) and OFL/NOTICE attribution |

## Global Options

These options work with all commands:

| Option | Description |
|--------|-------------|
| `--preferred-family` | Use preferred family when available |
| `--quiet` `-q` | Suppress output |
| `--verbose` `-v` | Enable verbose output |
| `--no-cache` `-c` | Avoid using cache during download
| `--[no-]interactive` `-i` | Interactive mode (default: true) |
| `--formulas-path PATH` | Path to formulas |

## Environment Variables

| Variable | Description |
|----------|-------------|
| `FONTIST_PATH` | Override Fontist directory (default: `~/.fontist`) |
| `FONTIST_NO_PROGRESS` | Disable progress bars |

## Getting Help

```sh
# Show general help
fontist help

# Show command-specific help
fontist install --help
fontist manifest --help
```

## Exit Codes

Fontist uses standard exit codes for scripting. See the [Exit Codes Reference](/cli/exit-codes) for details.

---

## Installation

```sh
gem install fontist
```

## Prerequisites

- Ruby 2.7 or higher
- Network access for downloading fonts

## Next Steps

- [Getting Started Guide](/guide/) - Learn the basics
- [Using Fontist in CI](/guide/ci) - CI/CD integration
- [Manifest Support](/cli/manifest) - Reproducible installations
