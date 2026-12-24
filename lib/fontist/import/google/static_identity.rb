module Fontist
  module Import
    module Google
      # The identity a Google static is served under, reconciled against
      # the name tables it carries. Upstream builds some statics with
      # another cut's names while the served bytes are the variant the API
      # lists (Blinker v13's Light ships ExtraLight's family and
      # PostScript names at OS/2 300); left alone, two styles collide on
      # one family and type and the fabricated declarations cannot be
      # resolved (fontist/fontist#612).
      #
      # The file's names are trusted when they agree with the weight the
      # file was built at (its OS/2). A misbuilt static fails that, and
      # the rewrite applies only when the API variant agrees with the
      # built weight too: Work Sans ExtraLight (OS/2 250, variant 200)
      # disagrees on both counts that matter and stays as served.
      class StaticIdentity
        WEIGHT_LABELS = Fontist::RactorSupport.deep_freeze(
          {
            100 => "Thin",
            200 => "ExtraLight",
            300 => "Light",
            400 => "Regular",
            500 => "Medium",
            600 => "SemiBold",
            700 => "Bold",
            800 => "ExtraBold",
            900 => "Black",
          },
        )

        # { weight:, italic: }, or nil for a variant the API does not
        # spell that way ("100italic", "regular", "italic", "700").
        def self.parse_variant(variant)
          text = variant.to_s
          italic = text.end_with?("italic")
          weight_text = text.delete_suffix("italic")
          weight = case weight_text
                   when "" then italic ? 400 : nil
                   when "regular" then 400
                   else weight_text.to_i.then { |w| w.positive? ? w : nil }
                   end
          weight ? { weight: weight, italic: italic } : nil
        end

        # The fields to override on the style the file's names produced,
        # or nil when the names can be trusted. The names are trusted when
        # they agree with the weight the file was built at (its OS/2); a
        # misbuilt static fails that and is rewritten to the API variant's
        # identity, which must agree with the built weight for the rewrite
        # to apply.
        def self.overrides(api_family:, variant:, metadata:)
          cut = parse_variant(variant)
          return unless cut

          implied = Weights.canonical_for(
            "#{metadata.family_name} #{metadata.subfamily_name}",
          )
          return if implied.nil? || implied == metadata.weight
          return if cut[:weight] != metadata.weight

          new(api_family, cut[:weight], cut[:italic]).overrides
        end

        def initialize(api_family, weight, italic)
          @api_family = api_family
          @weight = weight
          @italic = italic
        end

        def overrides
          { family_name: family_name, type: style, full_name: full_name,
            post_script_name: post_script_name,
            preferred_family_name: api_family, preferred_type: preferred_type }
        end

        private

        attr_reader :api_family, :weight, :italic

        def label
          WEIGHT_LABELS[weight]
        end

        def family_name
          named_family? ? "#{api_family} #{label}" : api_family
        end

        def style
          italic ? base_italic : base_style
        end

        def base_style
          return "Regular" if named_family?

          WEIGHT_LABELS[weight]
        end

        def base_italic
          return "Italic" if named_family?

          "#{WEIGHT_LABELS[weight]} Italic"
        end

        def preferred_type
          if named_family?
            label + (italic ? " Italic" : "")
          else
            style
          end
        end

        # 400 and 700 are RIBBI weights: the family stays the base name and
        # the weight lives in the subfamily. Every other weight becomes its
        # own family whose subfamily reads Regular.
        def named_family?
          ![400, 700].include?(weight)
        end

        def full_name
          style == "Regular" ? family_name : "#{family_name} #{style}"
        end

        def post_script_name
          ps_style = if named_family?
                       italic ? "#{label}Italic" : label
                     else
                       style.delete(" ")
                     end

          "#{api_family.delete(' ')}-#{ps_style}"
        end
      end
    end
  end
end
