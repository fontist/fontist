require "thor"

module Fontist
  module Utils
    class UI < Thor
      ALL_LEVELS = %i[debug info warn error fatal unknown].freeze

      def self.level=(level)
        unless ALL_LEVELS.include?(level)
          raise Errors::GeneralError,
                "Unknown log level: #{level.inspect}. " \
                "Supported levels are #{ALL_LEVELS.map(&:inspect).join(', ')}."
        end

        Fontist.context.set_setting(:ui_level, level)
      end

      def self.level
        Fontist.context.setting(:ui_level) { env_level || default_level }
      end

      def self.env_level
        ENV["FONTIST_LOG"]&.to_sym
      end

      def self.debug?
        log_levels.include?(:debug)
      end

      def self.default_level
        :fatal
      end

      def self.success(message)
        new.say(message, :green) if log_levels.include?(:info)
      end

      # Errors go to stderr so that callers who redirect stdout — pipelines
      # that capture fontist YAML output into a file — never receive error
      # prose in place of data (metanorma/mn2pdf#466).
      def self.error(message)
        return unless log_levels.include?(:warn)

        $stderr.puts new.set_color(message, :red)
      end

      def self.warn(message)
        new.say(message, :yellow) if log_levels.include?(:warn)
      end

      def self.say(message)
        new.say(message) if log_levels.include?(:info)
      end

      def self.ask(message, options = {})
        new.ask(message, options)
      rescue Errno::EBADF
        say(<<~MSG.chomp)
          ERROR: Fontist is unable to obtain agreement without an interactive prompt.
          Please provide explicit agreement at execution or re-run Fontist with an interactive prompt.
        MSG
        "error"
      end

      def self.yes?(message)
        new.yes?(message)
      rescue Errno::EBADF
        say(<<~MSG.chomp)
          ERROR: Fontist is unable to obtain agreement without an interactive prompt.
          Please provide explicit agreement at execution or re-run Fontist with an interactive prompt.
        MSG
        false
      end

      def self.print(message)
        super if log_levels.include?(:info)
      end

      def self.debug(message)
        new.say(message) if debug?
      end

      def self.log_levels
        levels = Fontist.context.local_fetch(:ui_log_levels) { {} }
        levels[level] ||= ALL_LEVELS.drop_while { |l| l != level }
      end
    end
  end
end
