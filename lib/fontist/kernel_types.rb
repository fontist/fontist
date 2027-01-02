# frozen_string_literal: true

module Fontist
  # One weight cut of an installed family, the typed form of the
  # `Font#weights_for` entry (fontist/fontist#575). Returned by the kernel
  # tiers' `weights_for`.
  WeightCut = Struct.new(:family, :style, :path, :weight, keyword_init: true)

  # One located cut group, the typed form of `ManifestResponseFontStyle`:
  # the style label (`type`), the first entry's full name, the cut's weight
  # and every path in the group. Returned by the kernel tiers' manifest
  # locate/group calls.
  ManifestCut = Struct.new(:type, :full_name, :weight, :paths,
                           keyword_init: true)

  # A formula style selected for installation under a weights request
  # (fontist/fontist#591/#607).
  PlanStyle = Struct.new(:family_name, :type, :font, :source_font, :weight,
                         keyword_init: true)

  # One variable-instancing request: the style instanced at a weight on the
  # `wght` axis.
  InstancingRequest = Struct.new(:family_name, :type, :font, :source_font,
                                 :weight, keyword_init: true)

  # The install plan for a weights request: static styles to install,
  # variable instancing requests for the weights no static satisfies, and
  # the requested weights the formula cannot reach.
  InstallPlan = Struct.new(:styles, :instances, :unreachable,
                           keyword_init: true)

  # The chosen face of a scoped family + style resolution plus what was
  # substituted, so no substitution is silent (fontist/fontist#706).
  FaceResolution = Struct.new(:face, :requested_family, :requested_style,
                              :original_missing, :substituted, :fallback,
                              :exact_family, :exact_style, keyword_init: true)

  # The family chosen to stand in for a missing original; the catalog is not
  # changed (`has_family?` stays false for the original).
  SubstituteFamily = Struct.new(:family, :original, :original_missing,
                                keyword_init: true)

  # One family in the font-menu listing: its group (`western`, `japanese`,
  # `chinese-simplified`, `chinese-traditional`, `korean`) and native name.
  FamilyInfo = Struct.new(:family, :group, :native, keyword_init: true)

  # One variable-font axis fact: tag, name and min/default/max values.
  FaceAxis = Struct.new(:tag, :name, :min, :default, :max, keyword_init: true)

  # A discovered file's change stamp: its byte length and modification time
  # (fontist/fontist#711; mirrors fontist-rs `catalog::FileStamp`).
  FileStamp = Struct.new(:len, :modified, keyword_init: true)

  # One file tracked by the incremental font catalog: its canonical
  # deduplication key (where a file is first discovered from), discovered
  # path, stamp and located faces (empty unless faces were requested).
  CatalogFile = Struct.new(:key, :path, :stamp, :faces, keyword_init: true)

  # The delta one catalog refresh produced (mirrors fontist-rs
  # `catalog::FontReload`): `generation` increments only when the delta is
  # non-empty; `added`, `changed` and `removed` hold {CatalogFile} entries.
  FontReload = Struct.new(:generation, :added, :changed, :removed,
                          keyword_init: true) do
    def empty?
      Array(added).empty? && Array(changed).empty? && Array(removed).empty?
    end
  end

  # One catalog refresh's full result: the delta plus the complete tracked
  # snapshot (`files` in deterministic source order) and whether the tier has
  # a platform listing source.
  CatalogSnapshot = Struct.new(:generation, :platform_available, :files,
                               :added, :changed, :removed, keyword_init: true)

  # The fonts a platform font service (CoreText on macOS, DirectWrite/GDI/
  # registry on Windows) lists as available. `fonts` are located rows, `files`
  # their sorted unique paths, and `available` reports whether the selected
  # tier has a native listing source.
  PlatformListing = Struct.new(:available, :fonts, :files,
                               keyword_init: true) do
    def available?
      available == true
    end
  end
end
