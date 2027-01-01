# fontist css

Print a Google Fonts CSS2 URL for a family, or build a self-hosted CSS bundle from fonts already installed by Fontist.

## Syntax

```sh
fontist css FAMILY [--styles LIST] [--display MODE] [--format url|link]
fontist css FAMILY --local --output-dir DIR [options]
```

## Options

| Option | Applies to | Description |
|--------|------------|-------------|
| `--styles LIST` | both | Comma-separated weights, with `i` for italic (e.g. `300,300i,600,600i`). |
| `--display MODE` | Google URL | `font-display`: `auto`, `block`, `swap` (default), `fallback`, `optional`. |
| `--format url\|link` | Google URL | Print the raw CSS2 URL (default) or an HTML `<link>` tag. |
| `--local` | local | Copy or convert installed fonts into `--output-dir` and write `fonts.css`. |
| `--output-dir DIR` | local | Output directory (required with `--local`). |
| `--url-prefix PREFIX` | local | URL prefix used for font files in `fonts.css` (default: relative URLs). |
| `--font-format FORMAT[,FORMAT...]` | local | Target format(s): `woff2`, `woff`, `ttf`, `otf`. Installed files in a requested format are copied; otherwise Fontisan converts the installed file. Multiple formats produce a fallback list in `src`, ordered `woff2`, `woff`, `ttf`, `otf`. |
| `--unicode-ranges` | local | Split each face into standard Unicode block subsets and add a `unicode-range` descriptor to each `@font-face`. |
| `--unicode-range LIST` | local | Explicit ranges for one subset block; repeatable (e.g. `--unicode-range "U+0000-00FF" --unicode-range "U+0100-024F"`). Takes precedence over `--unicode-ranges`. |

## Google Fonts URL mode

No network access or font installation happens. The family must be a Google Fonts family in the formula repository and the requested styles must be listed by its formula.

```sh
fontist css "Space Mono" --styles 400,700
# https://fonts.googleapis.com/css2?family=Space+Mono:wght@400;700&display=swap

fontist css "Source Sans 3" --styles 300,600i --display block --format link
```

## Self-hosted export mode

With `--local`, Fontist writes the font assets and `fonts.css` into `--output-dir` and prints only the path of `fonts.css`. No downloads or installs happen; the family must already be installed.

```sh
fontist install "Roboto"
fontist css "Roboto" --local --output-dir public/fonts --url-prefix /fonts --font-format woff2
```

Asset names are deterministic: `<installed-stem>.<ext>` for full fonts and `<installed-stem>-<block>.<ext>` for unicode-range subsets.

### Variable-font descriptors

When the installed font file carries `fvar` axes, the generated `@font-face` describes the axis ranges instead of a single static style:

| Axis | CSS descriptor |
|------|----------------|
| `wght` | `font-weight: <min> <max>;` (or a single value when min equals max) |
| `wdth` | `font-stretch: <min>% <max>%;` |
| `slnt` | `font-style: oblique <min>deg <max>deg;` |

Static fonts keep the formula-declared weight and italic flag. For example, a variable font with weight 100-900, width 75-100 and slant -10-0 produces:

```css
@font-face {
  font-family: "Variable Axes";
  src: url("VariableAxes.woff2") format("woff2");
  font-weight: 100 900;
  font-stretch: 75% 100%;
  font-style: oblique -10deg 0deg;
}
```

### Unicode-range subsetting

`--unicode-ranges` splits every face into standard Unicode block subsets (latin, latin-ext, greek, cyrillic, punctuation, arrows, math-operators, CJK blocks, emoji, and so on; codepoints outside the listed blocks go into an `other` subset). Each subset is produced with Fontisan's `web` subset profile and gets its own `@font-face` rule with a `unicode-range` descriptor listing the block's codepoints that the font maps. The blocks partition the font's codepoints: every codepoint is served by exactly one subset rule. Fontisan's subset may retain extra cmap entries for layout closure; the descriptor does not expose them, so a browser only selects the subset for its block's codepoints.

```css
@font-face {
  font-family: "Space Mono";
  src: url("<installed-stem>-latin.woff2") format("woff2");
  font-weight: 400;
  font-style: normal;
  unicode-range: U+0020-007E, U+00A0-00FF;
}
```

`--unicode-range` supplies explicit blocks instead of the built-in list; each option value is one subset. Empty selections (ranges the font does not cover) are skipped, and a request that matches no characters of the font fails.

Subsets are converted to each requested `--font-format` (for example WOFF2) after subsetting, so `--unicode-ranges --font-format woff2` yields per-block WOFF2 assets.

### Deterministic output

Repeated exports of the same installed fonts produce byte-identical assets and `fonts.css`:

- faces, subset blocks, formats and CSS properties are emitted in a fixed order;
- font conversions to WOFF2 use a fixed `head.modified` timestamp instead of the wall clock;
- subsetting keeps the source font's timestamps and emits glyphs in a fixed order;
- no timestamps or machine-specific paths are written into the CSS.

## Examples

```sh
# Installed static family as WOFF2 with fallback list of formats
fontist css "Space Mono" --local --output-dir dist/fonts --font-format woff2,woff

# Split into standard unicode-range blocks, WOFF2 only
fontist css "Roboto" --local --output-dir dist/fonts --unicode-ranges --font-format woff2

# Explicit subset ranges (repeatable)
fontist css "Lato" --local --output-dir dist/fonts \
  --unicode-range "U+0000-00FF" --unicode-range "U+0100-024F"

# Only the bold italic face
fontist css "Space Mono" --local --output-dir dist/fonts --styles 700i
```

## Errors

- Unknown family: exit status 2.
- Family not installed: exit status 3 (`fontist install 'FAMILY'`).
- Invalid style, display, format, unicode range or empty subset selection: exit status 1, message on stderr; stdout stays empty.

## Related Commands

- [fontist install](/cli/install) - Install fonts (`--format`, `--subset-*`, `--instance`)
- [fontist convert](/cli/convert) - Convert, subset or instance a font file
- [fontist mcp](/cli/mcp) - Agent API for font search, install, validation and subsetting
