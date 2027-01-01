# frozen_string_literal: true

module Fontist
  # A deterministic, document-scoped view of the font catalog: the fonts a
  # document brings (`own`) over the shared catalog (`faces`), with the
  # resolution and fallback policy the kernel tiers serve
  # (fontist/fontist#706).
  #
  # The view holds only the rows passed to {#initialize} — no process-global
  # state — so a caller (Arrolio) selects fonts deterministically for any
  # environment. Use {.installed} to build a view over the installed-font
  # indexes in Fontist's precedence order (fontist-managed, user, system).
  #
  # Policy semantics follow DesignCraft's `ScopedFonts`:
  #
  # - {#face} resolves family + style (aliases, WWS names, nearest weight,
  #   optical-size styles) and reports `substituted`, `fallback` and
  #   `original_missing` flags so no substitution is silent.
  # - {#exact_face} never stands in another style or family.
  # - {#substitute_family} returns a stand-in while {#has_family?} stays false
  #   for the original: a substitute is still a missing original.
  # - {#fallback_for} follows the CJK / Malayalam chains and the fallback
  #   family order over the caller's character coverage.
  class ScopedFonts
    # The platform font folders and office folders for an explicit env Hash
    # (see {Fontist::Discovery}); no process environment is read.
    def self.font_dirs(env = {})
      Fontist::Engine.font_dirs(env)
    end

    # The installed catalog in precedence order: fontist-managed, then user
    # location, then system.
    def self.installed_faces
      [Fontist::Indexes::FontistIndex.instance,
       Fontist::Indexes::UserIndex.instance,
       Fontist::Indexes::SystemIndex.instance].flat_map do |index|
        Array(index.fonts).map { |entry| row(entry) }
      end
    end

    # A view over the installed catalog and the given document-local faces.
    def self.installed(own: [])
      new(own: own, faces: installed_faces)
    end

    def self.rows(list)
      Array(list).map { |entry| row(entry) }
    end

    # One located row from a SystemIndexFont or a Hash (string or symbol
    # keys).
    def self.row(entry)
      return KernelSurface.located_row(entry) unless entry.is_a?(Hash)

      entry.transform_keys(&:to_sym)
    end

    def initialize(own: [], faces: [])
      @own = self.class.rows(own)
      @faces = self.class.rows(faces)
    end

    attr_reader :own, :faces

    def canonical_family(family)
      Fontist::Engine.scoped_canonical_family(family, own: own, faces: faces)
    end

    def has_family?(family)
      Fontist::Engine.scoped_has_family(family, own: own, faces: faces)
    end

    def has_style?(family, style)
      Fontist::Engine.scoped_has_style(family, style, own: own, faces: faces)
    end

    # The resolved face with its substitution/fallback flags
    # ({Fontist::FaceResolution}).
    def face(family, style)
      Fontist::Engine.scoped_face(family, style, own: own, faces: faces)
    end

    # The face in exactly `style`, or nil (never another style or family).
    def exact_face(family, style)
      Fontist::Engine.scoped_exact_face(family, style, own: own, faces: faces)
    end

    # `[weight, italic]` of a style of `family`.
    def traits_of(family, style)
      Fontist::Engine.scoped_traits_of(family, style, own: own, faces: faces)
    end

    def linked_style(family, current, bold: nil, italic: nil)
      Fontist::Engine.scoped_linked_style(family, current, bold: bold,
                                                         italic: italic,
                                                         own: own, faces: faces)
    end

    def axes(family, style)
      Fontist::Engine.scoped_axes(family, style, own: own, faces: faces)
    end

    def substitute_family(family)
      Fontist::Engine.scoped_substitute_family(family, own: own, faces: faces)
    end

    # `coverage` is a list of `[path, collection_index, [[start, end], ...]]`.
    def replacement_face(family, style, characters, coverage: [])
      Fontist::Engine.scoped_replacement_face(family, style, characters,
                                              own: own, faces: faces,
                                              coverage: coverage)
    end

    def fallback_for(char, exclude: nil, language: nil, prefer_sans: nil,
                     coverage: [])
      Fontist::Engine.scoped_fallback(char, exclude: exclude,
                                            language: language,
                                            prefer_sans: prefer_sans,
                                            own: own, faces: faces,
                                            coverage: coverage)
    end

    def postscript_face(name)
      Fontist::Engine.scoped_postscript_face(name, own: own, faces: faces)
    end

    def families
      Fontist::Engine.scoped_families(own: own, faces: faces)
    end

    def family_infos
      Fontist::Engine.scoped_family_infos(own: own, faces: faces)
    end

    def styles(family)
      Fontist::Engine.scoped_styles(family, own: own, faces: faces)
    end

    def generic_family(generic, os: nil, service: [], sans_service: [])
      Fontist::Engine.generic_family(generic, os, service: service,
                                                 sans_service: sans_service,
                                                 own: own, faces: faces)
    end

    def metric_family_candidates(family)
      Fontist::Engine.metric_family_candidates(family)
    end
  end
end
