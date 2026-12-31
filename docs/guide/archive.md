---
title: Font Archives
---

# Font Archives

A Fontist archive is a zip file containing a set of fonts plus a manifest
(formula keys, license URLs, file sizes and SHA-256 checksums). It lets you
ship fonts to machines or CI jobs that cannot reach the original font hosts
(for example behind a firewall or in a reproducible build).

## Creating an archive

```sh
fontist archive create ogc-fonts.zip "Roboto" "Courier Prime" "STIX Two Math"
```

`fontist archive create OUTPUT FONT...` resolves the fonts like `install`
does, downloads their font files into a temporary staging directory and packs
them into `OUTPUT`:

```
ogc-fonts.zip
├── manifest.yml
└── fonts/
    ├── google/roboto/Roboto-Regular.ttf
    └── courier_prime/CourierPrime-Regular.ttf
```

Options:

| Option | Description |
|--------|-------------|
| `--formula` / `-F` | Pack whole formulas instead of matching font families |
| `--format FORMAT` | Pack fonts converted to this format (via Fontisan) |
| `--fallback-to-original` | Keep the original format when conversion fails |
| `--accept-all-licenses` / `-a` | Accept license agreements for restricted fonts |
| `--no-progress` / `-p` | Hide download progress |

Creating an archive does not install the fonts on the machine that packs
them. The manifest records each formula's `license_url`; review the licenses
before redistributing an archive.

## Inspecting an archive

```sh
fontist archive list ogc-fonts.zip
```

## Installing from an archive

```sh
fontist archive install ogc-fonts.zip
```

`fontist archive install ARCHIVE` verifies every file's SHA-256 against the
manifest, copies the files into the fontist fonts directory
(`~/.fontist/fonts/{formula-key}/`), and rebuilds the font index. After that,
`fontist install FONT` and `fontist status FONT` find the fonts locally
without downloading anything from the original URLs; archive files keep their
formula+format suffix so they stay inside the archive namespace.

## Ruby API

```ruby
Fontist::Archive.create("ogc-fonts.zip", "Roboto", no_progress: true)
Fontist::Archive.install("ogc-fonts.zip") # => installed file paths
Fontist::Archive::Manifest.read("ogc-fonts.zip")
```
