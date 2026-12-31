# fontist import

Import fonts from external sources and create Fontist formulas.

::: warning Maintainer Only
These commands are for Fontist formula maintainers only. End users should use [`fontist install`](/cli/install) to install fonts from the official repository.
:::

## Subcommands

| Command | Description |
|---------|-------------|
| [`fontist import google`](#import-google) | Import Google Fonts |
| [`fontist import macos`](#import-macos) | Import macOS supplementary fonts |
| [`fontist import sil`](#import-sil) | Import SIL International fonts |
| [`fontist import lomt`](#import-lomt) | Import The League of Moveable Type fonts |
| [`fontist import fontsquirrel`](#import-fontsquirrel) | Import FontSquirrel fonts |

---

## import google

Import fonts from the Google Fonts repository.

### Syntax

```sh
fontist import google [options]
```

### Options

| Option | Type | Description |
|--------|------|-------------|
| `--source-path` | string | Path to checked-out google/fonts repository |
| `--output-path` | string | Output path for generated formulas (default: ./Formulas/google) |
| `--font-name` | string | Import specific font family by name |
| `--force` | boolean | Overwrite existing formulas |
| `--verbose` | boolean | Enable verbose output |
| `--import-cache` | string | Directory for import cache |

### Examples

```sh
# Import all Google fonts
fontist import google

# Import a specific font
fontist import google --font-name "Roboto"

# Import with custom source
fontist import google --source-path /path/to/google/fonts
```

---

## import macos

Import macOS supplementary fonts from system catalogs.

### Syntax

```sh
fontist import macos [options]
```

### Options

| Option | Type | Description |
|--------|------|-------------|
| `--plist` | string | Path to macOS font catalog XML |
| `--output-path` | string | Output directory for generated formulas |
| `--font-name` | string | Import specific font by name |
| `--force` | boolean | Overwrite existing formulas |
| `--verbose` | boolean | Enable verbose output |
| `--import-cache` | string | Directory for import cache |

### Examples

```sh
# Import from detected macOS catalogs
fontist import macos

# Import from specific catalog
fontist import macos --plist /path/to/com_apple_MobileAsset_Font8.xml

# Import specific font
fontist import macos --font-name "SF Pro"
```

### Finding macOS Catalogs

Run `fontist macos-catalogs` to list available font catalogs on your system.

---

## import sil

Import fonts from SIL International.

### Syntax

```sh
fontist import sil [options]
```

### Options

| Option | Type | Description |
|--------|------|-------------|
| `--output-path` | string | Output directory for generated formulas |
| `--font-name` | string | Import specific font by name |
| `--force` | boolean | Overwrite existing formulas |
| `--verbose` | boolean | Enable verbose output |
| `--import-cache` | string | Directory for import cache |

### Examples

```sh
# Import all SIL fonts
fontist import sil

# Import specific font
fontist import sil --font-name "Gentium Plus"
```

---

## import lomt

Import fonts from The League of Moveable Type (all SIL OFL 1.1).

### Syntax

```sh
fontist import lomt [options]
```

### Options

| Option | Type | Description |
|--------|------|-------------|
| `--output-path` | string | Output directory for generated formulas (default: formulas/lomt) |
| `--font-name` | string | Import fonts whose slug matches (optional) |
| `--force` | boolean | Overwrite existing formulas |
| `--verbose` | boolean | Enable verbose output |
| `--import-cache` | string | Directory for import cache |
| `--schema-version` | numeric | Formula schema version (default: 5) |

### Examples

```sh
fontist import lomt --output-path Formulas/lomt
fontist import lomt --font-name "league"
```

---

## import fontsquirrel

Import fonts from FontSquirrel.

FontSquirrel's API provides no license metadata and its pages are behind a
bot challenge, so the importer downloads each selected archive and imports it
only when an embedded license file is recognized as an open license (OFL,
Apache-2.0, MIT, BSD, GPL/LGPL, CC, Unlicense). Archives without a recognized
open license are skipped unless `--license any` is passed.

### Syntax

```sh
fontist import fontsquirrel [options]
```

### Options

| Option | Type | Description |
|--------|------|-------------|
| `--output-path` | string | Output directory for generated formulas (default: formulas/fontsquirrel) |
| `--font-name` | string | Import fonts whose name matches (optional) |
| `--classification` | string | Only import this classification (e.g. "Sans Serif") |
| `--license` | string | `open` (default) or `any` |
| `--force` | boolean | Overwrite existing formulas |
| `--verbose` | boolean | Enable verbose output |
| `--import-cache` | string | Directory for import cache |
| `--schema-version` | numeric | Formula schema version (default: 5) |

### Examples

```sh
fontist import fontsquirrel --classification "Sans Serif" --output-path Formulas/fontsquirrel
fontist import fontsquirrel --font-name "Alegreya"
```

---

## Use Cases

The import commands are useful for:

- **Formula maintainers**: Creating formulas for new fonts
- **Private fonts**: Creating formulas for internal fonts
- **Bulk imports**: Converting large font collections to Fontist formulas

## Requirements

These commands require additional setup:
- `google`: Access to the google/fonts repository
- `macos`: macOS system or font catalog files
- `sil`: Network access to SIL font servers
- `lomt`: Network access to theleagueofmoveabletype.com and GitHub
- `fontsquirrel`: Network access to fontsquirrel.com (downloads archives)
