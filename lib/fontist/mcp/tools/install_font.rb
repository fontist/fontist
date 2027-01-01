module Fontist
  module Mcp
    # Installs a font non-interactively. Formulas that require accepting a
    # license fail with "license_required" until the caller passes
    # accept_licenses: true; the server's "open" policy only selects
    # open-licensed formulas.
    class InstallFont < Tool
      tool_name "install_font"
      tool_description(
        "Install a font by family/formula name. Non-interactive: a formula " \
        "requiring license acceptance fails with error code " \
        "\"license_required\" unless accept_licenses is true. The server " \
        "license policy (any|open) is enforced. Returns installed paths.",
      )
      hints(
        "readOnlyHint" => false,
        "destructiveHint" => false,
        "idempotentHint" => true,
        "openWorldHint" => true,
      )
      schema(
        "type" => "object",
        "properties" => {
          "name" => {
            "type" => "string",
            "minLength" => 1,
            "description" => "Font family or formula name to install",
          },
          "accept_licenses" => {
            "type" => "boolean",
            "default" => false,
            "description" => "Explicit consent to the formula's license " \
                             "terms; required when the formula needs " \
                             "license acceptance",
          },
          "license" => {
            "type" => "string",
            "description" => "Only use formulas matching this license: " \
                             "open, proprietary, or an SPDX identifier",
          },
          "format" => {
            "type" => "string",
            "description" => "Font format to install (ttf, otf, woff, woff2)",
          },
          "location" => {
            "type" => "string",
            "enum" => %w[fontist user system],
            "description" => "Install location (default: fontist)",
          },
          "allow_restricted" => {
            "type" => "boolean",
            "description" => "Allow restricted formulas when unrestricted " \
                             "ones exist",
          },
        },
        "required" => ["name"],
        "additionalProperties" => false,
      )

      def initialize(policy: "any")
        super()
        @policy = policy.to_s
      end

      # rubocop:disable-next Metrics/AbcSize, Metrics/MethodLength
      def perform(arguments)
        name = arguments.fetch("name").strip
        raise InvalidArgumentsError, "arguments.name must not be empty" if
          name.empty?

        consent = arguments.fetch("accept_licenses", false)
        license = arguments["license"]
        enforce_policy!(name, license)
        paths = install(name, arguments, consent, license)
        result(name, paths, consent)
      rescue Errors::LicensingError => e
        raise licensing_error(name, consent, e)
      rescue Errors::LicenseNotAvailableError => e
        raise license_not_available(name, e)
      end

      private

      def result(name, paths, consent)
        {
          "name" => name,
          "paths" => Array(paths).map(&:to_s).sort,
          "license_policy" => @policy,
          "license_accepted" => consent,
        }
      end

      def license_not_available(name, error)
        ToolError.new(
          "license_not_available", error.message,
          details: { "formulas" => formula_license_details(name) }
        )
      end

      def install(name, arguments, consent, license)
        Fontist::Font.install(name,
                              install_options(arguments, consent, license))
      end

      def install_options(arguments, consent, license)
        options = {
          confirmation: consent ? "yes" : "no",
          hide_licenses: true,
          no_progress: true,
        }
        effective = license || (@policy == "open" ? "open" : nil)
        options[:license] = effective if effective
        merge_install_options!(options, arguments)
      end

      # rubocop:disable-next Metrics/MethodLength
      def merge_install_options!(options, arguments)
        options[:format] = arguments["format"] if arguments["format"]
        if arguments["location"]
          options[:location] =
            arguments["location"].to_sym
        end
        if arguments.key?("allow_restricted")
          options[:allow_restricted] = arguments["allow_restricted"]
        end
        options
      end

      # The open policy only ever selects open-licensed formulas. Without an
      # explicit license selector "open" is passed to Font.install; with
      # one, every formula the selector can reach must be open-licensed.
      def enforce_policy!(name, license)
        return if @policy != "open"

        formulas = matching_formulas(name)
        return if formulas.empty?

        if license.nil?
          enforce_open_only!(name, formulas)
        else
          enforce_selector_open!(name, formulas, license)
        end
      end

      def enforce_open_only!(name, formulas)
        return if formulas.any?(&:open_licensed?)

        deny_policy!(name, formulas)
      end

      def enforce_selector_open!(name, formulas, license)
        matches = formulas.select do |formula|
          formula.matches_license?(license)
        end
        return if matches.empty? || matches.all?(&:open_licensed?)

        deny_policy!(name, matches, license)
      end

      def deny_policy!(name, formulas, license = nil)
        detail = license ? " with license '#{license}'" : ""
        message = "License policy 'open' does not allow installing " \
                  "'#{name}'#{detail}: no open-licensed formula is " \
                  "available for this request."
        raise ToolError.new("license_policy_denied", message,
                            details: policy_details(formulas))
      end

      def policy_details(formulas)
        available = formulas.map do |formula|
          { "formula" => formula.key.to_s, "license" => formula.license_label }
        end
        {
          "policy" => "open",
          "available" => available.sort_by { |entry| entry["formula"] },
        }
      end

      def licensing_error(name, consent, exception)
        code = consent ? "license_denied" : "license_required"
        message = if consent
                    denied_message(name,
                                   exception)
                  else
                    required_message(name)
                  end
        ToolError.new(code, message,
                      details: { "formulas" => formula_license_details(name) })
      end

      def denied_message(name, exception)
        "License acceptance was given but installation of '#{name}' was " \
          "refused: #{describe_error(exception)}"
      end

      def required_message(name)
        "Font '#{name}' requires accepting its license before installation. " \
          "Review the formula licenses in details.formulas, then call " \
          "install_font again with accept_licenses: true."
      end

      def describe_error(exception)
        text = exception.message.to_s
        return "licensing refused" if text.empty? ||
          text.start_with?("Fontist::Errors::")

        text
      end

      def matching_formulas(name)
        Formula.find_many(name)
      rescue Errors::GeneralError
        []
      end

      def formula_license_details(name)
        matching_formulas(name).map { |formula| license_entry(formula) }
          .sort_by { |entry| entry["formula"] }
      end

      def license_entry(formula)
        {
          "formula" => formula.key.to_s,
          "license" => formula.license_label,
          "license_type" => formula.license_type.to_s,
          "restricted" => formula.restricted?,
        }
      end
    end
  end
end
