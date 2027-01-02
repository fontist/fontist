---
title: Fontist::ScopedFonts
---

# Fontist::ScopedFonts and font discovery

The discovery, scoped-view, resolution and fallback policy surfaces added for
fontist/fontist#706 (the DesignCraft split). Fontist owns filesystem
discovery, the catalog/index, scoped views, resolution and fallback policy;
fontisan-rs owns pure per-face facts (names, kinds, metrics, vertical
metrics, features, shaping). The same operations exist on every product-kernel
tier (Ruby reference, native magnus extension, FFI cdylib) and are pinned by
the conformance goldens (`spec/fixtures/conformance/goldens.json`).

Everything here is deterministic: a `ScopedFonts` view holds only the rows it
was given (`own` document-local faces over `faces`, the shared catalog) plus
caller-supplied character coverage — no process-global state. A caller such as
Arrolio can therefore select fonts for any environment without touching globals.

## Policy semantics

- `canonical_family(family)` resolves localized and legacy family names:
  exact typographic name, then WWS family name, then aliases; document-local
  names take precedence over shared fonts.
- `has_family?(family)` and `has_style?(family, style)` report availability
  as named or under an alternate name (`$ID/` prefix, format suffix such as
  `Minion Pro (OTF)`, surrounding spaces).
- `face(family, style)` returns a `FaceResolution`: the chosen face plus
  `requested_family`, `requested_style`, `original_missing`, `substituted`,
  `fallback`, `exact_family` and `exact_style`. It resolves aliases, WWS
  names, nearest weight/slant of the family, variable axis styles
  (`Regular {wght:650}`) and InDesign optical-size styles, then substitutes
  (metric-compatible / script candidates) and finally the fallback family
  (`Source Sans 3`), the first catalog face, or a last-resort face. Every
  substitution is flagged: **no silent substitution**.
- `exact_face(family, style)` returns a face only when the family and style
  are the ones asked for (never another style or family).
- `substitute_family(family)` returns a `SubstituteFamily` (`family`,
  `original`, `original_missing`). **A substitute is still missing original**:
  `has_family?` stays false for the requested name.
- `traits_of(family, style)` returns `[weight, italic]`;
  `linked_style(family, current, bold:, italic:)` resolves style linking
  (Bold from Italic is Bold Italic; width words are kept).
- `axes(family, style)` returns `FaceAxis` records (`tag`, `name`, `min`,
  `default`, `max`).
- `replacement_face(family, style, characters, coverage:)` scores replacement
  candidates by character coverage (Arabic, CJK and Latin candidate lists).
- `fallback_for(char, exclude:, language:, prefer_sans:, coverage:)` follows
  the CJK / Korean-sans / Malayalam chains, then the loaded fallback order
  (fallback family first, catalog order, document's fonts last).
- `postscript_face(name)` resolves a PostScript name to `[family, style]`.
- `families`, `family_infos` (group + native name), `styles`.
- `generic_family(generic, os:, service:, sans_service:)` resolves
  `sans-serif`, `serif`, `monospace` or `system-ui` through service names,
  the platform's list and the other platforms' lists.
- `metric_family_candidates(family)` lists metric-compatible candidates.

## Ruby API

```ruby
scope = Fontist::ScopedFonts.new(own: document_faces, faces: catalog_faces)

scope.canonical_family("Calibri")        # => "Carlito" (when aliased) or nil
scope.has_family?("Calibri")             # => false for a substitute
scope.substitute_family("Calibri")       # => SubstituteFamily(family: "Carlito", ...)
resolution = scope.face("Inter", "SemiBold")
resolution.face                          # => located row (Hash)
resolution.exact_style                   # => false (nearest weight)
scope.exact_face("Inter", "SemiBold")    # => nil
scope.fallback_for("あ", coverage: [[path, nil, [[0x3040, 0x30FF]]]])
```

`Fontist::ScopedFonts.installed(own: [])` builds a view over the installed
indexes in Fontist's precedence order (fontist-managed, user, system).
`Fontist::ScopedFonts.font_dirs(env)` returns the platform font folders and
office folders for an explicit env Hash (`os`, `root`, `home`,
`xdg_data_home`, `xdg_data_dirs`, `xdg_config_home`, `fontconfig_file`,
`fontconfig_path`, `flatpak`, `windir`, `local_app_data`) — the same tables as
`Fontist::Discovery`, and never reading the process environment.

The kernel tier modules (`Fontist::Engine.tier_module`, `Fontist::RubyTier`,
`Fontist::Native`, `Fontist::Ffi`) expose the same operations with keyword
arguments (`own:`, `faces:`, `coverage:`, ...) so callers can select a tier
directly.

Platform font enumeration (CoreText on macOS, DirectWrite/GDI/registry on
Windows) and file-stamp based incremental reload are covered in
[Fontist::Discovery and Fontist::SystemFont](/api/discovery).

## Index format v5 traits

The persisted font index (`SystemIndexFontCollection`) moved from format
version 4 to **5**: entries now carry the optional face traits consumed by
the scoped policy — `wws_family_name`, `wws_subfamily_name`,
`family_aliases`, `style_aliases`, `postscript_name`, `kind`, `font_class`,
`group`, `native_name`, `weight`, `italic` and `axis_facts`. A persisted v4
index is rebuilt once on first use (`Font index format changed (v4 -> v5);
rebuilding once.`). All fields are optional and omitted when unset, so an
older index still parses.

The Ruby index build fills what the scan rows carry today (PostScript name,
name-derived style weight/italic and kind); the remaining traits are
persisted when supplied (for example by the Rust `face_facts` bridge or a
future fontisan scan-row face-fact API, see fontist/fontisan-rs#81).

## Conformance

The scoped policy, discovery tables, generic families and metric candidates
are covered by conformance goldens generated from `Fontist::RubyTier`
(`script/generate_conformance_goldens.rb`): `scoped_*`, `generic_family`,
`metric_family_candidates` and `font_dirs` sections of
`spec/fixtures/conformance/goldens.json`, checked on every available tier by
`spec/fontist/conformance_goldens_spec.rb`. The Rust kernel carries the same
policy cases in its unit tests.
