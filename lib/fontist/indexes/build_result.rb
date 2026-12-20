# frozen_string_literal: true

module Fontist
  module Indexes
    # One formula file the index builder could not read.
    UnreadableEntry = Struct.new(:path, :message, keyword_init: true)

    # The three formula indexes built from the formula files: each a map of
    # key => relative formula paths, plus the files that could not be read.
    #
    # Returned by Fontist::Native.build_indexes on the Rust tier.
    class BuildResult
      attr_reader :default_family, :preferred_family, :filename, :unreadable

      # @param default_family [Hash] key => [relative path, ...]
      # @param preferred_family [Hash] key => [relative path, ...]
      # @param filename [Hash] key => [relative path, ...]
      # @param unreadable [Array<UnreadableEntry, Array>] `[path, message]` rows
      def initialize(default_family: {}, preferred_family: {},
                     filename: {}, unreadable: [])
        @default_family = default_family
        @preferred_family = preferred_family
        @filename = filename
        @unreadable = unreadable.map do |entry|
          next entry if entry.is_a?(UnreadableEntry)

          UnreadableEntry.new(path: entry[0], message: entry[1])
        end
      end
    end
  end
end
