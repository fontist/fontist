---
title: Fontist::Formula
---

# Fontist::Formula

The `fontist` gem internally uses the `Fontist::Formula` interface to find a registered formula or fonts supported by any formula. Unless you need to do anything with formulas directly, you shouldn't need to work with this interface.

## Overview

Formulas contain the metadata and installation instructions for fonts. Each formula describes:
- Font names and styles available
- Download sources
- License information
- Extraction and installation steps

## Class Methods

### `.find(font_name)`

Find a registered formula by font name. This interface takes a font name as an argument and looks through each of the registered formulas that offer this font installation.

**Parameters:**

| Param | Type | Description |
|-------|------|-------------|
| `font_name` | String | The name of the font to find a formula for |

**Returns:** `Fontist::Formula` — The formula object for the font

**Example:**

```ruby
formula = Fontist::Formula.find("Calibri")
# => #<Fontist::Formula @name="calibri", ...>

# Access formula properties
puts formula.fonts
puts formula.license
```

---

### `.find_fonts(font_name)`

List font styles supported by a formula. Normally, each font name can be associated with multiple styles or collections (e.g., `regular`, `bold`, `italic`).

**Parameters:**

| Param | Type | Description |
|-------|------|-------------|
| `font_name` | String | The name of the font to find styles for |

**Returns:** `Array<Fontist::Font>` — List of font objects with their styles

**Example:**

```ruby
fonts = Fontist::Formula.find_fonts("Calibri")
fonts.each do |font|
  puts "#{font.name} - #{font.style}"
end
# Calibri - Regular
# Calibri - Bold
# Calibri - Italic
```

---

### `.all`

List all registered font formulas. This might be useful if you want to know the name of the formula or what type of fonts can be installed using that formula.

**Parameters:** None

**Returns:** `Array<Fontist::Formula>` — Model objects representing all registered formulas

**Example:**

```ruby
formulas = Fontist::Formula.all
formulas.each do |formula|
  puts formula.name
  puts formula.fonts.map(&:name)
end
```

## Formula Properties

When you retrieve a formula object, you can access various properties:

| Property | Type | Description |
|----------|------|-------------|
| `name` | String | The formula identifier |
| `fonts` | Array | List of fonts provided by this formula |
| `license` | String | License information |
| `homepage` | String | URL to font homepage |
| `description` | String | Description of the font |

## Formula v6 Metadata

Schema version 6 (`fontist/formulas#364`) adds optional per-style font
metadata on top of v5. A v6 formula remains backward compatible with v5
selection: `formula.v5?` and `formula.v5_compatible?` are true for schema
version 5 and 6, and `formula.v6?` reports schema version 6 specifically.
`formula.effective_schema_version` reports the declared version (4 when a
legacy formula omits `schema_version`).

Each `FontStyle` parses and preserves:

| Attribute | Description |
|-----------|-------------|
| `unicode` | `Fontist::UnicodeCoverage` (`total_codepoints`, `ranges`, optional `blocks` and `scripts`) |
| `opentype_features` | Sorted GSUB/GPOS feature tags (`kern`, `liga`, ...) |
| `color_formats` | Color-font capabilities (`colr_v0`, `colr_v1`, `cpal`, `svg`, `cbdt`, `sbix`) |
| `axes` | `Fontist::VariationAxis` entries (`tag`, `name`, `min`, `default`, `max`) |
| `named_instances` | `Fontist::NamedInstance` entries (`name`, `postscript_name`, `coordinates`) |
| `fs_type` | Raw OS/2 `fsType` bitfield |
| `embedding` | Decoded `fsType` restriction labels |

`style.v6_metadata?` is true when a style carries any of those fields.

### `.metadata`

Returns the public metadata projection (`Fontist::FormulaMetadata`): the
declared `schema_version`, `v5_compatible`, `has_metadata`, and the
metadata-bearing styles in `all_fonts` order (collection styles carry the
collection filename). Only styles with metadata appear, absent fields are
omitted, and keys keep the schema's snake_case names.

```ruby
formula = Fontist::Formula.from_file("Formulas/google/example.yml")
metadata = formula.metadata
metadata.has_metadata       # => true
metadata.styles.first.type  # => "Regular"
metadata.to_hash            # JSON-compatible catalog shape
metadata.to_json
```

`Fontist::Formula.metadata_catalog` returns one `{key:, name:, metadata:}`
entry per formula carrying v6 metadata, sorted by key.

The same metadata is attached to matching styles of the manifest response
(`Fontist::Manifest.from_file(...).to_response`, `fontist manifest locations
--json`) and to `Fontist::FontFinder` results (`fontist find --json`).

### Importer emission

`fontist create-formula --schema-version 6` and the importers that route
through it emit the v6 style metadata extracted from the downloaded font
files (cmap coverage and CSS `unicode-range`s, GSUB/GPOS feature tags, color
tables, fvar axes and named instances, OS/2 `fs_type` and embedding labels).
Lower schema versions keep their existing shape without the v6 fields.

## See Also

- [Fontist::Font](/api/font) — Font installation and lookup
- [Fontist::Manifest](/api/manifest) — Work with multiple fonts
