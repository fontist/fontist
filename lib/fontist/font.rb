require_relative "format_spec"

module Fontist
  class Font
    def initialize(options = {})
      @name = options[:name]
      @confirmation = options[:confirmation]
      @hide_licenses = options[:hide_licenses]
      @no_progress = options[:no_progress] || false
      @force = options[:force] || false
      @version = options[:version]
      @smallest = options[:smallest]
      @newest = options[:newest]
      @size_limit = options[:size_limit]
      @by_formula = options[:formula]
      @update_fontconfig = options[:update_fontconfig]
      @install_location = options[:location] || options[:install_location]
      @license = options[:license]
      @choose_formula = options[:choose_formula]

      # Accept FormatSpec or create from options
      @format_spec = options[:format_spec] || FormatSpec.from_options(options)

      validate_location_parameter!
      check_or_create_fontist_path!
    end

    def self.all(context: nil)
      Fontist.with_context(context) { new.all }
    end

    def self.find(name, context: nil)
      Fontist.with_context(context) { new(name: name).find }
    end

    # Web-ready CSS for a font family (see Fontist::Css).
    #
    # Asks the same question as `fontist css`: for a Google family,
    # Font.css_url returns its Google Fonts CSS2 URL and Font.css_link the
    # matching <link> tag. The older Fontist::Css.url / Css.link spellings
    # remain available.
    def self.css_url(family, styles: nil, display: "swap")
      Fontist::Css.url(family, styles: styles, display: display)
    end

    def self.css_link(family, styles: nil, display: "swap")
      Fontist::Css.link(family, styles: styles, display: display)
    end

    # Numeric weight resolution for an installed family
    # (fontist/fontist#575). Returns one entry per located style:
    #   [{ family:, style:, path:, weight: }]
    # where weight resolves as declared formula `weight:` (Layer 2),
    # then the file's OS/2.usWeightClass (Tier 1), then the canonical CSS
    # name mapping (Tier 2), then nil. Entries whose weight cannot be
    # established are omitted.
    def self.weights_for(family_name, context: nil)
      Fontist.with_context(context) do
        new(name: family_name).weights_for
      end
    end

    def self.install(name, options = {})
      context = options.delete(:context)
      Fontist.with_context(context) do
        Fontist::RactorSupport.assert_main_ractor!("Fontist font installation")
        new(options.merge(name: name)).install
      end
    end

    def self.install_many(names, options = {})
      context = options.delete(:context)
      Fontist.with_context(context) do
        successes = []
        failures = []

        names.each do |name|
          install(name, options)
          successes << name
        rescue Fontist::Errors::GeneralError => e
          failures << { font: name, error: e }
        end

        { successes: successes, failures: failures }
      end
    end

    def self.uninstall(name, context: nil)
      Fontist.with_context(context) do
        Fontist::RactorSupport.assert_main_ractor!("Fontist font installation")
        new(name: name).uninstall
      end
    end

    def self.status(name, context: nil)
      Fontist.with_context(context) { new(name: name).status }
    end

    def self.list(name, context: nil)
      Fontist.with_context(context) { new(name: name).list }
    end

    def find
      find_system_font || downloadable_font || manual_font ||
        raise_non_supported_font
    end

    def install
      Fontist::RactorSupport.assert_main_ractor!("Fontist font installation")
      return install_formula if @by_formula

      (find_installable_font unless @force || weight_missing_locally?) ||
        download_font || manual_font || raise_non_supported_font
    end

    def uninstall
      Fontist::RactorSupport.assert_main_ractor!("Fontist font installation")
      uninstall_font || downloadable_font || manual_font ||
        raise_non_supported_font
    end

    def status
      return installed_paths unless @name

      find_system_font || downloadable_font || manual_font ||
        raise_non_supported_font
    end

    def list
      return all_list unless @name

      font_list || raise_non_supported_font
    end

    # Stays public: the class method above reaches it through an instance.
    #
    # A variable file is not a cut: it spans the weights, and reporting its
    # default instance as a 400 cut lets weight-based selection pick it
    # (fontist/fontist#591). Only static files are reported. A cut instanced
    # at a weight is named by its own family ("Work Sans SemiBold") and is
    # reached through its typographic family, with the weight its file
    # carries — a formula's `weight:` describes the style it declares, not
    # this cut.
    def weights_for
      weights_entries
        .uniq { |entry| [entry.path, entry.collection_index] }
        .reject(&:variable_font).filter_map do |entry|
          weight = entry_weight(entry)
          next unless weight

          { family: entry.family_name, style: style_label(entry),
            path: entry.path, weight: weight }
        end
    end

    # A family's cuts come from three lookups: the family's own index
    # entries, the cuts whose typographic family is the requested one, and
    # the weight instances a width-combined family carries under its own
    # RIBBI families (fontist/fontist#607).
    def weights_entries
      Fontist::SystemFont.find_styles(name).to_a +
        Fontist::SystemFont.typographic_family_cuts(name) +
        Fontist::SystemFont.sibling_family_cuts(name)
    end

    # A folded cut reports the weight its file carries; a plain style
    # resolves through the declaration layer first (fontist/fontist#575).
    def entry_weight(entry)
      if weight_folded_into_family?(entry)
        Weights.file_weight(entry.path,
                            font_index: entry.collection_index) ||
          Weights.canonical_for(style_label(entry))
      else
        Weights.resolve(entry.type, declared.for(entry.family_name, entry.type),
                        entry.path, font_index: entry.collection_index)
      end
    end

    def declared
      @declared ||= declared_weights_by_family_and_type
    end

    def all
      all_formulas.map(&:fonts).flatten
    end

    private

    attr_reader :name

    def validate_location_parameter!
      return unless @install_location
      return if @install_location.is_a?(Symbol)

      raise ArgumentError,
            "location must be a Symbol (e.g., :fontist, :user, :system), got #{@install_location.class}"
    end

    def find_system_font
      paths = Fontist::SystemFont.find(name)
      unless paths
        Fontist.ui.say(%(Font "#{name}" not found locally.))
        return
      end

      print_paths(paths)
      paths # Return paths after printing
    end

    # Install-time lookup under the static default: a variable font already
    # on disk does not satisfy a plain request when the formula offers
    # static files, so stale variable installs from older fontist versions
    # cannot shadow the statics forever (fontist/fontist#556).
    def find_installable_font
      paths = Fontist::SystemFont.find(name)
      unless paths
        Fontist.ui.say(%(Font "#{name}" not found locally.))
        return
      end
      return if static_variant_shadowed_locally?

      print_paths(paths)
      paths
    end

    def static_variant_shadowed_locally?
      return false if @format_spec&.variable_requested?
      return false if @format_spec&.all_variants
      return false unless static_variant_locally?

      Formula.offers_static_variant?(name)
    end

    def static_variant_locally?
      located = Fontist::SystemFont.find_styles(name)
      return false if located.nil? || located.empty?

      located.any?(&:variable_font) &&
        located.none? { |style| !style.variable_font }
    end

    # A weight the RIBBI scheme cannot name as a subfamily ("SemiBold") is
    # folded into the family name ("Work Sans SemiBold" / "Regular").
    def weight_folded_into_family?(entry)
      entry.preferred_family_name &&
        !entry.preferred_family_name.casecmp?(entry.family_name.to_s)
    end

    def style_label(entry)
      if weight_folded_into_family?(entry) && entry.preferred_subfamily_name
        entry.preferred_subfamily_name
      else
        entry.type
      end
    end

    # A weights request is satisfied by cuts the formula may not ship: while
    # one is still missing the install must reach the installer, which
    # instances it, instead of returning the statics already on disk.
    def weight_missing_locally?
      requested = Array(@format_spec&.weights).map(&:to_i)
      return false if requested.empty?

      (requested - weights_for.map { |cut| cut[:weight] }).any?
    end

    # A declaration belongs to the style that made it. The families of one
    # formula share style types ("Regular", "Italic"), so a type alone would
    # let a named-instance family's weight answer for the base family
    # (fontist/formulas#327).
    def declared_weights_by_family_and_type
      formula = Formula.find_by_key_or_name(name)
      return DeclaredWeights.new unless formula
      if Fontist::Native.available?
        return Fontist::Native.declared_weights_from_yaml(formula.source.to_s)
      end

      DeclaredWeights.new(
        formula.all_fonts.flat_map(&:styles).select(&:weight)
          .map { |style| [style.family_name, style.type, style.weight] },
      )
    end

    def print_paths(paths)
      Fontist.ui.say("Fonts found at:")
      paths.each do |path|
        font_path = FontPath.new(path)
        Fontist.ui.say(font_path.to_s)
      end
    end

    def check_or_create_fontist_path!
      unless Fontist.fonts_path.exist?
        require "fileutils"
        FileUtils.mkdir_p(Fontist.fonts_path)
      end
    end

    def install_formula
      download_formula || make_suggestions || raise_formula_not_found
    end

    def download_formula
      formula = Formula.find_by_key_or_name(@name)
      return unless formula
      return unless formula.downloadable?

      request_formula_installation(formula)
    end

    def make_suggestions
      return unless Fontist.interactive?

      suggestions = fuzzy_search_formulas
      return if suggestions.empty?

      choice = offer_to_choose(suggestions)
      return unless choice

      request_formula_installation(choice)
    end

    def fuzzy_search_formulas
      @formula_suggestion ||= FormulaSuggestion.new
      @formula_suggestion.find(@name)
    end

    def offer_to_choose(formulas)
      Fontist.ui.say("Formula '#{@name}' not found. Did you mean?")

      formulas.each_with_index do |formula, index|
        Fontist.ui.say("[#{index}] #{formula.name}")
      end

      choice = Fontist.ui.ask("Please type number or " \
                              "press ENTER to skip installation:").chomp
      return unless choice.to_i.to_s == choice

      formulas[choice.to_i]
    end

    def raise_formula_not_found
      raise Errors::FormulaNotFoundError.new(@name)
    end

    def font_installer(formula)
      options = {
        no_progress: @no_progress,
        location: @install_location,
        format_spec: @format_spec,
        confirmation: @confirmation,
      }

      if @by_formula
        FontInstaller.new(formula, **options)
      else
        FontInstaller.new(formula, font_name: @name, **options)
      end
    end

    def sufficient_formulas
      @sufficient_formulas ||=
        FormulaPicker.new(@name,
                          size_limit: @size_limit,
                          version: @version,
                          smallest: @smallest,
                          newest: @newest,
                          format_spec: @format_spec,
                          license: @license)
          .call(choose_formula_if_requested(downloadable_formulas))
    end

    def choose_formula_if_requested(formulas)
      return formulas unless @choose_formula && Fontist.interactive?

      candidates =
        if @license
          formulas.select { |f| f.matches_license?(@license) }
        else
          formulas
        end
      return formulas if candidates.size <= 1

      chosen = FormulaChoice.new(@name, candidates).call
      chosen ? [chosen] : formulas
    end

    def downloadable_formulas
      @downloadable_formulas ||= formulas.select(&:downloadable?)
    end

    def manual_formulas
      @manual_formulas ||= formulas.reject(&:downloadable?)
    end

    def formulas
      @formulas ||= Fontist::Formula.find_many(name)
        .select { |f| supported_formula?(f) }
    end

    def supported_formula?(formula)
      return true if formula.platforms.nil?

      formula.platforms.any? do |platform|
        Utils::System.match?(platform)
      end
    end

    def downloadable_font
      return if downloadable_formulas.empty?

      raise Fontist::Errors::MissingFontError.new(name)
    end

    def download_font
      return if sufficient_formulas.empty?

      paths = sufficient_formulas.flat_map do |formula|
        request_formula_installation(formula)
      end

      update_fontconfig

      paths
    end

    def request_formula_installation(formula)
      confirmation = check_and_confirm_required_license(formula)

      # Check and warn about system installation permissions
      installer = font_installer(formula)
      check_permission_warning(installer.location)

      paths = installer.install(confirmation: confirmation)

      if paths.nil? || paths.empty?
        Fontist.ui.error("Fonts not found in formula #{formula}")
        return
      end

      Fontist.ui.say("Fonts installed at:")
      paths.each do |path|
        Fontist.ui.say("- #{path}")
      end
    end

    def check_and_confirm_required_license(formula)
      return @confirmation unless formula.license_required?
      return @confirmation if formula.licensed_for_current_platform?

      show_license(formula) unless @hide_licenses
      return @confirmation if @confirmation&.casecmp?("yes")

      # Explicit rejection: raise immediately without interactive prompt
      if @confirmation&.casecmp?("no")
        raise Fontist::Errors::LicensingError.new(
          "Fontist will not download these fonts unless you accept the terms.",
        )
      end

      confirmation = ask_for_agreement
      if confirmation&.casecmp?("yes")
        @confirmation = "yes" # Persist acceptance to avoid re-prompting
        return confirmation
      end

      raise Fontist::Errors::LicensingError.new(
        "Fontist will not download these fonts unless you accept the terms.",
      )
    end

    def show_license(formula)
      Fontist.ui.say(license_agrement_message(formula))
    end

    def ask_for_agreement
      Fontist.ui.ask(
        "\nDo you accept all presented font licenses, and want Fontist " \
        "to download these fonts for you? => TYPE 'yes' to continue, " \
        "or press ENTER to cancel:",
      )
    end

    def license_agrement_message(formula)
      human_name = human_name(formula)

      <<~MSG
        FONT LICENSE ACCEPTANCE REQUIRED FOR "#{human_name}":

        Fontist can install this font if you accept its licensing conditions.

        FONT LICENSE BEGIN ("#{human_name}")
        -----------------------------------------------------------------------
        #{formula.license}
        -----------------------------------------------------------------------
        FONT LICENSE END ("#{human_name}")
      MSG
    end

    def human_name(formula)
      return formula.name if @by_formula

      formula.font_by_name(@name).name
    end

    def update_fontconfig
      return unless @update_fontconfig

      Fontconfig.update
    end

    def manual_font
      return if manual_formulas.empty?

      raise Fontist::Errors::ManualFontError.new(name, manual_formulas.first)
    end

    def uninstall_font
      # Search all three indexes for the font
      fontist_fonts = Fontist::Indexes::FontistIndex.instance.find(name, nil)
      user_fonts = Fontist::Indexes::UserIndex.instance.find(name, nil)
      system_fonts = Fontist::Indexes::SystemIndex.instance.find(name, nil)

      all_fonts = [fontist_fonts, user_fonts, system_fonts].compact.flatten
      return unless all_fonts && !all_fonts.empty?

      uninstalled_paths = all_fonts.filter_map do |font|
        uninstall_font_at_location(font.path)
      end

      return if uninstalled_paths.empty?

      uninstalled_paths
    end

    def uninstall_font_at_location(font_path)
      # Determine location from path
      location = determine_location_from_path(font_path)
      return nil unless location

      # Use location's uninstall method
      filename = File.basename(font_path)
      location.uninstall_font(filename)
    end

    def determine_location_from_path(path)
      # Check if path is in fontist library
      if path.start_with?(Fontist.fonts_path.to_s)
        # Need to determine formula from path
        formula = formula_from_path(path)
        return Fontist::InstallLocations::FontistLocation.new(formula) if formula
      end

      # Check if path is in user location
      user_location = Fontist::InstallLocations::UserLocation.new(nil)
      if path.start_with?(user_location.base_path.to_s)
        return user_location
      end

      # Check if path is in system location
      system_location = Fontist::InstallLocations::SystemLocation.new(nil)
      if path.start_with?(system_location.base_path.to_s)
        return system_location
      end

      # Font in unknown location - can't uninstall
      nil
    rescue StandardError => e
      Fontist.ui.debug("Error determining location for #{path}: #{e.message}")
      nil
    end

    # Fonts install under fonts/{formula-key}/, and a sourced formula's key
    # carries its subtree (fonts/google/fira_code/ for google/fira_code). The
    # key is therefore the longest directory prefix of the path that resolves
    # to a formula — not the first directory (fontist/fontist#585).
    def formula_from_path(path)
      relative = Pathname.new(path).relative_path_from(Fontist.fonts_path).to_s
      parts = relative.split(File::SEPARATOR)
      (parts.size - 1).downto(1) do |depth|
        formula = Formula.find_by_key(parts[0, depth].join(File::SEPARATOR))
        return formula if formula
      end
      nil
    rescue StandardError
      nil
    end

    def find_fontist_paths
      fonts = Fontist::SystemIndex.fontist_index.find(name, nil)
      return unless fonts

      fonts.map(&:path)
    end

    def installed_paths
      print_paths(SystemFont.font_paths)
    end

    def all_formulas
      Fontist::Formula.all.select { |f| supported_formula?(f) }
    end

    def path(style)
      font_paths.detect do |path|
        File.basename(path) == style.font
      end
    end

    def font_paths
      # Use Dir.glob for fontist's own managed directory
      # This allows immediate detection of newly installed fonts without requiring index rebuild
      # The indexes are primarily for system/user locations
      # Uses case-insensitive glob patterns that work on all platforms,
      # including Linux where File::FNM_CASEFOLD is ignored
      patterns = Fontist::Utils.font_file_patterns(Fontist.fonts_path.join("**").to_s)
      @font_paths ||= patterns.flat_map { |pattern| Dir.glob(pattern) }.sort
    end

    def all_list
      list_styles(all_formulas)
    end

    def font_list
      return if formulas.empty?

      list_styles(formulas)
    end

    def list_styles(formulas)
      map_to_hash(formulas) do |formula|
        map_to_hash(requested_fonts(formula.all_fonts)) do |font|
          external = external_paths_by_type(font)
          map_to_hash(font.styles) do |style|
            installed(style, external)
          end
        end
      end
    end

    def map_to_hash(elements)
      elements.to_h { |e| [e, yield(e)] }
    end

    def requested_fonts(fonts)
      return fonts unless @name

      fonts&.select do |font|
        font.name.casecmp?(name)
      end
    end

    # A font found only outside the fontist directory reports its paths
    # instead of true, so callers can tell the copies fontist cannot
    # update or remove from the managed ones.
    def installed(style, external)
      return true if path(style)

      external.fetch(style.type.to_s.downcase, false)
    end

    # One index lookup per font name, grouped by lower-cased style type.
    def external_paths_by_type(font)
      entries = SystemFont.find_styles(font.name) || []
      entries.reject { |entry| in_fontist_dir?(entry.path) }
        .group_by { |entry| entry.type.to_s.downcase }
        .transform_values { |group| group.map(&:path) }
    end

    def in_fontist_dir?(path)
      path.start_with?(Fontist.fonts_path.to_s)
    end

    def raise_non_supported_font
      raise Fontist::Errors::UnsupportedFontError.new(@name)
    end

    def check_permission_warning(location)
      return unless location

      warn_msg = location.permission_warning
      return unless warn_msg

      Fontist.ui.say(warn_msg)

      # In non-interactive mode, proceed with warning logged
      return unless Fontist.interactive?

      # Interactive mode - wait 3 seconds for user to cancel
      Fontist.ui.say("Proceeding in 3 seconds... (Press Ctrl+C to cancel)")
      sleep 3
    end
  end
end
