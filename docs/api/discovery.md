---
title: Fontist::Discovery and Fontist::SystemFont
---

# Platform font listing and incremental reload

Fontist discovers installed fonts by scanning folders by default. On macOS and
Windows the platform's font service can be enumerated as an **opt-in**
additional source, and long-lived processes can observe newly installed or
removed fonts through a file-stamp based **incremental reload** instead of
restarting or rebuilding every index from scratch (fontist/fontist#711).

The Rust mirror lives in fontist-rs 0.1.6 (`platform`, `catalog`, `coverage`)
and is served through the product-kernel tiers: the `:native` magnus extension
and the `:ffi` C ABI cdylib answer on the same JSON operations (ops 32
`platform_listing` and 33 `catalog_refresh`). The pure-Ruby reference tier
implements catalog scanning and reload identically and reports platform
listing as unavailable.

## Platform font enumeration (opt-in)

Folder discovery stays the default and cross-platform. Platform listing is
enabled per process or per call:

```ruby
Fontist.platform_fonts = true       # opt in for this process (default off)
# or: FONTIST_PLATFORM_FONTS=1

Fontist::Discovery.platform_available? # => true when the tier has a source
Fontist::Discovery.platform_fonts      # => located rows (Hash per face)
Fontist::Discovery.platform_files      # => sorted unique file paths
Fontist::Discovery.platform_listing    # => PlatformListing(available:, fonts:, files:)
```

| platform | feature | source |
| --- | --- | --- |
| macOS | `platform-macos` | CoreText available font collection descriptors (`CTFontCollectionCreateFromAvailableFonts` + `CTFontCollectionCreateMatchingFontDescriptors`: URL, family, style, PostScript/display names) and `CTFontManagerCopyAvailableFontURLs` for URL-only entries |
| Windows | `platform-windows` | DirectWrite system font collection (family, face, PostScript name, weight, slant, file and collection face index), GDI-loaded fonts through `IDWriteGdiInterop::CreateFontFaceFromHdc`, and the machine/per-user font registry keys (`HKLM`/`HKCU\Software\Microsoft\Windows NT\CurrentVersion\Fonts`) as a file fallback |

Both bindings are pure Rust (`objc2-core-text`/`objc2-core-foundation` and
`windows`/`windows-registry`); no C build scripts are added and non-host
targets pull in neither dependency. The released macOS and Windows platform
gems build their native and FFI tiers with the host feature enabled. The Ruby
reference tier — and every worker Ractor, which always runs the Ruby tier —
reports `available: false` with empty lists, like fontist-rs without the
platform feature.

When `Fontist.platform_fonts = true`, `Fontist::SystemFont.load_system_font_paths`
(and therefore the system index) appends the platform-listed files after the
folder-scanned paths, deduplicated by canonical path and sorted. A file the
folder scan already found is not added twice; a platform-listed path that is
not a regular file is skipped. Platform rows and files are
deterministically sorted and deduplicated.

```ruby
# Include platform-listed files in the system index paths
Fontist.platform_fonts = true
Fontist::SystemFont.load_system_font_paths
```

## Incremental catalog reload

`Fontist::Discovery::Catalog` mirrors fontist-rs's `FontCatalog` sources and
file-stamp delta semantics (faces are read on request): it scans
configured directories (recursively, `.ttf`/`.otf`/`.ttc`/`.otc` in any case,
skipping a top-level `.staging` folder), explicit files (any extension) and,
when asked, platform-listed files. Each tracked file carries a `FileStamp`
(byte length and modification time). `refresh` returns a `FontReload` delta of
`CatalogFile` entries (`key`, `path`, `stamp`, `faces`) and increments the
generation only when the delta is non-empty.

```ruby
catalog = Fontist::Discovery::Catalog.from_dirs(["/usr/share/fonts"])
catalog.add_file("/opt/fonts/private-font")
catalog.with_platform_listing            # opt-in platform source
catalog.read_faces = true                # parse faces (opt-in)

delta = catalog.refresh                  # first call: every file is added
delta.generation                         # => 1
delta.added.map(&:path)
delta.empty?

# ... later, in a long-lived process:
delta = catalog.refresh                  # only added/changed/removed files
catalog.entries                          # located rows of every tracked file
catalog.files                            # CatalogFile rows in source order
catalog.stamp(path)                      # FileStamp(len:, modified:)
catalog.paths                            # tracked paths in source order
```

Ordering is deterministic: directories in the order added (each directory's
files sorted), then explicit files in order, then platform-listed files
sorted; a file reachable through more than one source is tracked once at its
first occurrence (canonical-path identity, case-folded on Windows). `refresh`
rescans sources, so a directory that did not exist when configured is picked
up when it appears; missing or unreadable files are skipped. `reset!` clears
the tracked snapshot and generation.

Faces are read only when `read_faces: true` (or `read_faces = true`): the
`:native` and `:ffi` tiers read them through fontist-rs's face-facts bridge,
while the Ruby reference tier yields one path-only row per file, like
fontist-rs without its `fontisan-engine` feature.

`Catalog.from_env(env)` scans the platform font folders for an explicit env
Hash (see `Fontist::Discovery`); `from_files(files)` starts from explicit
files.

## Reloading installed fonts

`Fontist::SystemFont.reload` scans the configured system font paths, the
Fontist-managed font folder and the user font location (the same sources as
the system, fontist and user indexes), compares each file's stamp with the
last reload, and returns the delta:

```ruby
reload = Fontist::SystemFont.reload   # platform: nil follows Fontist.platform_fonts?
reload.generation                     # increments only on a non-empty delta
reload.added                          # CatalogFile entries
reload.changed
reload.removed                        # last-known stamp

Fontist::SystemFont.reload(platform: true) # include platform-listed files
Fontist::SystemFont.reload_generation
Fontist::SystemFont.reset_reload_state!    # next reload is a fresh baseline
```

The first call is the baseline: every discovered file is reported as added.
Any non-empty delta invalidates the loaded font index collections and caches
so subsequent lookups see the change without a restart:

- `Fontist::SystemFont` system and fontist path memos and the `find_styles`
  cache;
- `Fontist::Indexes::SystemIndex`, `Fontist::Indexes::FontistIndex` and
  `Fontist::Indexes::UserIndex` (loaded collections are rebuilt from fresh
  paths, reusing parsed entries for files whose size and modification time are
  unchanged);
- the memoized `Fontist::SystemIndex` collections when already loaded;
- the Fontconfig cache via `Fontist::Fontconfig.invalidate_cache!`, which runs
  `fc-cache -f` only when Fontist's fontconfig configuration exists and
  fontconfig is installed.

`reload` requires the live main-Ractor context; a worker Ractor reads the
snapshot published by `Fontist.publish_ractor_state!` instead.
`Fontist::Discovery.reload` is a convenience alias for
`Fontist::SystemFont.reload`.

Example: a long-lived server that watches for newly installed fonts.

```ruby
Fontist::SystemFont.reload # baseline
loop do
  delta = Fontist::SystemFont.reload
  notify_clients(delta) unless delta.empty?
  sleep 30
end
```

## Document-font folders are host policy

Fontist does not impose a file-count or size cap on a document's own font
folder. A host that confines document fonts applies its own caps (for example
200 files / 256 MB / 512 MB) and passes the admitted files or folder to
Fontist as explicit sources:

```ruby
admitted = my_document_font_cap.filter(files) # host policy
catalog = Fontist::Discovery::Catalog.from_files(admitted)
delta = catalog.refresh
```

Fontist provides discovery, stamps and the reload delta; admission and caps
remain the host's decision, and fontist-rs documents the same split.

## Kernel operations and compatibility

Kernel operations 32 (`platform_listing`) and 33 (`catalog_refresh`) are
additive over the existing ops 1-31; the C ABI version stays 1 and the
existing operation payloads and the index format (v5) are unchanged. A tier
built without a platform feature answers `platform_listing` with
`available: false` and empty lists. `catalog_refresh` is stateless: the
caller passes the previous tracked files and generation, so the Ruby
`Catalog` owns the state and no global catalog registry is kept in the
kernel; it mirrors `FontCatalog`'s source ordering, canonical-path
deduplication and added/changed/removed semantics. The wasm32 surface of
fontist-rs is unchanged.
