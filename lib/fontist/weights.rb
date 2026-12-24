require "fontisan"

# The BinData Ractor shims must be in place before a worker Ractor
# parses a font (fontist/fontist#643).
Fontist::RactorSupport.apply_third_party_shims! if defined?(Fontist::RactorSupport)

require_relative "native"

module Fontist
  # Numeric font-weight resolution per fontist/fontist#575.
  #
  # Two layers, no corpus backfill:
  # - Layer 2 — a formula style's `weight:` declaration. The override channel
  #   for file-metadata disagreements, nonstandard style names ("Book",
  #   "Text") and Regular-less families.
  # - Layer 1 — derivation from the installed file: OS/2.usWeightClass
  #   (Tier 1), cross-checked against the canonical CSS name mapping of the
  #   style name (Tier 2). When the two agree the number is established;
  #   a disagreement is Layer 2 territory, and without a declaration the
  #   file's own value stands.
  module Weights
    # CSS font-weight keywords → numeric weights (CSS Fonts Level 3 absolute
    # keyword mappings). Tokens are matched case-insensitively against the
    # words of a style name; "italic"/"oblique" carry no weight and are
    # skipped. Names outside this table ("Book", "Text", vendor inventions)
    # have no canonical number by definition.
    CANONICAL = RactorSupport.deep_freeze(
      {
        "thin" => 100,
        "hairline" => 100,
        "extra light" => 200,
        "extralight" => 200,
        "ultra light" => 200,
        "ultralight" => 200,
        "light" => 300,
        "regular" => 400,
        "normal" => 400,
        "medium" => 500,
        "semi bold" => 600,
        "semibold" => 600,
        "demi bold" => 600,
        "demibold" => 600,
        "bold" => 700,
        "extra bold" => 800,
        "extrabold" => 800,
        "ultra bold" => 800,
        "ultrabold" => 800,
        "black" => 900,
        "heavy" => 900,
      },
    )

    NON_WEIGHT_TOKENS = RactorSupport.deep_freeze(%w[italic oblique])

    # Whether a family-name suffix names a weight and nothing else
    # ("Light", "SemiBold Italic" → true; "Condensed Light" → false). The
    # compound must be a canonical key outright, without the per-word
    # fallback `canonical_for` allows: a width token beside a weight token
    # names a different family's cut, and only a pure weight suffix lets a
    # sibling family join a requested one (fontist/fontist#607).
    def pure_weight_name?(suffix)
      return false if suffix.nil?
      return Fontist::Native.pure_weight_name(suffix) if Fontist::Native.available?

      words = suffix.downcase.split
      words.reject! { |w| NON_WEIGHT_TOKENS.include?(w) }
      CANONICAL.key?(words.join(" "))
    end
    module_function :pure_weight_name?

    # Canonical CSS number for a style name ("Bold Italic" → 700), or nil
    # when the name carries no canonical weight keyword.
    def canonical_for(style_name)
      return nil if style_name.nil?
      return Fontist::Native.canonical_for(style_name) if Fontist::Native.available?

      words = style_name.to_s.downcase.split
      words.reject! { |w| NON_WEIGHT_TOKENS.include?(w) }
      canonical = CANONICAL[words.join(" ")]
      return canonical if canonical

      words.each do |word|
        return CANONICAL[word] if CANONICAL.key?(word)
      end
      nil
    end
    module_function :canonical_for

    # OS/2.usWeightClass read from the font file at +path+ via fontisan's
    # metadata mode, or nil when the file is unreadable or lacks OS/2.
    # +font_index+ selects the face inside a font collection (.ttc/.otc):
    # without it the load reads the collection's first face, whose weight
    # describes only that face (metanorma/metanorma-pdfa#134).
    def file_weight(font_path, font_index: nil)
      return nil unless font_path && File.exist?(font_path)

      font = Fontisan::FontLoader.load(
        font_path,
        font_index: font_index || 0,
        mode: Fontisan::LoadingModes::METADATA,
      )
      os2 = font.table(Fontisan::Constants::OS2_TAG)
      w = os2&.us_weight_class
      w&.to_i
    rescue StandardError
      nil
    end
    module_function :file_weight

    # Resolution order: the formula declaration (Layer 2) wins; otherwise
    # the file's own OS/2 value (Tier 1); otherwise the canonical name
    # mapping (Tier 2); otherwise nil.
    def resolve(style_name, declared_weight, font_path, font_index: nil)
      declared_weight || file_weight(font_path, font_index: font_index) ||
        canonical_for(style_name)
    end
    module_function :resolve
  end
end
