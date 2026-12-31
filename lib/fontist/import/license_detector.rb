module Fontist
  module Import
    # Conservative detector for open licenses in font archives, used by
    # importers whose catalogue APIs do not expose license metadata
    # (fontist/fontist#110).
    module LicenseDetector
      PATTERNS = [
        ["OFL-1.1",
         /SIL Open Font License|Open Font License|scripts\.sil\.org\/OFL/i],
        ["Apache-2.0", /Apache License,?\s+Version 2\.0/i],
        ["MIT",
         /Permission is hereby granted, free of charge, to any person obtaining a copy/i],
        ["Unlicense",
         /free and unencumbered software released into the public domain/i],
        ["CC0-1.0", /CC0 1\.0|Creative Commons Zero/i],
        ["CC-BY-4.0", /Creative Commons Attribution 4\.0/i],
        ["GPL-3.0", /GNU General Public License.*version 3/i],
        ["GPL-2.0", /GNU General Public License.*version 2/i],
        ["LGPL-2.1", /GNU Lesser General Public License/i],
        ["BSD-3-Clause",
         /Neither the name of.*nor the names of its contributors/i],
      ].freeze

      # @param text [String] license file contents
      # @return [String, nil] SPDX identifier, or nil when not recognized
      def self.detect(text)
        source = text.to_s
        return nil if source.empty?

        PATTERNS.each do |identifier, pattern|
          return identifier if source.match?(pattern)
        end
        nil
      end
    end
  end
end
