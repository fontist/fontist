# fontist manifest

Manage font manifests for reproducible font installations.

## Subcommands

| Command | Description |
|---------|-------------|
| [`fontist manifest install`](#manifest-install) | Install fonts from a manifest file |
| [`fontist manifest locations`](#manifest-locations) | Get locations of fonts from a manifest |

---

## manifest install

Install fonts defined in a YAML manifest file.

### Syntax

```sh
fontist manifest install MANIFEST [options]
```

### Arguments

| Name | Required | Description |
|------|----------|-------------|
| `MANIFEST` | Yes | Path to YAML manifest file |

### Options

| Option | Alias | Type | Description |
|--------|-------|------|-------------|
| `--accept-all-licenses` | `-a` | boolean | Accept all license agreements |
| `--hide-licenses` | `-h` | boolean | Hide license texts |
| `--location` | `-l` | string | Install location: fontist, user, or system |

### Examples

```sh
# Install fonts from manifest
fontist manifest install fonts.yml

# Accept licenses automatically (for CI)
fontist manifest install fonts.yml --accept-all-licenses --hide-licenses

# Install to user directory
fontist manifest install fonts.yml --location user
```

---

## manifest locations

Get the file system locations of fonts defined in a manifest.

### Syntax

```sh
fontist manifest locations MANIFEST [options]
```

### Arguments

| Name | Required | Description |
|------|----------|-------------|
| `MANIFEST` | Yes | Path to YAML manifest file |

### Options

| Option | Alias | Type | Description |
|--------|-------|------|-------------|
| `--show-timing` | `-t` | boolean | Show timing information for manifest resolution |
| `--json` | | boolean | Output the resolved locations as JSON |

Resolved styles include the matching formula's v5 font metadata
(`variable_font`, `variable_axes`) and v6 font metadata (`unicode`,
`opentype_features`, `color_formats`, `axes`, `named_instances`, `fs_type`,
`embedding`) when the formula declares it; formulas without metadata keep the
plain `full_name`/`weight`/`paths` shape.

When duplicate installed faces share a family, style and weight, the face
declared by the selected formula (its `font` or `source_font` filename, or
its `post_script_name`) is preferred and the skipped duplicate paths are
reported as a warning. Without a matching formula the first located entry
keeps its place.

### Examples

```sh
# Get font paths from manifest
fontist manifest locations fonts.yml

# JSON output (includes v6 metadata on styles whose formula declares it)
fontist manifest locations fonts.yml --json

# Show timing information
fontist manifest locations fonts.yml --show-timing
```

---

## Manifest File Format

A manifest is a YAML file listing required fonts:

```yaml
# Simple font list
Roboto:
Source Sans Pro:
Fira Code:
```

```yaml
# With specific styles
Roboto:
  - Regular
  - Bold
  - Italic
```

## Use Cases

- **CI/CD**: Define project fonts in a manifest file for reproducible builds
- **Team projects**: Share font requirements across team members
- **Documentation**: Self-documenting font requirements
