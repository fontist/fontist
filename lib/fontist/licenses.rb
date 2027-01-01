# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
module Fontist
  # License, RFN (Reserved Font Name) and OS/2 fsType embedding helpers
  # shared by lockfiles, SBOMs, policies and attribution notices.
  module Licenses
    # OS/2 fsType bits mapped to the restriction labels Fontist records on
    # formula styles (see Fontist::Embedding and Fontist::Restrictions).
    EMBEDDING_BITS = RactorSupport.deep_freeze(
      {
        Restrictions::RESTRICTED_LICENSE => 0x0002,
        Restrictions::PREVIEW_PRINT => 0x0004,
        Restrictions::EDITABLE => 0x0008,
        Restrictions::NO_SUBSETTING => 0x0100,
        Restrictions::BITMAP_ONLY => 0x0200,
      },
    )

    RFN_SPECIFIED = "rfn".freeze
    RFN_NOT_SPECIFIED = "no-rfn".freeze
    RFN_MIXED = "mixed".freeze
    RFN_UNSPECIFIED = "unspecified".freeze

    LICENSE_CATEGORIES = RactorSupport.deep_freeze(%w[open proprietary unknown])
    RFN_VALUES = RactorSupport.deep_freeze(
      [RFN_SPECIFIED, RFN_NOT_SPECIFIED, RFN_MIXED, RFN_UNSPECIFIED],
    )

    class << self
      # Normalize a restriction label: "restricted_license" and
      # "restricted-license" both address the same OS/2 fsType bit.
      def canonical_embedding_label(label)
        name = label.to_s.strip.downcase.tr("_", "-")
        return name if EMBEDDING_BITS.key?(name)

        EMBEDDING_BITS.keys.find do |key|
          key.tr("-", "") == name.tr("-", "")
        end ||
          name
      end

      def embedding_bit(label)
        EMBEDDING_BITS[canonical_embedding_label(label)]
      end

      # Decode a numeric or symbolic fsType value to an integer.
      # Accepts an integer, "0x0002", "2", or an embedding label
      # ("restricted-license"); "installable" maps to 0.
      def parse_fs_type(value)
        return value if value.is_a?(Integer)

        text = value.to_s.strip
        return 0 if text.casecmp?("installable") || text.casecmp?("none")

        if text.match?(/\A0x[0-9a-f]+\z/i)
          text.to_i(16)
        elsif text.match?(/\A\d+\z/)
          text.to_i
        else
          embedding_bit(text) || 0
        end
      end

      # Combine restriction labels into the numeric OS/2 fsType value.
      def fs_type_from_embedding(labels)
        Array(labels).reduce(0) do |bits, label|
          bits | (embedding_bit(label) || 0)
        end
      end

      # Decode an OS/2 fsType value into canonical restriction labels.
      def embedding_labels(fs_type)
        Fontist::Embedding.restrictions(parse_fs_type(fs_type))
      end

      # RFN flag carried by an SPDX license expression. OFL identifiers carry
      # the "-RFN" or "-no-RFN" suffix; expressions without either (MIT,
      # Apache-2.0) are "unspecified", an expression carrying both is "mixed".
      def rfn_flag(spdx_license)
        tokens = spdx_license.to_s.scan(/[A-Za-z0-9.+-]+/)
        with_no_rfn = tokens.any? { |t| t.match?(/-no-rfn\z/i) }
        with_rfn = tokens.any? do |t|
          t.match?(/-rfn\z/i) && !t.match?(/-no-rfn\z/i)
        end

        case [with_rfn, with_no_rfn]
        when [true, true] then RFN_MIXED
        when [true, false] then RFN_SPECIFIED
        when [false, true] then RFN_NOT_SPECIFIED
        else RFN_UNSPECIFIED
        end
      end

      def license_category(formula)
        formula.license_type.to_s
      end

      def spdx_license(formula)
        value = formula.spdx_license.to_s.strip
        value.empty? ? nil : value
      end

      def rfn_flag_for(formula)
        rfn_flag(formula.spdx_license)
      end

      # True when an SPDX license expression matches a selector. Selectors
      # may be exact identifiers (case-insensitive), shell-style globs
      # ("OFL-1.1*"), or the suffix-less base of an OFL identifier
      # ("OFL-1.1" matches both "OFL-1.1-RFN" and "OFL-1.1-no-RFN").
      def spdx_match?(expression, selector)
        text = expression.to_s.strip.downcase
        pattern = selector.to_s.strip.downcase
        return false if text.empty? || pattern.empty?
        return true if pattern == "*"
        return true if text == pattern
        return true if pattern.include?("*") &&
          File.fnmatch?(pattern, text, File::FNM_CASEFOLD)

        tokens(text).any? do |token|
          token == pattern ||
            File.fnmatch?(pattern, token, File::FNM_CASEFOLD) ||
            (base_spdx(pattern) == pattern &&
              base_spdx(token) == pattern)
        end
      end

      # Whether a license record describes the SIL Open Font License.
      def ofl_license?(spdx_license: nil, license_url: nil, text: nil)
        return true if spdx_license.to_s.match?(/\bOFL\b/i)
        return true if license_url.to_s.match?(/OFL|openfontlicense/i)
        return true if text.to_s.match?(/Open Font License/i)

        false
      end

      def ofl_formula?(formula)
        ofl_license?(spdx_license: formula.spdx_license,
                     license_url: formula.license_url,
                     text: formula.license)
      end

      def ofl_lockfile_formula?(formula)
        ofl_license?(spdx_license: formula.spdx_license,
                     license_url: formula.license_url,
                     text: formula.license_text)
      end

      private

      def tokens(expression)
        expression.split(/\s+(?:OR|AND|WITH)\s+|\s*\(|\s*\)/i)
          .map(&:strip).reject(&:empty?)
      end

      def base_spdx(identifier)
        identifier.sub(/-no-rfn\z/i, "").sub(/-rfn\z/i, "")
      end
    end
  end
end

# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
