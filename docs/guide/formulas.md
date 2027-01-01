---
title: Formulas
---

# Formulas

Formulas are YAML files that describe how to download and install fonts. Fontist uses formulas to locate fonts from various sources and install them consistently across platforms.

## How Formulas Work

When you run `fontist install "Fira Code"`, Fontist:

1. Searches the formula repository for a formula matching "Fira Code"
2. Reads the formula to find the download URL and extraction instructions
3. Downloads the font archive
4. Extracts and installs the font files to your Fontist directory

The formula contains all the metadata needed: download URLs, checksums, file patterns, font names, and styles.

## Formula Repository

### Official Repository

The main formula repository is [fontist/formulas](https://github.com/fontist/formulas) on GitHub. It includes formulas for:

- Google Fonts (Roboto, Open Sans, etc.)
- SIL Fonts
- macOS system fonts
- Windows fonts (including Windows Features on Demand)
- Many other open source fonts

### Local Storage

Fontist clones the formulas repository to your local machine:

```
~/.fontist/
└── versions/
    └── v4/
        └── formulas/           # Git clone of fontist/formulas
            └── Formulas/       # YAML formula files
                ├── roboto.yml
                ├── open-sans.yml
                ├── private/    # Custom formula repos
                │   └── my-org/
                │       └── custom-font.yml
                └── ...
```

### Automatic Management

Fontist manages the formulas repository automatically:

- **Lazy initialization**: The repository is cloned on first use
- **Automatic updates**: Run `fontist update` to fetch the latest formulas
- **Shallow clone**: Only the latest commit is downloaded (depth=1) for efficiency

```sh
# Update to latest formulas
fontist update

# This pulls the latest changes and rebuilds the index
```

### Formula Index

For fast lookups, Fontist builds an index mapping font names to formula files:

```
~/.fontist/versions/v4/
├── formula_index.default_family.yml    # Font name → formula path
├── formula_index.preferred_family.yml  # Alternative naming
└── filename_index.yml                  # Filename → formula path
```

The index is rebuilt automatically when formulas are updated.

## Viewing Available Formulas

To see all available fonts:

```sh
fontist list
```

Search for a specific font:

```sh
fontist list "Roboto"
```

The list shows both installed fonts and fonts available in formulas.

## Formula Structure

A formula is a YAML file with this structure:

```yaml
name: Roboto
description: Roboto is a neo-grotesque sans-serif typeface family
homepage: https://fonts.google.com/specimen/Roboto
resources:
  Roboto.zip:
    urls:
    - https://github.com/googlefonts/Roboto/releases/download/v3.009/Roboto.zip
    sha256: abc123...
fonts:
- name: Roboto
  styles:
  - family_name: Roboto
    type: Regular
    full_name: Roboto Regular
    post_script_name: Roboto-Regular
    filename: Roboto-Regular.ttf
```

## Creating Custom Formulas

If a font isn't in the main repository, you can create a custom formula:

```sh
fontist create-formula https://example.com/fonts/myfont.zip
```

This command:

1. Downloads the font archive
2. Analyzes the font files
3. Generates a formula YAML file

You can specify options:

```sh
fontist create-formula https://example.com/fonts/myfont.zip \
  --name "My Font" \
  --subdir "fonts/otf" \
  --file-pattern "*.otf"
```

### Custom Formula Use Cases

- **Private fonts**: Create formulas for proprietary fonts your organization uses
- **New fonts**: Add support for fonts not yet in the main repository
- **Contributing**: Prepare formulas for submission to the Fontist project

## Font Relationships

A font can declare relationships to other families under `relationships`:

```yaml
fonts:
- name: D050000L
  relationships:
    substitutes_for:
    - ITC Zapf Dingbats
    - Zapf Dingbats
    compatible_with:
    - Some Metric Compatible Family
    style_of: Some Original Family
```

`substitutes_for` lists families the font can stand in for; `compatible_with`
lists metric-compatible families; `style_of` names the family it is a stylistic
alternative of. Fontist uses them for `fontist relationships` and for the
substitution aliases written by `fontist fontconfig update`.

## Private Formula Repositories

Organizations can maintain private formula repositories for internal or licensed fonts.

### Adding a Private Repository

```sh
# Add a private formula repository
fontist repo add my-company https://github.com/mycompany/fontist-formulas

# List configured repositories
fontist repo list

# Update a specific repository
fontist repo update my-company

# Remove a repository
fontist repo remove my-company
```

### Private Repository Structure

Private repos are stored alongside the main formulas:

```
~/.fontist/versions/v4/formulas/Formulas/private/
├── my-company/
│   ├── corporate-font.yml
│   └── licensed-font.yml
└── another-org/
    └── special-font.yml
```

### When to Use Private Repositories

- **Licensed fonts**: Fonts your organization has licensed for internal use
- **Custom fonts**: Proprietary typefaces developed in-house
- **Preliminary formulas**: Testing formulas before contributing to the main repo

See the [repo command reference](/cli/repo) for complete command documentation.

---

## Advanced Formula Features

### Overriding Font Metadata

Some fonts (especially older ones) contain inconsistent or imperfect metadata. For example, some fonts apply different OTF `Family` values for different font styles, which prevents all styles from being registered under the same family.

The `override:` key allows you to correct metadata without modifying the font files:

```yaml
fonts:
- name: Frutiger 45 Light
  styles:
  - family_name: Frutiger 45 Light
    type: Regular
    full_name: Frutiger-Light
    post_script_name: Frutiger-Light
    override:
      preferred_family_name: Frutiger
```

This override:
- Does not modify the actual font file
- Only affects Fontist's internal indexing
- Allows all Frutiger fonts to be installed together:

```sh
fontist install "Frutiger" --preferred-family
```

### HTTP Authentication

Private formula repositories may require authentication. Configure this when setting up the repository:

```sh
# GitLab example with private token
fontist repo setup company-fonts \
  "https://user:${PRIVATE_TOKEN}@gitlab.com/company/font-formulas.git"
```

### Authorization Headers

For private archives (e.g., GitHub releases), add authorization headers to the formula:

```yaml
resources:
  fonts.zip:
    urls:
    - url: https://github.com/company/fonts/releases/assets/12345
      headers:
        Accept: application/octet-stream
        Authorization: token ghp_your_token_here
```

::: warning Token Scopes
GitHub tokens need at least the `repo` scope for access to release assets. Generate tokens at [GitHub Settings > Tokens](https://github.com/settings/tokens).
:::

### Name Prefix Option

When creating formulas for compatibility or replacement fonts, use `--name-prefix` to distinguish them:

```sh
# Create formula for Wine compatibility fonts
fontist create-formula https://dl.winehq.org/wine/source/10.x/wine-10.18.tar.xz \
  --subdir fonts \
  --file-pattern '*.ttf' \
  --name-prefix 'Wine '
```

This generates a formula where all fonts have names prefixed with "Wine ", making it clear these are Wine compatibility fonts rather than the original Microsoft fonts.

### Windows Features on Demand (FOD) Formulas

Windows FOD formulas use `source: windows_fod` to install fonts via PowerShell's `Add-WindowsCapability`. These formulas don't have download URLs — instead, they specify a Windows capability name:

```yaml
schema_version: 5
name: Japanese Supplemental Fonts
platforms:
  - windows
resources:
  japanese_supplemental_fonts:
    source: windows_fod
    capability_name: "Language.Fonts.Jpan~~~und-JPAN~0.0.1.0"
fonts:
  - name: Meiryo
    styles:
      - family_name: Meiryo
        type: Regular
        font: Meiryo.ttc
import_source:
  type: windows
  capability_name: "Language.Fonts.Jpan~~~und-JPAN~0.0.1.0"
  min_windows_version: "10.0"
```

Key fields for Windows FOD formulas:

| Field | Description |
|-------|-------------|
| `resources.*.source` | Must be `windows_fod` |
| `resources.*.capability_name` | The Windows FOD capability identifier (e.g., `Language.Fonts.Jpan~~~und-JPAN~0.0.1.0`) |
| `import_source.type` | Must be `windows` |
| `import_source.min_windows_version` | Minimum Windows version required (default: `10.0`) |

These formulas are restricted to the `windows` platform. Attempting to install them on macOS or Linux raises a `PlatformMismatchError`.

## Font Restrictions

A formula can mark a font version as restricted with `restrictions`:

```yaml
schema_version: 5
name: Trial Font
restrictions:
  - trial
fonts:
  - name: Trial Font
    styles:
      - family_name: Trial Font
        type: Regular
        font: TrialFont.ttf
        embedding:
          - restricted-license
```

Formula-level `restrictions` takes labels such as `trial`,
`no-commercial-use`, `restricted-license`, `preview-print`, `editable`,
`no-subsetting` or `bitmap-only`. When several formulas provide a font,
Fontist prefers the newest unrestricted formula: a restricted one is only
picked when named with `--version`, allowed with `--allow-restricted`, or
when no unrestricted formula exists.

Style-level `embedding` records the OS/2 `fsType` embedding restrictions
(derived from the font file when `create-formula` or an import builds the
formula). `fontist list FONT --details` shows formula restrictions and
style embedding.

## Font Metadata (Schema v6)

Formula schema version 6 adds optional, machine-readable per-style font
metadata (see `schema/formula-v6.schema.json` in
[fontist/formulas](https://github.com/fontist/formulas)):

```yaml
schema_version: 6
fonts:
- name: Example
  styles:
  - family_name: Example
    type: Regular
    font: Example-Regular.ttf
    formats: [ttf]
    unicode:
      total_codepoints: 191
      ranges: [U+0020-007E, U+00A0-00FF]
    opentype_features: [calt, kern, liga]
    color_formats: [colr_v1, cpal]
    axes:
    - { tag: wght, name: Weight, min: 100, default: 400, max: 900 }
    named_instances:
    - { name: Regular, postscript_name: Example-Regular, coordinates: { wght: 400 } }
    fs_type: 8
    embedding: [editable]
```

v6 is backward compatible with v5 selection: `v5?` is true for both schema
versions 5 and 6, and all fields are optional, so v4 and v5 formulas keep
working unchanged. `Fontist::Formula#metadata` exposes the catalog
projection, `fontist manifest locations --json` includes the metadata on
resolved styles, and `fontist find --json` includes it on matched fonts.
`fontist create-formula --schema-version 6` emits the metadata extracted from
the font files.

## Related

- [How Fontist Works](/guide/how-it-works) - Internal architecture and indexes
- [create-formula CLI reference](/cli/create-formula) - Command options and examples
- [repo CLI reference](/cli/repo) - Managing formula repositories
- [update CLI reference](/cli/update) - Updating formulas
