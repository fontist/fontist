# frozen_string_literal: true

module Fontist
  # Pure-Ruby mirror of the Rust kernel's scoped resolution and fallback
  # policy (`scoped.rs`, `fallback.rs` in fontist-rs), over located font rows
  # (Hash with symbol keys, the shape {Fontist::KernelSurface.located_row}
  # returns).
  #
  # The policy semantics are adapted from DesignCraft's `ScopedFonts`
  # (storytold/designcraft main f141dd47; MIT OR Apache-2.0, Copyright (c)
  # 2026 ArtCraft Team and the DesignCraft contributors): fontist owns
  # discovery, the catalog, scoped views, resolution and fallback policy; the
  # per-face facts on the rows come from fontisan.
  #
  # Two invariants carry through:
  #
  # - **A substitute is still missing original**: `substitute_family` returns
  #   a stand-in without changing `has_family?`, and a resolution carries
  #   `original_missing` / `substituted` / `fallback`.
  # - **No silent substitution**: `face` reports the flags; `exact_face`
  #   returns nil rather than another style or family.
  module ScopedPolicy
    FALLBACK_FAMILY = Discovery::FALLBACK_FAMILY

    BASE_ROW_KEYS = %i[
      path full_name family_name type preferred_family_name
      preferred_subfamily_name collection_index variable_font variable_axes
      format
    ].freeze
    OPTIONAL_ROW_KEYS = %i[
      wws_family_name wws_subfamily_name family_aliases style_aliases
      postscript_name kind font_class group native_name weight italic
      axis_facts
    ].freeze

    weight_table = [
      ["extralight", 200.0], ["ultralight", 200.0],
      ["semibold", 600.0], ["demibold", 600.0],
      ["extrabold", 800.0], ["ultrabold", 800.0],
      ["hairline", 100.0], ["thin", 100.0], ["light", 300.0],
      ["medium", 500.0], ["bold", 700.0], ["black", 900.0],
      ["heavy", 900.0],
    ]
    WEIGHT_TABLE = RactorSupport.deep_freeze(weight_table)

    KEYBOARD_WIDTHS = RactorSupport.deep_freeze(
      %w[condensed compressed narrow extended expanded wide],
    )

    OPTICAL_SIZES = RactorSupport.deep_freeze(
      %w[text display caption subheading subhead headline deck poster small
         micro title body],
    )

    KOREAN_SANS = RactorSupport.deep_freeze(%w[
      Malgun\ Gothic Apple\ SD\ Gothic\ Neo Dotum Gulim Noto\ Sans\ CJK\ KR
      Source\ Han\ Sans\ K Noto\ Sans\ KR Noto\ Serif\ CJK\ KR Batang
    ])
    KOREAN = RactorSupport.deep_freeze(%w[
      AppleMyungjo Apple\ SD\ Gothic\ Neo Batang Malgun\ Gothic
      Noto\ Serif\ CJK\ KR Source\ Han\ Serif\ K Noto\ Serif\ KR
      Noto\ Sans\ CJK\ KR Source\ Han\ Sans\ K
    ])
    JAPANESE = RactorSupport.deep_freeze(%w[
      Hiragino\ Mincho\ ProN YuMincho Hiragino\ Sans Yu\ Mincho MS\ Mincho
      Yu\ Gothic Noto\ Serif\ CJK\ JP Source\ Han\ Serif\ JP Noto\ Serif\ JP
      Noto\ Sans\ CJK\ JP Source\ Han\ Sans\ JP
    ])
    SIMPLIFIED_CHINESE = RactorSupport.deep_freeze(%w[
      Songti\ SC STSong PingFang\ SC SimSun Microsoft\ YaHei
      Noto\ Serif\ CJK\ SC Source\ Han\ Serif\ SC Noto\ Serif\ SC
      Noto\ Sans\ CJK\ SC Source\ Han\ Sans\ SC
    ])
    TRADITIONAL_CHINESE = RactorSupport.deep_freeze(%w[
      Songti\ TC PingFang\ TC PMingLiU MingLiU Microsoft\ JhengHei
      Noto\ Serif\ CJK\ TC Source\ Han\ Serif\ TC Noto\ Serif\ TC
      Noto\ Sans\ CJK\ TC Source\ Han\ Sans\ TC
    ])
    MALAYALAM = RactorSupport.deep_freeze(%w[
      Malayalam\ Sangam\ MN Malayalam\ MN Nirmala\ UI Kartika
      Noto\ Sans\ Malayalam Noto\ Serif\ Malayalam Manjari Rachana Meera
      Lohit\ Malayalam
    ])

    class << self
      # --- small name helpers (DesignCraft `names.rs`) ----------------------

      # Lowercase alphanumerics only.
      def norm(text)
        text.to_s.chars.select { |c| c.match?(/[[:alnum:]]/) }.join.downcase
      end

      def base_style(style)
        style.to_s.split("{", 2).first.to_s.strip
      end

      def indesign_optical_size(style)
        text = style.to_s.strip
        return nil unless text.start_with?("Optical Size-")

        rest = text.delete_prefix("Optical Size-")
        size_text, base = rest.split(" ", 2)
        size = begin
          Float(size_text)
        rescue ArgumentError, TypeError
          return nil
        end
        return nil unless size.finite? && size.positive?

        base_text = base.to_s.strip
        base_text = "Regular" if base_text.empty?
        size_str = size == size.to_i ? size.to_i.to_s : size.to_s
        "#{base_text} {opsz:#{size_str}}"
      end

      def style_weight(style)
        s = norm(style)
        pair = WEIGHT_TABLE.find { |key, _| s.include?(key) }
        pair ? pair[1] : 400.0
      end

      def style_italic(style)
        s = norm(style)
        s.include?("italic") || s.include?("oblique") || s == "it"
      end

      # `family` without `$ID/` and a format suffix (`Minion Pro (OTF)`).
      def plain_family(family)
        trimmed_start = family.to_s.sub(/\A\s+/, "")
        unprefixed = if trimmed_start.start_with?("$ID/")
                       rest = trimmed_start.delete_prefix("$ID/").strip
                       rest unless rest.empty?
                     end
        candidate = unprefixed || family.to_s
        without = without_format_suffix(candidate)
        without || unprefixed
      end

      def without_format_suffix(family)
        text = family.to_s.sub(/\s+\z/, "")
        return nil unless text.end_with?(")")

        base, suffix = text.delete_suffix(")").rpartition("(").then { |b, sep, a| sep.empty? ? nil : [b, a] }
        return nil unless base && suffix

        base = base.sub(/\s+\z/, "")
        return nil if base.empty?

        %w[OTF TT TTF TTC T1].any? { |f| f.casecmp?(suffix.strip) } ? base : nil
      end

      # The names `family` is looked up under when no font has it as written.
      def alternate_names(family)
        trimmed = family.to_s.strip
        out = []
        out << trimmed if trimmed != family.to_s && !trimmed.empty?
        plain = plain_family(trimmed)
        out << plain if plain && !out.include?(plain)
        out
      end

      # --- row field helpers -------------------------------------------------

      def field(row, key)
        sym = key.to_sym
        return row[sym] if row.key?(sym)

        row[key.to_s]
      end

      def typographic_family(row)
        preferred = field(row, :preferred_family_name)
        preferred = preferred.to_s
        preferred.empty? ? field(row, :family_name).to_s : preferred
      end

      def typographic_style(row)
        preferred = field(row, :preferred_subfamily_name)
        preferred = preferred.to_s
        preferred.empty? ? field(row, :type).to_s : preferred
      end

      def wws(row)
        family = field(row, :wws_family_name).to_s
        return nil if family.empty?

        style = field(row, :wws_subfamily_name).to_s
        style = "Regular" if style.empty?
        [family, style]
      end

      def face_id(row)
        [field(row, :path).to_s, field(row, :collection_index)]
      end

      def family_known_as(row)
        [
          typographic_family(row),
          field(row, :family_name).to_s,
          *Array(field(row, :family_aliases)).map(&:to_s),
        ].reject(&:empty?)
      end

      def style_known_as(row)
        [
          typographic_style(row),
          field(row, :type).to_s,
          *Array(field(row, :style_aliases)).map(&:to_s),
        ].reject(&:empty?)
      end

      # [italic, weight] from the row's traits, else from its style name.
      def face_traits(row)
        style = typographic_style(row)
        weight_value = field(row, :weight)
        weight = weight_value.nil? ? style_weight(style) : weight_value.to_f
        italic_value = field(row, :italic)
        italic = italic_value.nil? ? style_italic(style) : italic_value == true
        [italic, weight]
      end

      def variable?(row)
        field(row, :variable_font) == true ||
          !Array(field(row, :axis_facts)).empty? ||
          !Array(field(row, :variable_axes)).empty?
      end

      def has_wws_family?(row, family)
        w = wws(row)
        !w.nil? && w[0].casecmp?(family.to_s)
      end

      def last_resort_face
        {
          path: "",
          full_name: "#{FALLBACK_FAMILY} Regular",
          family_name: FALLBACK_FAMILY,
          type: "Regular",
          preferred_family_name: FALLBACK_FAMILY,
          preferred_subfamily_name: "Regular",
          collection_index: nil,
          variable_font: false,
          variable_axes: [],
          format: nil,
        }
      end

      # Normalize a row for the kernel wire: the ten base keys always, the
      # optional trait keys only when set (mirrors the Rust serialization).
      def normalize_row(row)
        return nil if row.nil?

        out = {
          path: field(row, :path).to_s,
          full_name: field(row, :full_name).to_s,
          family_name: field(row, :family_name).to_s,
          type: field(row, :type).to_s,
          preferred_family_name: field(row, :preferred_family_name),
          preferred_subfamily_name: field(row, :preferred_subfamily_name),
          collection_index: field(row, :collection_index),
          variable_font: field(row, :variable_font) == true,
          variable_axes: Array(field(row, :variable_axes)).map(&:to_s),
          format: field(row, :format),
        }
        OPTIONAL_ROW_KEYS.each do |key|
          value = field(row, key)
          next if value.nil?

          case key
          when :family_aliases, :style_aliases
            list = Array(value).map(&:to_s)
            out[key] = list unless list.empty?
          when :axis_facts
            list = Array(value).map { |axis| normalize_axis(axis) }
            out[key] = list unless list.empty?
          else
            out[key] = value
          end
        end
        out
      end

      def normalize_axis(axis)
        {
          tag: (axis[:tag] || axis["tag"]).to_s,
          name: (axis[:name] || axis["name"] || axis[:tag] || axis["tag"]).to_s,
          min: (axis[:min] || axis["min"] || 0).to_f,
          default: (axis[:default] || axis["default"] || 0).to_f,
          max: (axis[:max] || axis["max"] || 0).to_f,
        }
      end

      # --- fallback chains (DesignCraft `fallback.rs`) -----------------------

      def sans_by_name(family)
        lower = family.to_s.downcase
        has = ->(needles) { needles.any? { |n| lower.include?(n) } }
        if has.call(["batang", "myungjo", "myeongjo", "gungsuh", "바탕", "명조", "궁서"])
          return false
        end
        if lower.gsub("sans-serif", "sans").gsub("sans serif", "sans").include?("serif")
          return false
        end
        if has.call(["dotum", "gothic", "gulim", "sans", "headline", "graphic",
                     "dohyeon", "돋움", "고딕", "굴림", "그래픽"])
          return true
        end

        nil
      end

      def cjk_chain(char, language, prefer_sans)
        korean = prefer_sans == true ? KOREAN_SANS : KOREAN
        code = char.ord
        return korean if (0x1100..0x11FF).cover?(code) || (0x3130..0x318F).cover?(code) ||
                         (0xA960..0xA97F).cover?(code) || (0xAC00..0xD7FF).cover?(code) ||
                         (0xFFA0..0xFFDC).cover?(code)
        return JAPANESE if (0x3040..0x30FF).cover?(code) || (0x31F0..0x31FF).cover?(code) ||
                           (0xFF66..0xFF9F).cover?(code) || (0x1B000..0x1B16F).cover?(code)
        return TRADITIONAL_CHINESE if (0x3100..0x312F).cover?(code) || (0x31A0..0x31BF).cover?(code)

        ideograph = [
          0x2E80..0x2FDF, 0x3000..0x303F, 0x3190..0x319F, 0x31C0..0x31EF,
          0x3200..0x33FF, 0x3400..0x4DBF, 0x4E00..0x9FFF, 0xF900..0xFAFF,
          0xFE10..0xFE1F, 0xFE30..0xFE4F, 0xFF00..0xFFEF, 0x20000..0x3FFFF
        ]
        return nil unless ideograph.any? { |range| range.cover?(code) }
        return nil if language.nil?

        case language.split("-").first
        when "ja" then JAPANESE
        when "ko" then korean
        when "zh"
          language.start_with?("zh-Hant") ? TRADITIONAL_CHINESE : SIMPLIFIED_CHINESE
        end
      end

      def script_chain(char)
        (0x0D00..0x0D7F).cover?(char.ord) ? MALAYALAM : nil
      end

      # Coverage lookup: `coverage` is a list of `[path, collection_index,
      # [[start, end], ...]]` rows.
      def covers?(coverage, row, char)
        return false if coverage.nil? || coverage.empty?

        path, index = face_id(row)
        code = char.ord
        entry = coverage.find do |entry_path, entry_index, _|
          entry_path.to_s == path && entry_index == index
        end
        return false unless entry

        Array(entry[2]).any? { |start, finish| start <= code && code <= finish }
      end

    end

    # One document's view of the catalog: its own (`own`) faces take
    # precedence over the shared catalog (`faces`: fontist, user, system).
    class View
      def initialize(own = [], faces = [])
        @own = Array(own)
        @faces = Array(faces)
      end

      attr_reader :own, :faces

      def all_faces
        @own + @faces
      end

      # Resolve localized and legacy family names without confusing
      # replacement fonts with installed originals. Document-local names
      # take precedence over shared fonts.
      def canonical_family(family)
        is_match = ->(name) { name.casecmp?(family.to_s) }
        in_faces = lambda do |faces|
          if (found = faces.find { |f| is_match.call(ScopedPolicy.typographic_family(f)) })
            return ScopedPolicy.typographic_family(found)
          end
          wws_match = faces.filter_map { |f| ScopedPolicy.wws(f) }
            .find { |w| is_match.call(w[0]) }
          return wws_match[0] if wws_match

          found = faces.find do |f|
            ScopedPolicy.family_known_as(f)[1..].any? { |name| is_match.call(name) }
          end
          found ? ScopedPolicy.typographic_family(found) : nil
        end
        in_faces.call(@own) || in_faces.call(@faces)
      end

      def has_family?(family)
        return true if canonical_family(family)

        ScopedPolicy.alternate_names(family).any? { |f| canonical_family(f) }
      end

      def face_id_matches?(a, b)
        !a.nil? && !b.nil? && ScopedPolicy.face_id(a) == ScopedPolicy.face_id(b)
      end

      def names_family?(face, family)
        names = ScopedPolicy.family_known_as(face)
        ([family.to_s] + ScopedPolicy.alternate_names(family)).any? do |f|
          names.any? { |name| name.casecmp?(f) }
        end
      end

      def special_style_match?(face, family, style)
        if style.to_s.include?("{")
          return ScopedPolicy.variable?(face) &&
                 ScopedPolicy.norm(ScopedPolicy.typographic_style(face)) ==
                   ScopedPolicy.norm(ScopedPolicy.base_style(style))
        end
        spec = ScopedPolicy.indesign_optical_size(style)
        return false unless spec

        found = optical_size_instance(family, spec)
        !found.nil? && ScopedPolicy.face_id(found) == ScopedPolicy.face_id(face)
      end

      def named_style?(face, family, style)
        spec = ScopedPolicy.indesign_optical_size(style) || style.to_s
        axes_apply = !spec.include?("{") || ScopedPolicy.variable?(face)
        wws = ScopedPolicy.wws(face)
        wws_named = !wws.nil? &&
                    ([family.to_s] + ScopedPolicy.alternate_names(family)).any? { |f| wws[0].casecmp?(f) } &&
                    ScopedPolicy.norm(wws[1]) == ScopedPolicy.norm(ScopedPolicy.base_style(spec)) &&
                    axes_apply
        unless names_family?(face, family)
          return wws_named
        end

        ScopedPolicy.norm(ScopedPolicy.typographic_style(face)) == ScopedPolicy.norm(style) ||
          wws_named ||
          special_style_match?(face, family, style)
      end

      def has_style?(family, style)
        return false unless has_family?(family)

        face = self.face(family, style)[:face]
        named_style?(face, family, style) ||
          (!style.to_s.include?("{") &&
            names_family?(face, family) &&
            ScopedPolicy.style_known_as(face).any? { |a| ScopedPolicy.norm(a) == ScopedPolicy.norm(style) })
      end

      def styles(family)
        style_traits(family).map { |t| t[2] }
      end

      def traits_of(family, style)
        base = ScopedPolicy.base_style(style)
        found = style_traits(family).find { |t| t[2].casecmp?(base) }
        found ? [found[1], found[0]] : [ScopedPolicy.style_weight(base), ScopedPolicy.style_italic(base)]
      end

      def linked_style(family, current, bold = nil, italic = nil)
        weight, cur_italic = traits_of(family, current)
        want_italic = italic.nil? ? cur_italic : italic == true
        want_weight = case bold
                      when true then 700.0
                      when false then 400.0
                      else weight
                      end
        widths = lambda do |s|
          n = ScopedPolicy.norm(s)
          KEYBOARD_WIDTHS.count { |w| n.include?(w) }
        end
        cur_widths = widths.call(current)
        candidates = style_traits(family).select do |ital, weight_value, _|
          ital == want_italic && (bold.nil? || (bold == true) == (weight_value >= 600.0))
        end
        best = candidates.min_by do |_ital, weight_value, name|
          [(weight_value - want_weight).abs,
           (widths.call(name) == cur_widths ? 0 : 1),
           name.length]
        end
        best && best[2]
      end

      def style_traits(family)
        v = exact_style_traits(family)
        return v unless v.empty?

        ScopedPolicy.alternate_names(family).each do |f|
          alt = exact_style_traits(f)
          return alt unless alt.empty?
        end
        []
      end

      def exact_style_traits(family)
        canonical = canonical_family(family)
        fam = canonical || family
        v = named_style_traits(fam, false)
        v.empty? ? named_style_traits(fam, true) : v
      end

      def known_as(face, by_wws)
        if by_wws
          ScopedPolicy.wws(face)
        else
          [ScopedPolicy.typographic_family(face), ScopedPolicy.typographic_style(face)]
        end
      end

      def named_style_traits(family, by_wws)
        v = []
        all_faces.each do |f|
          next if ScopedPolicy.typographic_style(f).include?("{")

          pair = known_as(f, by_wws)
          next if pair.nil?
          next unless pair[0].casecmp?(family)

          italic, weight = ScopedPolicy.face_traits(f)
          v << [italic, weight, pair[1].to_s]
        end
        @faces.each do |f|
          pair = known_as(f, by_wws)
          next if pair.nil?
          next unless pair[0].casecmp?(family)
          next if v.any? { |entry| entry[2].casecmp?(pair[1]) }

          italic, weight = ScopedPolicy.face_traits(f)
          v << [italic, weight, pair[1].to_s]
        end
        v.sort_by! do |italic, weight, name|
          [italic ? 1 : 0, weight, name]
        end
        v.uniq { |entry| entry[2] }
      end

      # Resolve family + style to a face, with substitution/fallback flags.
      def face(family, style)
        direct = canonical_family(family) ||
                 ScopedPolicy.alternate_names(family).filter_map { |f| canonical_family(f) }.first
        if direct
          canonical = direct
          substituted = false
        else
          target = ScopedPolicy.alternate_names(family).last || family.to_s
          canonical = substitute_family(target)[:family]
          substituted = true
        end
        found = find(canonical, style)
        if found
          return {
            face: ScopedPolicy.normalize_row(found),
            requested_family: family.to_s,
            requested_style: style.to_s,
            original_missing: substituted,
            substituted: substituted,
            fallback: false,
            exact_family: !substituted,
            exact_style: named_style?(found, family, style),
          }
        end
        fallback = find(FALLBACK_FAMILY, style) ||
                   find(FALLBACK_FAMILY, "Regular") ||
                   @faces.first ||
                   ScopedPolicy.last_resort_face
        {
          face: ScopedPolicy.normalize_row(fallback),
          requested_family: family.to_s,
          requested_style: style.to_s,
          original_missing: true,
          substituted: false,
          fallback: true,
          exact_family: false,
          exact_style: named_style?(fallback, FALLBACK_FAMILY, style),
        }
      end

      def exact_face(family, style)
        canonical = canonical_family(family) ||
                    ScopedPolicy.alternate_names(family).filter_map { |f| canonical_family(f) }.first
        return nil unless canonical

        found = find(canonical, style)
        return nil unless found

        alias_allowed = !style.to_s.include?("{") &&
                        ScopedPolicy.indesign_optical_size(style).nil?
        wws = ScopedPolicy.wws(found)
        exact = ScopedPolicy.norm(ScopedPolicy.typographic_style(found)) == ScopedPolicy.norm(style) ||
                (alias_allowed &&
                  ScopedPolicy.style_known_as(found)[1..].any? { |a| ScopedPolicy.norm(a) == ScopedPolicy.norm(style) }) ||
                (!wws.nil? && wws[0].casecmp?(canonical) &&
                  ScopedPolicy.norm(wws[1]) == ScopedPolicy.norm(ScopedPolicy.base_style(style))) ||
                special_style_match?(found, canonical, style)
        exact ? ScopedPolicy.normalize_row(found) : nil
      end

      def postscript_face(name)
        found = all_faces.find do |f|
          ps = ScopedPolicy.field(f, :postscript_name)
          !ps.nil? && ps.to_s.casecmp?(name.to_s)
        end
        return nil unless found

        [ScopedPolicy.typographic_family(found), ScopedPolicy.typographic_style(found)]
      end

      def axes(family, style)
        row = self.face(family, ScopedPolicy.base_style(style))[:face]
        Array(row[:axis_facts]).map { |a| ScopedPolicy.normalize_axis(a) }
      end

      def substitute_family(family)
        original_missing = !has_family?(family)
        chosen = Discovery.substitute_candidates(family).filter_map do |name|
          canonical_family(name)
        end.first
        chosen ||= FALLBACK_FAMILY
        { family: chosen, original: family.to_s, original_missing: original_missing }
      end

      def replacement_face(family, style, characters, coverage = [])
        chars = characters.to_s.chars
        best = self.face(family, style)[:face]
        count = lambda do |row|
          chars.count do |c|
            c.match?(/\s/) || c.match?(/[[:cntrl:]]/) || ScopedPolicy.covers?(coverage, row, c)
          end
        end
        score = count.call(best)
        candidates = if chars.any? { |c| ("\u0600".."\u08ff").cover?(c) }
                       %w[Amiri Noto\ Naskh\ Arabic Al\ Bayan Damascus Geeza\ Pro Arial]
                     elsif chars.any? { |c| ("\u3400".."\u9fff").cover?(c) }
                       ["Songti SC", "Kaiti SC", "Noto Serif CJK SC", "PingFang SC", "Noto Sans CJK SC"]
                     else
                       ["Source Serif 4", "Source Sans 3", "Inter"]
                     end
        candidates.each do |candidate|
          break if score == chars.length
          next unless has_family?(candidate)

          row = self.face(candidate, style)[:face]
          next_score = count.call(row)
          if next_score > score
            best = row
            score = next_score
          end
        end
        ScopedPolicy.normalize_row(best)
      end

      def families
        v = all_faces.map { |f| ScopedPolicy.typographic_family(f) }
        v.sort_by!(&:downcase)
        v.uniq { |name| name.downcase }
      end

      def family_infos
        out = []
        seen = {}
        all_faces.each do |f|
          family = ScopedPolicy.typographic_family(f)
          key = family.downcase
          next if seen[key]

          seen[key] = true
          out << {
            family: family,
            group: ScopedPolicy.field(f, :group) || "western",
            native: ScopedPolicy.field(f, :native_name),
          }
        end
        out
      end

      def fallback_for(char, exclude, language, prefer_sans, coverage)
        chain = ScopedPolicy.cjk_chain(char, language, prefer_sans) ||
                ScopedPolicy.script_chain(char)
        if chain
          chain.each do |family|
            found = chain_face(family, char, exclude, coverage)
            return ScopedPolicy.normalize_row(found) if found
          end
        end
        found = loaded_fallback(char, exclude, coverage)
        ScopedPolicy.normalize_row(found)
      end

      def chain_face(family, char, exclude, coverage)
        excluded = lambda do |row|
          !exclude.nil? && ScopedPolicy.face_id(row) == [exclude[0].to_s, exclude[1]]
        end
        order = all_faces.select do |row|
          !excluded.call(row) && ScopedPolicy.typographic_family(row).casecmp?(family.to_s)
        end
        order = order.sort_by do |row|
          italic, weight = ScopedPolicy.face_traits(row)
          [italic ? 1 : 0, (weight - 400.0).abs.to_i]
        end
        order.find { |row| ScopedPolicy.covers?(coverage, row, char) }
      end

      def loaded_fallback(char, exclude, coverage)
        excluded = lambda do |row|
          !exclude.nil? && ScopedPolicy.face_id(row) == [exclude[0].to_s, exclude[1]]
        end
        order = (@faces + @own).reject { |row| excluded.call(row) }
        order = order.sort_by do |row|
          italic, weight = ScopedPolicy.face_traits(row)
          [ScopedPolicy.typographic_family(row).casecmp?(FALLBACK_FAMILY) ? 0 : 1,
           italic ? 1 : 0, (weight - 400.0).abs.to_i]
        end
        order.find { |row| ScopedPolicy.covers?(coverage, row, char) }
      end

      def generic_family(generic, os, service, sans_service)
        Discovery.generic_family(generic, os, service, sans_service) do |name|
          canonical_family(name)
        end
      end

      def find(family, style)
        style = style.to_s
        if style.include?("{")
          return find(family, ScopedPolicy.base_style(style))
        end

        if (spec = ScopedPolicy.indesign_optical_size(style))
          found = optical_size_instance(family, spec)
          return found if found
        end

        named = ->(f) { ScopedPolicy.typographic_family(f).casecmp?(family.to_s) }
        own_matches = @own.select(&named)
        kept = lambda do |f|
          own_matches.none? do |o|
            ScopedPolicy.norm(ScopedPolicy.typographic_style(o)) ==
              ScopedPolicy.norm(ScopedPolicy.typographic_style(f))
          end
        end
        cands = own_matches + @faces.select { |f| named.call(f) && kept.call(f) }
        by_wws = cands.empty?
        if by_wws
          aliased = ->(f) { ScopedPolicy.has_wws_family?(f, family) }
          own_matches = @own.select(&aliased)
          wws_style = lambda do |f|
            pair = ScopedPolicy.wws(f)
            ScopedPolicy.norm(pair ? pair[1] : ScopedPolicy.typographic_style(f))
          end
          kept = lambda do |f|
            own_matches.none? { |o| wws_style.call(o) == wws_style.call(f) }
          end
          cands = own_matches + @faces.select { |f| aliased.call(f) && kept.call(f) }
        end
        return nil if cands.empty?

        style_of = lambda do |f|
          if by_wws
            pair = ScopedPolicy.wws(f)
            ScopedPolicy.norm(pair ? pair[1] : ScopedPolicy.typographic_style(f))
          else
            ScopedPolicy.norm(ScopedPolicy.typographic_style(f))
          end
        end
        ns = ScopedPolicy.norm(style)
        found = cands.find { |f| style_of.call(f) == ns }
        if found.nil?
          alias_allowed = !style.include?("{") && ScopedPolicy.indesign_optical_size(style).nil?
          found = cands.find do |f|
            alias_allowed && ScopedPolicy.style_known_as(f)[1..].any? { |a| ScopedPolicy.norm(a) == ns }
          end
        end
        found ||= cands.find { |f| special_style_match?(f, family, style) }
        return found if found

        target_weight = ScopedPolicy.style_weight(style)
        target_italic = ScopedPolicy.style_italic(style)
        cands.min_by do |f|
          italic, weight = ScopedPolicy.face_traits(f)
          (weight - target_weight).abs + (italic == target_italic ? 0.0 : 1000.0)
        end
      end

      def optical_size_instance(family, spec)
        wanted = ScopedPolicy.base_style(spec)
        return nil if ScopedPolicy.indesign_optical_size(wanted)

        base = find(family, wanted)
        return nil unless base

        has_opsz = Array(ScopedPolicy.field(base, :axis_facts)).any? { |a| (a[:tag] || a["tag"]).to_s == "opsz" } ||
                   Array(ScopedPolicy.field(base, :variable_axes)).map(&:to_s).include?("opsz")
        by_wws = !ScopedPolicy.typographic_family(base).casecmp?(family.to_s) &&
                 ScopedPolicy.has_wws_family?(base, family)
        wws = ScopedPolicy.wws(base)
        base_name = if by_wws
                      wws ? wws[1] : ScopedPolicy.typographic_style(base)
                    else
                      ScopedPolicy.typographic_style(base)
                    end
        b = ScopedPolicy.norm(base_name)
        w = ScopedPolicy.norm(wanted)
        return nil if w.empty?

        is_optical_size = lambda do |q|
          while !q.empty?
            rest = OPTICAL_SIZES.find { |x| q.start_with?(x) }
            return false unless rest

            q = q[rest.length..]
          end
          true
        end
        prefix = b.end_with?(w) ? b[0...(b.length - w.length)] : nil
        qualified = !prefix.nil? && !prefix.empty? && is_optical_size.call(prefix) &&
                    ScopedPolicy.style_weight(base_name) == ScopedPolicy.style_weight(wanted) &&
                    ScopedPolicy.style_italic(base_name) == ScopedPolicy.style_italic(wanted)
        return nil if !has_opsz || !(b == w || qualified)

        base
      end
    end
  end
end
