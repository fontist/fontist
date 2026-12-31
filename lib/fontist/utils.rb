module Fontist
  module Utils
    autoload :Cache, "#{__dir__}/utils/cache"
    autoload :CurlDownloader, "#{__dir__}/utils/curl_downloader"
    autoload :Downloader, "#{__dir__}/utils/downloader"
    autoload :FileMagic, "#{__dir__}/utils/file_magic"
    autoload :FileOps, "#{__dir__}/utils/file_ops"
    autoload :GitHubClient, "#{__dir__}/utils/github_client"
    autoload :GitHubUrl, "#{__dir__}/utils/github_url"
    autoload :Locking, "#{__dir__}/utils/locking"
    autoload :Omnizip, "#{__dir__}/utils/omnizip"
    autoload :RequestUrl, "#{__dir__}/utils/request_url"
    autoload :SafeFilename, "#{__dir__}/utils/safe_filename"
    autoload :System, "#{__dir__}/utils/system"
    autoload :UI, "#{__dir__}/utils/ui"
    autoload :UserAgent, "#{__dir__}/utils/user_agent"

    # Converts a glob pattern to case-insensitive by replacing each
    # alphabetic character with a character class [aA]
    #
    # This is needed because File::FNM_CASEFOLD is ignored on case-sensitive
    # filesystems (Linux) as of Ruby 3.1+
    #
    # @param pattern [String] Original glob pattern (e.g., "*.ttf")
    # @return [String] Case-insensitive pattern (e.g., "*.[tT][tT][fF]")
    #
    # @example
    #   case_insensitive_glob("*.ttf")
    #   # => "*.[tT][tT][fF]"
    #
    #   case_insensitive_glob("*.{ttf,otf}")
    #   # => "*.[tT][tT][fF]" (note: doesn't handle braces, use multiple calls)
    def self.case_insensitive_glob(pattern)
      result = +""
      pattern.each_char do |char|
        result << if char.downcase == char.upcase
                    # Non-alphabetic (numbers, punctuation) - keep as-is
                    char
                  else
                    # Alphabetic character - create character class
                    "[#{char.downcase}#{char.upcase}]"
                  end
      end
      result
    end

    # Returns array of case-insensitive glob patterns for font file extensions
    #
    # Generates patterns that match font files regardless of extension case.
    # On case-insensitive filesystems (Windows, macOS), uses simple lowercase patterns.
    # On case-sensitive filesystems (Linux), uses character class patterns like [tT][tT][fF].
    #
    # @param prefix [String] Path prefix (e.g., "/fonts/**")
    # @return [Array<String>] Array of patterns for each font extension
    #
    # @example Linux (case-sensitive)
    #   font_file_patterns("/fonts/**")
    #   # => [
    #   #   "/fonts/**/*.[tT][tT][fF]",
    #   #   "/fonts/**/*.[oO][tT][fF]",
    #   #   "/fonts/**/*.[tT][tT][cC]",
    #   #   "/fonts/**/*.[o O][tT][cC]"
    #   # ]
    #
    # @example Windows/macOS (case-insensitive)
    #   font_file_patterns("/fonts/**")
    #   # => [
    #   #   "/fonts/**/*.ttf",
    #   #   "/fonts/**/*.otf",
    #   #   "/fonts/**/*.ttc",
    #   #   "/fonts/**/*.otc"
    #   # ]
    def self.font_file_patterns(prefix)
      extensions = %w[ttf otf ttc otc woff woff2]

      # On case-insensitive filesystems (Windows, macOS), use simple patterns
      # On case-sensitive filesystems (Linux), use character class patterns
      if %i[windows macos].include?(Fontist::Utils::System.user_os)
        # Case-insensitive filesystem - simple patterns work fine
        extensions.map { |ext| File.join(prefix, "*.#{ext}") }
      else
        # Case-sensitive filesystem (Linux) - use character classes
        extensions.map do |ext|
          File.join(prefix, "*#{case_insensitive_glob(".#{ext}")}")
        end
      end
    end
  end
end
