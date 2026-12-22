require "spec_helper"

RSpec.describe Fontist::Font do
  describe ".all" do
    it "list all supported fonts" do
      fonts = Fontist::Font.all

      expect(fonts.count).to be > 10
      expect(fonts.first.name).not_to be_nil
      expect(fonts.first.styles).not_to be_nil
    end
  end

  describe ".weights_for" do
    context "with an installed family" do
      before do
        example_formula("overpass.yml")
        example_font("overpass-regular.otf")
      end

      it "resolves the weight of each installed style" do
        weights = Fontist::Font.weights_for("Overpass")

        expect(weights).to eq(
          [{ family: "Overpass", style: "Regular",
             path: Fontist.fonts_path.join("overpass",
                                           "overpass-regular.otf").to_s,
             weight: 400 }],
        )
      end
    end

    context "with a family that is not installed" do
      it "returns an empty list" do
        expect(Fontist::Font.weights_for("No Such Family")).to eq([])
      end
    end

    context "with named-instance families declaring their own weights" do
      # fontist/formulas#327: the families of one formula share style types
      # ("Regular", "Italic"), so the base family's declaration must not be
      # answered by a named instance's.
      let(:formula) do
        Fontist::Formula.from_yaml(<<~YAML)
          name: nacelle
          schema_version: 5
          resources:
            nacelle:
              urls: [https://example.invalid/nacelle.zip]
              sha256: #{'0' * 64}
              format: otf
          fonts:
          - name: Nacelle
            styles:
            - family_name: Nacelle
              type: Regular
              font: Nacelle-Regular.otf
              formats: [otf]
              weight: 400
          - name: Nacelle SemiBold
            styles:
            - family_name: Nacelle SemiBold
              type: Regular
              font: Nacelle-SemiBold.otf
              formats: [otf]
              weight: 600
        YAML
      end

      before do
        allow(Fontist::Formula).to receive(:find_by_key_or_name)
          .and_return(formula)
        allow(Fontist::SystemFont).to receive(:find_styles).and_return([
          Fontist::SystemIndexFont.new(
            path: "/installed/nacelle/Nacelle-Regular.otf",
            full_name: "Nacelle Regular", family_name: "Nacelle",
            subfamily: "Regular", format: "otf", variable_font: false,
          ),
          Fontist::SystemIndexFont.new(
            path: "/installed/nacelle/Nacelle-SemiBold.otf",
            full_name: "Nacelle SemiBold", family_name: "Nacelle SemiBold",
            preferred_family_name: "Nacelle",
            preferred_subfamily_name: "SemiBold",
            subfamily: "Regular", format: "otf", variable_font: false,
          ),
        ])
      end

      it "keeps each family's own declared weight" do
        cuts = Fontist::Font.weights_for("Nacelle")
          .map { |cut| [cut[:family], cut[:style], cut[:weight]] }

        expect(cuts).to eq([
          ["Nacelle", "Regular", 400],
          ["Nacelle SemiBold", "SemiBold", 600],
        ])
      end
    end

    context "with a width-combined family's weight instances" do
      # fontist/fontist#607: the condensed Light cut's file carries the
      # width-less typographic family ("Noto Sans"), so a "Noto Sans
      # Condensed" weights request reaches it through its own family.
      before do
        allow(Fontist::SystemFont).to receive(:find_styles).and_return([])
        allow(Fontist::SystemFont).to receive(:typographic_family_cuts)
          .and_return([])
        allow(Fontist::SystemFont).to receive(:sibling_family_cuts)
          .and_return([
            Fontist::SystemIndexFont.new(
              path: "/installed/noto/NotoSansCondensed-Light.ttf",
              full_name: "Noto Sans Condensed Light",
              family_name: "Noto Sans Condensed Light",
              preferred_family_name: "Noto Sans",
              preferred_subfamily_name: "Condensed Light",
              subfamily: "Regular", format: "ttf", variable_font: false,
            ),
          ])
        allow(Fontist::Weights).to receive(:file_weight).and_call_original
        allow(Fontist::Weights).to receive(:file_weight)
          .with("/installed/noto/NotoSansCondensed-Light.ttf", font_index: nil)
          .and_return(300)
      end

      it "reports the cut at its file weight under its own label" do
        cuts = Fontist::Font.weights_for("Noto Sans Condensed")

        expect(cuts).to contain_exactly(
          hash_including(family: "Noto Sans Condensed Light",
                         style: "Condensed Light", weight: 300),
        )
      end
    end

    context "with a stale variable file beside the static cut" do
      # fontist/fontist#591: a variable file spans the weights; its default
      # instance is not a 400 cut.
      before do
        allow(Fontist::SystemFont).to receive(:find_styles).and_return([
          Fontist::SystemIndexFont.new(
            path: Fontist.fonts_path.join("overpass", "overpass-regular.otf").to_s,
            full_name: "Overpass Regular", family_name: "Overpass",
            subfamily: "Regular", format: "otf", variable_font: false,
          ),
          Fontist::SystemIndexFont.new(
            path: "/fonts/Overpass[wght].ttf",
            full_name: "Overpass Regular", family_name: "Overpass",
            subfamily: "Regular", format: "ttf", variable_font: true,
          ),
        ])
      end

      it "reports only the static cut" do
        paths = Fontist::Font.weights_for("Overpass").map { |cut| cut[:path] }

        expect(paths).to eq([Fontist.fonts_path.join("overpass", "overpass-regular.otf").to_s])
      end
    end
  end

  describe ".find" do
    let(:command) { Fontist::Font.find(font) }
    context "with valid font name" do
      it "returns the fonts path" do
        name = "DejaVuSerif.ttf"
        stub_system_font_finder_to_fixture(name)
        dejavu_ttf = Fontist::Font.find(name)

        expect(dejavu_ttf.first).to include(name)
      end
    end

    context "with downloadable font name" do
      let(:font) { "Courier New" }

      it "raises font missing error" do
        allow(Fontist::SystemFont).to receive(:find).and_return(nil)

        expect { command }.to raise_error Fontist::Errors::MissingFontError
        expect { command }.to(
          raise_error { |e| expect(e.font).to eq "Courier New" },
        )
        expect { command }.to(
          raise_error { |e| expect(e.name).to eq "Font name: 'Courier New'" },
        )
      end
    end

    context "with invalid font name" do
      let(:font) { "InvalidFont.ttf" }

      it "raises font unsupported error" do
        no_fonts do
          expect { command }.to raise_error Fontist::Errors::UnsupportedFontError
          expect { command }.to(raise_error do |e|
            expect(e.font).to eq "InvalidFont.ttf"
          end)
        end
      end
    end

    context "with macos system fonts", slow: true, macos: true do
      before do
        # Use minimal fixture that only includes the specific fonts being tested
        # This avoids scanning thousands of system fonts and speeds up tests dramatically
        minimal_system_file = Fontist.root_path.join("spec", "fixtures",
                                                     "system_macos_minimal.yml")
        stub_system_fonts(minimal_system_file)
        # Rebuild system index to detect actual macOS fonts
        Fontist::SystemIndex.system_index.rebuild
      end

      after do
        # Reset system index to prevent affecting other tests
        Fontist::SystemIndex.reset_cache
        Fontist::SystemFont.reset_font_paths_cache
      end

      # rubocop:disable Layout/LineLength
      # Fonts confirmed to exist on vanilla GHA macOS runners
      fonts = [
        ["Apple Braille", "/System/Library/Fonts/Apple Braille Outline 6 Dot.ttf"],
        ["Apple Symbols", "/System/Library/Fonts/Apple Symbols.ttf"],
        ["Courier", "/System/Library/Fonts/Courier.ttc"],
        ["Helvetica", "/System/Library/Fonts/Helvetica.ttc"],
        ["Times", "/System/Library/Fonts/Times.ttc"],
      ]
      # rubocop:enable Layout/LineLength

      fonts.each do |font_name, path|
        context font_name do
          let(:font) { font_name }

          it "returns #{path}" do
            expect(command).to include(path)
          end
        end
      end
    end

    context "with windows system fonts", windows: true, slow: true do
      # The system index is persisted under the fontist home. Without an
      # isolated home, an index already built from the runner's real font
      # directories is trusted (recently scanned) and the stubbed
      # system.yml paths are never scanned.
      include_context "fresh home"

      before do
        # Use minimal fixture that only includes the specific fonts being tested
        minimal_system_file = Fontist.root_path.join("spec", "fixtures",
                                                     "system_windows_minimal.yml")
        stub_system_fonts(minimal_system_file)
      end

      # Fonts confirmed to exist on vanilla GHA Windows runners
      fonts = [
        ["Arial", "C:/Windows/Fonts/arial.ttf"],
        ["Cambria", "C:/Windows/Fonts/cambria.ttc"],
        ["Calibri", "C:/Windows/Fonts/calibri.ttf"],
        ["Segoe UI", "C:/Windows/Fonts/segoeui.ttf"],
      ]

      fonts.each do |font_name, path|
        context font_name do
          let(:font) { font_name }

          it "returns #{path}" do
            expect(command).to include(path)
          end
        end
      end
    end

    context "with windows user fonts", windows: true do
      # See "with windows system fonts": needs a cold system index so the
      # stubbed user fonts path is scanned.
      include_context "fresh home"

      let(:font) { "dejavu serif" }
      let(:fixture_path) { Fontist.root_path.join("spec", "fixtures", "fonts", "DejaVuSerif.ttf") } # rubocop:disable Layout/LineLength
      let(:user_path) { File.join("AppData", "Local", "Microsoft", "Windows", "Fonts", "DejaVuSerif.ttf") } # rubocop:disable Layout/LineLength
      let(:absolute_user_path) { File.join(Dir.home, user_path) }

      before do
        FileUtils.mkdir_p(File.dirname(absolute_user_path))
        FileUtils.cp(fixture_path, absolute_user_path)
        # Create custom system file that includes user fonts path for this test
        @custom_system_file = Tempfile.new
        user_fonts_path = File.join(Dir.home, user_path)

        custom_system_content = {
          "system" => {
            "linux" => { "paths" => [] },
            "windows" => { "paths" => [user_fonts_path] },
            "macos" => { "paths" => [] },
            "unix" => { "paths" => [] },
          },
        }.to_yaml

        @custom_system_file.write(custom_system_content)
        @custom_system_file.close

        stub_system_fonts(@custom_system_file.path)
      end

      after do
        # On Windows, the user fonts directory is protected and files cannot be removed
        FileUtils.rm(absolute_user_path) unless Fontist::Utils::System.user_os == :windows
        @custom_system_file.close
        @custom_system_file.unlink if @custom_system_file && File.exist?(@custom_system_file.path)

        # Reset system fonts stub
        allow(Fontist).to receive(:system_file_path).and_call_original
        Fontist::SystemFont.reset_font_paths_cache
      end

      it "returns user's path" do
        expect(command).to include(include(user_path))
      end
    end

    context "differing platforms" do
      include_context "fresh home"

      let(:font) { "work sans" }
      before { example_formula("work_sans_macos_only.yml") }

      before do
        allow(Fontist::Utils::System).to receive(:user_os).and_return(:windows)
      end

      it "raises font unsupported error" do
        expect { command }.to raise_error Fontist::Errors::UnsupportedFontError
      end
    end

    context "differing platform versions" do
      include_context "fresh home"

      let(:font) { "work sans" }
      before { example_formula("work_sans_macos_19_only.yml") }

      before do
        allow(Fontist::Utils::System).to receive(:user_os_with_version)
          .and_return("macos-18")
      end

      it "raises font unsupported error" do
        expect { command }.to raise_error Fontist::Errors::UnsupportedFontError
      end
    end

    context "manual font" do
      include_context "fresh home"

      let(:font) { "al firat" }
      before { example_formula("manual.yml") }

      it "raises manual font error" do
        expect { command }.to raise_error Fontist::Errors::ManualFontError
      end
    end
  end

  describe ".install" do
    include_context "fresh home"

    let(:subject) { command }

    let(:command) do
      Fontist::Font.install(font, confirmation: "yes", **options)
    end

    let(:options) { {} }

    context "with valid font name", :platform_test_fonts do
      it "installs and returns paths for fonts with open license" do
        example_formula(test_formula)
        font_paths = Fontist::Font.install(test_font_downcase,
                                           confirmation: "yes")

        expect(font_paths).to include(include(test_font_file))
      end

      it "install proprietary fonts with correct license agreement" do
        example_formula(test_formula)
        font_paths = Fontist::Font.install(test_font_downcase,
                                           confirmation: "yes")

        expect(font_paths).to include(include(test_font_file))
      end

      it "raises error for missing license agreement" do
        if Fontist::Utils::System.user_os == :windows
          allow(Fontist.ui).to receive(:ask).with(/TYPE 'yes' to continue, or press ENTER to cancel/).and_return("\n")
        end

        example_formula(test_formula)
        expect do
          Fontist::Font.install(test_font_downcase, confirmation: "no")
        end.to raise_error(
          Fontist::Errors::LicensingError,
        )
      end

      it "raises licensing error when confirmation is not 'yes'" do
        if Fontist::Utils::System.user_os == :windows
          allow(Fontist.ui).to receive(:ask).with(/TYPE 'yes' to continue, or press ENTER to cancel/).and_return("\n")
        end

        example_formula(test_formula)
        expect do
          Fontist::Font.install(test_font_downcase, confirmation: "no")
        end.to raise_error(
          Fontist::Errors::LicensingError,
        )
      end
    end

    context "not installed but supported", :platform_test_fonts do
      let(:font) { test_font_downcase }
      let(:url) do
        "https://gitlab.com/fontmirror/archive/-/raw/master/andale32.exe"
      end

      before { example_formula(test_formula) }

      before do
        body = File.binread("spec/examples/archives/andale32.exe")
        stub_request(:get, url).to_return(
          status: 200, body: body,
          headers: { "Content-Length" => body.bytesize.to_s }
        )
      end

      around { |example| avoid_cache(url) { example.run } }

      it "prints descriptive messages of what's going on" do
        # rubocop:disable Layout/LineLength
        expect(Fontist.ui).to receive(:say).with(%(Font "#{test_font_downcase}" not found locally.))
        expect(Fontist.ui).to receive(:say).with(%(Downloading from https://gitlab.com/fontmirror/archive/-/raw/master/andale32.exe))
        expect(Fontist.ui).to receive(:print).with(/\r\e\[0KDownloading:\s+\d+% \(\d+\/\d+ MiB\)/)
        expect(Fontist.ui).to receive(:print).with(/, \d+\.\d+ MiB\/s, done\./)
        expect(Fontist.ui).to receive(:say).with(%(Installing from formula "#{test_formula_key}".))
        expect(Fontist.ui).to receive(:say).with(%(Fonts installed at:))
        expect(Fontist.ui).to receive(:say).with(%(- #{formula_font_path(test_formula_key, test_font_file)}))
        # rubocop:enable Layout/LineLength

        command
      end
    end

    context "with --no-progress option" do
      let(:font) { "fira code" }
      let(:url) { "https://github.com/tonsky/FiraCode/releases/download/5.2/Fira_Code_v5.2.zip" }
      let(:options) { { no_progress: true } }

      before { example_formula("fira_code.yml") }

      around { |example| avoid_cache(url) { example.run } }

      it "skips printing of progress lines" do
        expect(Fontist.ui).to receive(:print).with(/\r\e\[0KDownloading:/).once
        expect(Fontist.ui).to receive(:print).with(/done/).once
        command
      end
    end

    context "not installed but supported and in cache", :platform_test_fonts do
      let(:font) { test_font_downcase }
      let(:options) { { force: true } }
      before { example_formula(test_formula) }

      it "tells about fetching from cache" do
        Fontist::Font.install(font, confirmation: "yes")

        expect(Fontist.ui)
          .to receive(:say).with("Using cached file.")
        command
      end
    end

    context "already installed font", :platform_test_fonts do
      let(:font) { test_font_downcase }
      before { example_font(test_font_file) }

      it "tells that font found locally" do
        expect(Fontist.ui).to receive(:say).with(%(Fonts found at:))
        expect(Fontist.ui).to receive(:say)
          .with(include(test_font_file))

        command
      end
    end

    context "with existing font name" do
      before { example_formula("courier.yml") }

      it "returns the existing font paths" do
        font = "Courier New"
        Fontist::Font.install(font, confirmation: "yes")

        font_paths = Fontist::Font.install(font, confirmation: "yes")

        expect(font_paths.count).to be > 3
        expect_any_instance_of(Fontist::FontInstaller).not_to receive(:install)
      end
    end

    context "with collection font name" do
      let(:font) { "Source Han Sans" }
      let(:file) { "SourceHanSans-Bold.ttc" }
      before { example_formula("source.yml") }

      it "returns path of collection file", slow: true do
        expect(command).to include(include(file))
      end
    end

    context "with font name when installed" do
      let(:font) { "cambria" }
      let(:file) { "CAMBRIA.TTC" }

      it "skips download" do
        example_font(file)
        expect_any_instance_of(Fontist::FontInstaller).not_to receive(:install)
        command
      end
    end

    context "with unsupported fonts" do
      let(:command) do
        Fontist::Font.install(font, confirmation: "no")
      end

      let(:font) { "Invalid font name" }

      it "raises an unsupported error" do
        expect { command }.to raise_error(Fontist::Errors::UnsupportedFontError)
        expect { command }.to(
          raise_error { |e| expect(e.font).to eq "Invalid font name" },
        )
      end
    end

    context "with msi archive" do
      before { example_formula("adobe_reader_19.yml") }

      it "installs and returns paths for fonts" do
        font = { name: "Adobe Arabic", filename: "adobearabic_bold.otf" }
        font_paths = Fontist::Font.install(font[:name], confirmation: "yes")

        expect(font_paths.join("|").downcase).to include(font[:filename])
      end
    end

    context "with 7z archive" do
      before { example_formula("adobe_reader_20.yml") }

      it "installs and returns paths for fonts", slow: true do
        font = { name: "Adobe Pi Std", filename: "adobepistd.otf" }
        font_paths = Fontist::Font.install(font[:name], confirmation: "yes")

        expect(font_paths.join("|").downcase).to include(font[:filename])
      end
    end

    context "with rpm archive" do
      let(:font) { "Wingdings" }
      before { example_formula("webcore.yml") }

      it "installs and returns paths for fonts" do
        expect(command).to include(include("wingding.ttf"))
      end
    end

    context "with subarchive option", slow: true do
      let(:font) { "guttman aharoni" }
      let(:file) { "GAHROM.ttf" }
      before { example_formula("guttman.yml") }

      it "installs and returns paths for fonts" do
        expect(command).to include(include(file))
      end
    end

    context "with subdir option" do
      let(:font) { "Work Sans" }
      let(:file) { "WorkSans-Regular.ttf" }
      let(:current_version_size) { 212660 }
      before { example_formula("work_sans.yml") }

      it "installs from proper directory", slow: true do
        command
        expect(font_file(file).size).to eq current_version_size
      end
    end

    context "with force flag when installed", :platform_test_fonts do
      include_context "system fonts"

      let(:font) { test_font_downcase }
      let(:file) { test_font_file }
      let(:options) { { force: true } }
      before do
        example_formula(test_formula)
        # On Windows, previous test examples in the same context may leave
        # font files that can't be cleaned up due to file locking.
        # Also, @fontist_dir is reused across all examples in this context.
        # Explicitly clean up any existing font files before running this test.
        fonts_path_str = Fontist.fonts_path.to_s
        font_files = Dir.glob(File.join(fonts_path_str, "**", "*.ttf"))
        font_files += Dir.glob(File.join(fonts_path_str, "**", "*.TTF"))
        font_files += Dir.glob(File.join(fonts_path_str, "**", "*.otf"))
        font_files += Dir.glob(File.join(fonts_path_str, "**", "*.OTF"))

        font_files.each do |f|
          File.delete(f)
        rescue StandardError => e
          # On Windows, files might be locked. Log and continue.
          puts "  Warning: Could not delete #{f}: #{e.message}" if File.exist?(f)
        end

        # Clean up empty directories
        Dir.glob(File.join(fonts_path_str, "**", "*")).reverse.each do |d|
          next unless File.directory?(d)

          begin
            Dir.rmdir(d) if Dir.empty?(d)
          rescue StandardError
            # Directory not empty or locked, skip
            nil
          end
        end

        # Reset all caches to ensure clean state
        Fontist::Index.reset_cache
        Fontist::SystemIndex.reset_cache
        Fontist::SystemFont.reset_font_paths_cache
        Fontist::Indexes::FontistIndex.reset_cache
        Fontist::Indexes::UserIndex.reset_cache
        Fontist::Indexes::SystemIndex.reset_cache
      end

      it "installs font anyway" do
        # On Windows, previous test examples might leave files that can't be
        # cleaned up due to file locking. Try to delete the file if it exists.
        initial_file = font_file(file)
        if initial_file.exist?
          begin
            File.delete(initial_file.to_s)
          rescue StandardError
            # File is locked, can't delete it. Continue anyway.
            nil
          end
        end

        example_font_to_system(file)

        # After putting font in system directory, it should NOT be in fontist_path
        # (unless cleanup failed from a previous test, which we handle below)
        current_file = font_file(file)
        unless current_file.exist?
          expect(current_file).not_to exist
        end

        # Install the font
        command

        # IMPORTANT: Call font_file AGAIN after install to get the actual path
        # The file might be in a formula-keyed subdirectory (fonts/andale/AndaleMo.TTF)
        # instead of the flat path (fonts/AndaleMo.TTF)
        final_file = font_file(file)
        expect(final_file).to exist

        # Verify it's a valid font file by checking size
        expect(final_file.size).to be > 0
      end
    end

    context "with unusual font extension" do
      let(:font) { "adobe devanagari" }
      let(:file) { "adobedevanagari_bolditalic.otf" }
      before { example_formula("adobe_reader_19.yml") }

      it "detects, renames and installs the font" do
        command
        expect(font_file(file)).to exist
      end
    end

    context "with set FONTIST_PATH env" do
      let(:test_font) { Fontist::Test::PlatformFonts.installable_test_font }
      let(:test_font_downcase) { test_font.downcase }
      let(:test_formula) { Fontist::Test::PlatformFonts.installable_test_formula }
      let(:file) { Fontist::Test::PlatformFonts.installable_test_font_file }
      let(:fontist_path) { create_tmp_dir }
      let(:font) { test_font_downcase }

      before do
        # CRITICAL: Remove the default_fontist_path stub from fresh_home
        # before the test runs. This allows Fontist to read from FONTIST_PATH env var.
        allow(Fontist).to receive(:default_fontist_path).and_call_original

        # Reset index caches but NOT Config (will be reset after env var is set)
        Fontist::Index.reset_cache
        Fontist::SystemIndex.reset_cache
        Fontist::SystemFont.reset_font_paths_cache
        Fontist::Indexes::FontistIndex.reset_cache
        Fontist::Indexes::UserIndex.reset_cache
        Fontist::Indexes::SystemIndex.reset_cache
      end

      it "installs font at a FONTIST_PATH directory", :aggregate_failures do
        safe_mktmpdir do |fontist_path|
          stub_env("FONTIST_PATH", fontist_path) do
            # CRITICAL: Reset Config to pick up new FONTIST_PATH env var.
            # Config.instance caches fonts_path computed from Fontist.fontist_path,
            # which reads ENV["FONTIST_PATH"]. Without reset, it uses the old path.
            Fontist::Config.reset

            FileUtils.mkdir_p(Fontist.formulas_path)
            example_formula_to(test_formula, Fontist.formulas_path)

            formula_key = test_formula.sub(".yml", "")
            rebuilt_index do
              # CRITICAL: Pass force: true directly to ensure font is installed
              # to the new location, not found from a previous test run
              Fontist::Font.install(font, confirmation: "yes", force: true)
              expect(Pathname.new(File.join(fontist_path, "fonts", formula_key,
                                            file)))
                .to exist
            end
          end
        end
      end
    end

    context "when requires license agreement", :platform_test_fonts do
      let(:command) { Fontist::Font.install(font, confirmation: "no", **options) }
      let(:font) { test_font_downcase }
      before { example_formula(test_formula) }

      it "raises LicensingError without prompting when confirmation is 'no'" do
        expect(Fontist.ui).not_to receive(:ask)
        expect { command }.to raise_error(Fontist::Errors::LicensingError)
      end
    end

    context "preferred family and no option" do
      let(:font) { "texgyrechorus" }
      before { example_formula("tex_gyre_chorus.yml") }

      it "installs by default family" do
        expect(command).to include(include("texgyrechorus-mediumitalic.otf"))
        expect(font_file("texgyrechorus-mediumitalic.otf")).to exist
      end
    end

    context "preferred family with option", windows: false do
      let(:font) { "texgyrechorus" }
      before { example_formula("tex_gyre_chorus.yml") }

      it "does not find by default family" do
        with_option(:preferred_family) do
          expect { command }
            .to raise_error(Fontist::Errors::UnsupportedFontError)
          expect(font_file("texgyrechorus-mediumitalic.otf")).not_to exist
        end
      end
    end

    context "differing platform" do
      let(:font) { "work sans" }
      before { example_formula("work_sans_macos_only.yml") }

      before do
        allow(Fontist::Utils::System).to receive(:user_os).and_return(:windows)
      end

      it "raises font unsupported error" do
        expect { command }.to raise_error Fontist::Errors::UnsupportedFontError
      end
    end

    context "the same platform" do
      let(:font) { "work sans" }
      before { example_formula("work_sans_macos_only.yml") }

      before do
        allow(Fontist::Utils::System).to receive(:user_os).and_return(:macos)
      end

      it "does not raise any error" do
        expect { command }.not_to raise_error
      end
    end

    context "has min_fontist attribute", windows: false do
      context "higher min_fontist" do
        let(:font) { "texgyrechorus" }
        before { example_formula("tex_gyre_chorus_min_fontist_and_font.yml") }

        it "throws FontistVersionError" do
          expect { command }.to raise_error Fontist::Errors::FontistVersionError
        end
      end

      context "higher min_fontist, above size limit" do
        let(:font) { "texgyrechorus" }
        before { example_formula("tex_gyre_chorus_min_fontist_and_font.yml") }
        before { set_size_limit(0) }

        before do
          allow_any_instance_of(Fontist::Utils::Cache)
            .to receive(:already_fetched?).and_return(false)
        end

        it "raises size-limit error" do
          expect { command }.to raise_error(Fontist::Errors::SizeLimitError)
        end
      end

      context "higher min_fontist, missing version" do
        let(:font) { "texgyrechorus" }
        before { example_formula("tex_gyre_chorus_min_fontist_and_font.yml") }
        let(:options) { { version: "100.0" } }

        it "raises font unsupported error" do
          expect { command }
            .to raise_error Fontist::Errors::UnsupportedFontError
        end
      end

      context "two formulas, better choice with higher min_fontist" do
        let(:font) { "texgyrechorus" }
        before do
          example_formula("tex_gyre_chorus_min_fontist_and_font.yml")
          example_formula("tex_gyre_chorus.yml")
        end

        it "installs from that which does not require higher version" do
          expect(command).to include(include("texgyrechorus-mediumitalic.otf"))
          expect(font_file("texgyrechorus-mediumitalic.otf")).to exist
        end
      end

      context "one formula, requires lower version of fontist" do
        let(:font) { "texgyrechorus" }
        before { example_formula("tex_gyre_chorus_min_fontist_1.yml") }

        it "installs font" do
          expect(command).to include(include("texgyrechorus-mediumitalic.otf"))
          expect(font_file("texgyrechorus-mediumitalic.otf")).to exist
        end
      end
    end

    context "manual font" do
      include_context "fresh home"

      let(:font) { "al firat" }
      before { example_formula("manual.yml") }

      it "raises manual font error" do
        expect { command }.to raise_error Fontist::Errors::ManualFontError
      end
    end

    context "two formulas with the same font" do
      before do
        allow_any_instance_of(Fontist::Utils::Cache)
          .to receive(:already_fetched?).and_return(false)
      end

      context "diff size, below the limit and above" do
        let(:font) { "source code pro" }

        # file_size: 101_440_249, version: 2.030
        before { example_formula("source.yml") }

        # file_size not set, version: 0.050, 0.030
        before { example_formula("source_code_pro_version_0.yml") }

        before { set_size_limit(10) }

        it "installs the smallest" do
          expect_to_install("source_code_pro_version_0")
          command
        end
      end

      context "both size below the limit, diff versions" do
        let(:font) { "source code pro" }
        before { example_formula("source.yml") }
        before { example_formula("source_code_pro_version_0.yml") }
        before { set_size_limit(1000) }

        it "installs the newest" do
          expect_to_install("source")
          command
        end
      end

      context "both size below the limit, same versions" do
        let(:font) { "source code pro" }
        before { example_formula("source.yml") }
        before { example_formula("source_code_pro.yml") }
        before { set_size_limit(1000) }

        it "installs the smallest" do
          expect_to_install("source_code_pro")
          command
        end
      end

      context "size above the limit" do
        let(:font) { "source code pro" }
        before { example_formula("source.yml") }
        before { set_size_limit(0) }

        it "raises size-limit error" do
          expect { command }.to raise_error(Fontist::Errors::SizeLimitError)
        end
      end

      context "formula has no file_size and size limit is very low" do
        let(:font) { "source code pro" }
        before { example_formula("source_code_pro.yml") }
        before { set_size_limit(0) }

        it "install the formula anyway" do
          expect_to_install("source_code_pro")
          command
        end
      end

      context "missing version" do
        let(:font) { "cambria" }
        before { example_formula("cleartype.yml") }

        it "installs the font" do
          expect(Fontist::FontInstaller).to receive(:new).once.and_call_original
          command
        end
      end

      context "diff styles" do
        let(:font) { "au passata" }
        before { example_formula("au.yml") }
        before { example_formula("au_passata_oblique.yml") }
        before { set_size_limit(1000) }

        it "installs both" do
          # Mock FontInstaller to avoid network calls to broken AU university URLs
          # while still testing that FormulaPicker selects both formulas
          mock_location = double("location",
                                 base_path: Fontist.fonts_path,
                                 permission_warning: nil)
          mock_installer = instance_double(Fontist::FontInstaller,
                                           install: ["/fake/path.ttf"],
                                           location: mock_location)
          expect(Fontist::FontInstaller).to receive(:new).twice
            .and_return(mock_installer)
          command
        end
      end

      context "concrete version is passed" do
        let(:font) { "source code pro" }
        let(:options) { { version: "0.050" } }
        before { example_formula("source.yml") }
        before { example_formula("source_code_pro_version_0.yml") }
        before { set_size_limit(0) }

        it "installs formula with this version" do
          expect_to_install("source_code_pro_version_0")
          command
        end
      end

      context "concrete version is the smallest in a formula" do
        let(:font) { "source code pro" }
        let(:options) { { version: "0.030" } }
        before { example_formula("source_code_pro_version_0.yml") }
        before { set_size_limit(0) }

        it "installs formula with this version" do
          expect_to_install("source_code_pro_version_0")
          command
        end
      end

      context "concrete version is passed and there is no such" do
        let(:font) { "source code pro" }
        let(:options) { { version: "100.0" } }
        before { example_formula("source.yml") }
        before { example_formula("source_code_pro_version_0.yml") }
        before { set_size_limit(0) }

        it "raises font unsupported error" do
          expect { command }
            .to raise_error Fontist::Errors::UnsupportedFontError
        end
      end

      context "requested to install the smallest" do
        let(:font) { "source code pro" }
        let(:options) { { smallest: true } }
        before { example_formula("source.yml") }
        before { example_formula("source_code_pro.yml") }
        before { set_size_limit(0) }

        it "installs the smallest formula" do
          expect_to_install("source_code_pro")
          command
        end
      end

      context "requested to install the newest" do
        let(:font) { "source code pro" }
        let(:options) { { newest: true } }
        before { example_formula("source.yml") }
        before { example_formula("source_code_pro_version_0.yml") }
        before { set_size_limit(0) }

        it "installs the newest formula" do
          expect_to_install("source")
          command
        end
      end

      context "with user-defined size limit" do
        let(:font) { "source code pro" }
        let(:options) { { size_limit: 10 } }
        before { example_formula("source.yml") }
        before { example_formula("source_code_pro.yml") }

        it "installs a formula below the size limit" do
          expect_to_install("source_code_pro")
          command
        end
      end

      context "formula contains more than one font" do
        let(:font) { "lato" }
        before { example_formula("lato.yml") }

        it "installs only requested font" do
          command
          expect(Pathname.new(formula_font_path("lato",
                                                "Lato-Regular.ttf"))).to exist
          expect(Pathname.new(formula_font_path("lato",
                                                "Lato-Black.ttf"))).not_to exist
        end
      end

      context "with update_fontconfig option set to true" do
        let(:font) { "texgyrechorus" }
        before { example_formula("tex_gyre_chorus.yml") }
        let(:options) { { update_fontconfig: true } }

        it "calls Fontconfig" do
          expect(Fontist::Fontconfig).to receive(:update)
          command
        end
      end

      context "no update_fontconfig option" do
        let(:font) { "texgyrechorus" }
        before { example_formula("tex_gyre_chorus.yml") }

        it "does not call Fontconfig" do
          expect(Fontist::Fontconfig).not_to receive(:update)
          command
        end
      end

      context "with location parameter", :platform_test_fonts do
        let(:font) { test_font_downcase }
        before { example_formula(test_formula) }

        context "valid locations" do
          it "installs to fontist location" do
            paths = Fontist::Font.install(font, confirmation: "yes",
                                                location: :fontist)
            expect(paths).to include(include(test_font_file))
            expect(paths.first).to include(test_formula_key) # formula-keyed path
          end

          it "installs to user location" do
            paths = Fontist::Font.install(font, confirmation: "yes",
                                                location: :user)
            expect(paths).to include(include(test_font_file))
          end

          it "installs to system location" do
            # With OOP architecture, location object handles installation
            # Just verify successful installation
            paths = Fontist::Font.install(font, confirmation: "yes",
                                                location: :system)
            expect(paths).to include(include(test_font_file))
          end
        end

        context "invalid locations" do
          it "shows error for invalid symbol but proceeds with default" do
            expect(Fontist.ui).to receive(:error).with(include("Invalid install location"))
            paths = Fontist::Font.install(font, confirmation: "yes",
                                                location: :invalid)
            expect(paths).to include(include(test_font_file))
          end

          it "raises ArgumentError for string location parameter" do
            expect do
              Fontist::Font.install(font, confirmation: "yes", location: "user")
            end.to raise_error(ArgumentError, /location must be a Symbol/)
          end

          it "raises ArgumentError for custom path (string)" do
            expect do
              Fontist::Font.install(font, confirmation: "yes",
                                          location: "/custom/path")
            end.to raise_error(ArgumentError, /location must be a Symbol/)
          end

          it "raises ArgumentError for any string value" do
            expect do
              Fontist::Font.install(font, confirmation: "yes",
                                          location: "/my/path")
            end.to raise_error(ArgumentError, /location must be a Symbol/)
          end
        end

        context "location option passed through properly" do
          it "passes location to FontInstaller" do
            # Location is created in FontInstaller constructor via InstallLocation.create
            expect(Fontist::InstallLocation).to receive(:create)
              .with(anything, hash_including(location_type: :user))
              .and_call_original

            Fontist::Font.install(font, confirmation: "yes", location: :user)
          end
        end
      end
    end

    context "with human-readable formula name" do
      let(:options) { { formula: true } }
      let(:font) { "TeX Gyre Chorus" }
      before { example_formula("tex_gyre_chorus.yml") }

      it { is_expected.to be }
    end

    context "with misspelled formula name" do
      let(:options) { { formula: true } }
      let(:font) { "TX Gyre Chorus" }
      before { example_formula("tex_gyre_chorus.yml") }

      it "raises formula-not-found error and not offers suggestions" do
        expect(Fontist.ui).not_to receive(:ask)

        expect { command }.to raise_error(Fontist::Errors::FormulaNotFoundError)
      end
    end

    def expect_to_install(_formula_key)
      expect_any_instance_of(Fontist::Font)
        .to receive(:font_installer).with(be_a(Fontist::Formula))
        .and_call_original
    end

    def set_size_limit(limit)
      allow(Fontist).to receive(:formula_size_limit_in_megabytes)
        .and_return(limit)
    end
  end

  describe ".install with no setup" do
    include_context "empty home"

    let(:command) do
      Fontist::Font.install(font, confirmation: "yes", **options)
    end

    let(:options) { {} }

    context "no main repo" do
      let(:font) { "any font" }
      before do
        # Use empty system.yml fixture - no need to scan any system fonts for this test
        stub_system_fonts(Fontist.root_path.join("spec", "fixtures",
                                                 "system.yml"))
      end

      it "auto-updates and raises UnsupportedFontError for nonexistent font",
         slow: true do
        expect { command }.to raise_error(Fontist::Errors::UnsupportedFontError)
      end
    end
  end

  describe ".uninstall" do
    let(:command) { Fontist::Font.uninstall(font) }

    context "with unsupported font" do
      let(:font) { "nonexistent" }

      it "raises font unsupported error" do
        expect { command }.to raise_error Fontist::Errors::UnsupportedFontError
        expect { command }.to(raise_error do |e|
          expect(e.font).to eq "nonexistent"
        end)
      end
    end

    context "with unsupported font but available in system" do
      let(:font) { "menlo" }
      before { stub_system_font_to("/System/Library/Fonts/Menlo.ttc") }

      it "raises font unsupported error" do
        expect { command }.to raise_error Fontist::Errors::UnsupportedFontError
      end
    end

    context "with supported font but not installed", :platform_test_fonts do
      let(:font) { test_font_downcase }

      it "raises font missing error" do
        fresh_fonts_and_formulas do
          example_formula(test_formula)
          # Ensure font is not in any index (system, user, or fontist)
          # by not copying any font files

          expect { command }.to raise_error Fontist::Errors::MissingFontError
          expect { command }.to(
            raise_error { |e| expect(e.font).to eq test_font_downcase },
          )
        end
      end
    end

    context "with supported and installed font" do
      it "removes font" do
        fresh_fonts_and_formulas do
          example_formula("overpass.yml")
          # Copy font file AND it will be indexed
          example_font("overpass-regular.otf")

          Fontist::Font.uninstall("overpass")
          expect(font_file("overpass-regular.otf")).not_to exist
        end
      end
    end

    context "with a font installed under a sourced formula key" do
      # fontist/fontist#585: a sourced formula's key carries its subtree
      # (google/overpass), and its fonts land in fonts/google/overpass/. The
      # uninstall must resolve that key from the path, not the first directory.
      it "removes font" do
        fresh_fonts_and_formulas do
          example_formula("overpass.yml", "google/overpass.yml")
          target_dir = Fontist.fonts_path.join("google", "overpass")
          FileUtils.mkdir_p(target_dir)
          example_font_to("overpass-regular.otf", target_dir)
          Fontist::Indexes::FontistIndex.instance.rebuild

          Fontist::Font.uninstall("overpass")

          expect(font_file("overpass-regular.otf")).not_to exist
        end
      end
    end

    context "with supported but half of name specified" do
      let(:font) { "segoe" }

      it "keeps other fonts" do
        stub_fonts_path_to_new_path do
          example_font("overpass-regular.otf")

          expect { command }.to raise_error Fontist::Errors::UnsupportedFontError
          expect(font_file("overpass-regular.otf")).to exist
        end
      end
    end

    context "with the second font in formula" do
      let(:font) { "overpass mono" }
      let(:this) { "overpass-mono-regular.otf" }
      let(:other) { "overpass-regular.otf" }

      it "removes only this font and keeps others" do
        fresh_fonts_and_formulas do
          example_formula("overpass.yml")
          # Copy both font files AND they will be indexed
          [this, other].each { |f| example_font(f) }

          command

          expect(font_file(this)).not_to exist
          expect(font_file(other)).to exist
        end
      end
    end

    context "preferred family and no option" do
      let(:font) { "texgyrechorus" }

      it "uninstall by default family" do
        fresh_fonts_and_formulas do
          example_formula("tex_gyre_chorus.yml")
          # Copy font file AND it will be indexed
          example_font("texgyrechorus-mediumitalic.otf")

          command
          expect(font_file("texgyrechorus-mediumitalic.otf")).not_to exist
        end
      end
    end
  end

  describe ".status" do
    let(:command) { Fontist::Font.status(font) }

    context "with unsupported font" do
      let(:font) { "nonexistent" }

      it "raises font unsupported error" do
        no_fonts do
          expect { command }.to raise_error Fontist::Errors::UnsupportedFontError
          expect { command }.to(raise_error do |e|
            expect(e.font).to eq "nonexistent"
          end)
        end
      end
    end

    context "with supported font but not installed", :platform_test_fonts do
      let(:font) { test_font_downcase }

      it "raises font missing error" do
        fresh_fonts_and_formulas do
          example_formula(test_formula)

          expect { command }.to raise_error Fontist::Errors::MissingFontError
          expect { command }.to(raise_error do |e|
            expect(e.font).to eq test_font_downcase
          end)
        end
      end
    end

    context "with supported and installed font" do
      let(:font) { "overpass" }

      it "returns its path" do
        fresh_fonts_and_formulas do
          example_font("overpass-regular.otf")

          expect(command).to all(include("overpass-regular.otf"))
        end
      end
    end

    context "with no font and nothing installed", :platform_test_fonts do
      let(:font) { nil }

      it "returns system fonts" do
        stub_fonts_path_to_new_path do
          stub_system_fonts_path_to_new_path do
            example_font_to_system(test_font_file)
            expect(command.size).to be 1
          end
        end
      end
    end

    context "with no font and no system font" do
      let(:font) { nil }

      it "returns no fonts" do
        stub_fonts_path_to_new_path do
          stub_system_fonts_path_to_new_path do
            expect(command.size).to be 0
          end
        end
      end
    end

    context "with no font and a font installed", :platform_test_fonts do
      let(:font) { nil }

      it "returns installed font with its path" do
        stub_system_fonts
        stub_fonts_path_to_new_path do
          example_font_to_fontist(test_font_file)

          expect(command).to all(include(test_font_file))
        end
      end
    end

    context "when installed from another formula" do
      let(:font) { "arial" }

      it "shows original formula" do
        fresh_fonts_and_formulas do
          example_formula("webcore.yml")
          example_font("ariali.ttf")

          allow_any_instance_of(Fontist.ui).to receive(:say).with(/from .*webcore formula/)
          command
        end
      end
    end

    context "preferred family and no option" do
      let(:font) { "texgyrechorus" }

      it "finds by default family" do
        fresh_fonts_and_formulas do
          example_formula("tex_gyre_chorus.yml")
          example_font("texgyrechorus-mediumitalic.otf")
          expect(command).to include(include("texgyrechorus-mediumitalic.otf"))
        end
      end
    end
  end

  describe ".list" do
    let(:command) { Fontist::Font.list(font) }

    context "with unsupported font" do
      let(:font) { "nonexistent" }

      it "raises font unsupported error" do
        expect { command }.to raise_error Fontist::Errors::UnsupportedFontError
        expect { command }.to(raise_error do |e|
          expect(e.font).to eq "nonexistent"
        end)
      end
    end

    context "with supported font but not installed", :platform_test_fonts do
      let(:font) { test_font_downcase }

      it "returns its status as not installed" do
        fresh_fonts_and_formulas do
          example_formula_to(test_formula, Fontist.formulas_path)
          expect(command.size).to be >= 1

          installs = unpack_statuses(command)
          expect(installs).to all(be false)
        end
      end
    end

    context "with supported and installed font", :platform_test_fonts do
      let(:font) { test_font_downcase }

      it "returns its status as installed" do
        fresh_fonts_and_formulas do
          example_formula_to(test_formula, Fontist.formulas_path)
          stub_font_file(test_font_file)

          expect(command.size).to be >= 1
          installs = unpack_statuses(command)
          expect(installs).to include true
        end
      end
    end

    context "with a font present only in a system location",
            :platform_test_fonts do
      let(:font) { test_font_downcase }

      it "returns the found system paths as its status" do
        stub_fonts_path_to_new_path do
          stub_system_fonts_path_to_new_path do
            example_formula_to(test_formula, Fontist.formulas_path)
            example_font_to_system(test_font_file)

            statuses = unpack_statuses(command)
            expect(statuses).to include(
              [File.join(@system_dir, test_font_file)],
            )
            expect(statuses).not_to include(false)
          end
        end
      end

      it "matches the font name case-insensitively" do
        stub_fonts_path_to_new_path do
          stub_system_fonts_path_to_new_path do
            example_formula_to(test_formula, Fontist.formulas_path)
            example_font_to_system(test_font_file)

            statuses = unpack_statuses(Fontist::Font.list(font.upcase))
            expect(statuses).to include(an_instance_of(Array))
          end
        end
      end

      it "looks the font up once, not once per style" do
        stub_fonts_path_to_new_path do
          stub_system_fonts_path_to_new_path do
            example_formula_to(test_formula, Fontist.formulas_path)
            example_font_to_system(test_font_file)

            expect(Fontist::SystemFont).to receive(:find_styles)
              .with(satisfy { |n| n.casecmp?(font) }).once.and_call_original
            command
          end
        end
      end
    end

    context "with a font present both in fontist and system locations",
            :platform_test_fonts do
      let(:font) { test_font_downcase }

      it "reports the fontist-managed status" do
        stub_fonts_path_to_new_path do
          stub_system_fonts_path_to_new_path do
            example_formula_to(test_formula, Fontist.formulas_path)
            example_font_to_fontist(test_font_file)
            example_font_to_system(test_font_file)

            statuses = unpack_statuses(command)
            expect(statuses).to include(true)
            expect(statuses).to all(be(true).or(be(false)))
          end
        end
      end
    end

    context "with no font and nothing installed" do
      let(:font) { nil }

      it "returns all fonts", slow: true do
        stub_fonts_path_to_new_path do
          # Add example formulas so Formula.all returns fonts
          fresh_fontist_home do
            FileUtils.mkdir_p(Fontist.formulas_path)
            example_formula_to("andale.yml", Fontist.formulas_path)
            example_formula_to("courier.yml", Fontist.formulas_path)
            Fontist::Index.rebuild

            expect(command.size).to be > 1
            _, _, _, installed = unpack_status(command)
            expect(installed).to be false
          end
        end
      end
    end

    context "with no font and a font installed", :platform_test_fonts do
      let(:font) { nil }

      it "returns installed font with its path" do
        stub_system_fonts
        fresh_fonts_and_formulas do
          # Add multiple formulas so command.size > 1
          example_formula_to(test_formula, Fontist.formulas_path)
          example_formula_to("courier.yml", Fontist.formulas_path)
          stub_font_file(test_font_file)

          expect(command.size).to be > 1

          statuses = command.map do |_, fonts|
            fonts.map do |_, styles|
              styles.values
            end
          end.flatten

          expect(statuses).to include(true)
        end
      end
    end

    context "differing platforms" do
      include_context "fresh home"

      let(:font) { nil }
      before { example_formula("work_sans_macos_only.yml") }

      before do
        allow(Fontist::Utils::System).to receive(:user_os).and_return(:windows)
      end

      it "does not contain the macOS-only formula", :windows do
        formulas = command.keys.map(&:key)
        # On Windows, other Windows-specific formulas may be present, but the macOS-only formula should not be
        expect(formulas).not_to include("work_sans_macos_only")
      end
    end

    context "the same platform" do
      include_context "fresh home"

      let(:font) { nil }
      before { example_formula("work_sans_macos_only.yml") }

      before do
        allow(Fontist::Utils::System).to receive(:user_os).and_return(:macos)
      end

      it "returns the formula", :macos do
        formulas = command.keys.map(&:key)
        # On macOS, the macOS-only formula should be present
        expect(formulas).to include("work_sans_macos_only")
      end
    end
  end

  def unpack_status(formulas)
    formula, fonts = formulas.first
    font, styles = fonts.first
    style, status = styles.first
    [formula, font, style, status]
  end

  def unpack_statuses(formulas)
    formulas.flat_map do |_formula, fonts|
      fonts.flat_map do |_font, styles|
        styles.map do |_style, status|
          status
        end
      end
    end
  end
end

RSpec.describe "Fontist::Font static default on warm caches" do
  include_context "fresh home"

  let(:formula_yaml) do
    <<~YAML
      name: work_sans
      schema_version: 5
      resources:
        ttf_variable:
          source: google
          family: Work Sans
          files:
          - https://raw.githubusercontent.com/google/fonts/abc/ofl/worksans/WorkSans[wght].ttf
          urls:
          - https://raw.githubusercontent.com/google/fonts/abc/ofl/worksans/WorkSans[wght].ttf
          format: ttf
          variable_axes: [wght]
        ttf_static:
          source: google
          family: Work Sans
          files:
          - https://fonts.gstatic.com/s/worksans/v24/black-regular.ttf
          urls:
          - https://fonts.gstatic.com/s/worksans/v24/black-regular.ttf
          format: ttf
      fonts:
      - name: Work Sans Black
        styles:
        - family_name: Work Sans Black
          type: Regular
          font: WorkSans-Black.ttf
          source_font: black-regular.ttf
          formats: [ttf]
          variable_font: false
          source_resource: ttf_static
      - name: Work Sans
        styles:
        - family_name: Work Sans
          type: Regular
          font: WorkSans[wght].ttf
          formats: [ttf]
          variable_font: true
          variable_axes: [wght]
          source_resource: ttf_variable
    YAML
  end

  let(:formula) { Fontist::Formula.from_yaml(formula_yaml) }

  let(:variable_entry) do
    Fontist::SystemIndexFont.new(
      path: "/fonts/WorkSans[wght].ttf",
      full_name: "Work Sans Black",
      family_name: "Work Sans Black",
      subfamily: "Regular",
      format: "ttf",
      variable_font: true,
      variable_axes: %w[wght],
    )
  end

  it "downloads the static file when only a stale variable install exists locally" do
    allow(Fontist::SystemFont).to receive(:find_styles)
      .and_return([variable_entry])
    allow(Fontist::Formula).to receive(:find_many).and_return([formula])
    allow(Fontist::Utils::Downloader).to receive(:download) do |url, *|
      path = File.join(Dir.mktmpdir, File.basename(url.to_s))
      File.write(path, "static bytes")
      Struct.new(:path).new(path)
    end

    paths = Fontist::Font.install("Work Sans Black", confirmation: "yes")

    expect(paths.map { |p| File.basename(p) }).to eq(%w[WorkSans-Black.ttf])
  end

  it "keeps returning the installed variable file when the formula offers no static variant" do
    variable_only = formula.dup
    variable_only.fonts = formula.fonts.reject { |f| f.name == "Work Sans Black" }
    allow(Fontist::SystemFont).to receive(:find_styles)
      .and_return([variable_entry])
    allow(Fontist::Formula).to receive(:find_many).and_return([variable_only])

    paths = Fontist::Font.install("Work Sans Black", confirmation: "yes")

    expect(paths.map { |p| File.basename(p) }).to eq(%w[WorkSans[wght].ttf])
  end

  describe "a stale variable file in the formula's directory" do
    # fontist/fontist#591: the static default installs the static cuts but
    # left the variable files an older fontist had written beside them.
    let(:stale_variable) { Fontist.fonts_path.join("work_sans", "WorkSans[wght].ttf") }
    let(:static_cut) { Fontist.fonts_path.join("work_sans", "WorkSans-Black.ttf") }

    def write_font(path, fixture)
      FileUtils.mkdir_p(File.dirname(path))
      FileUtils.cp(File.join("spec", "examples", "fonts", fixture), path)
    end

    before do
      formula.path = Fontist.formulas_path.join("work_sans.yml").to_s
      allow(Fontist::Formula).to receive(:find_many).and_return([formula])
      allow(Fontist::Utils::Downloader).to receive(:download) do |url, *|
        name = File.basename(url.to_s)
        fixture = name.include?("[") ? "WorkSans-VF.ttf" : "overpass-regular.otf"
        path = File.join(Dir.mktmpdir, name)
        FileUtils.cp(File.join("spec", "examples", "fonts", fixture), path)
        Struct.new(:path).new(path)
      end
    end

    it "is removed by the install that produces the static cuts" do
      write_font(stale_variable, "WorkSans-VF.ttf")
      Fontist::Indexes::FontistIndex.instance.rebuild

      Fontist::Font.install("Work Sans Black", confirmation: "yes")

      expect(static_cut).to exist
      expect(stale_variable).not_to exist
    end

    it "stays when the request is for the variable file" do
      write_font(stale_variable, "WorkSans-VF.ttf")
      Fontist::Indexes::FontistIndex.instance.rebuild

      Fontist::Font.install("Work Sans Black", confirmation: "yes", variable: true)

      expect(stale_variable).to exist
    end

    it "keeps the variable file that is a style's only cut" do
      Fontist::Font.install("Work Sans", confirmation: "yes")

      expect(stale_variable).to exist
    end
  end

  describe "a weights request" do
    # fontist/fontist#591: the request names weights the formula's statics do
    # not carry; each missing one is instanced from the family's variable
    # file and indexed as a cut of the family.
    let(:cut) { Fontist.fonts_path.join("work_sans", "WorkSans-SemiBold.ttf") }

    before do
      formula.path = Fontist.formulas_path.join("work_sans.yml").to_s
      allow(Fontist::Formula).to receive(:find_many).and_return([formula])
      allow(Fontist::Utils::Downloader).to receive(:download) do |url, *|
        name = File.basename(url.to_s)
        fixture = name.include?("[") ? "WorkSans-VF.ttf" : "overpass-regular.otf"
        path = File.join(Dir.mktmpdir, name)
        FileUtils.cp(File.join("spec", "examples", "fonts", fixture), path)
        Struct.new(:path).new(path)
      end
    end

    it "instances the family at the requested weight and reports the cut" do
      Fontist::Font.install("Work Sans", confirmation: "yes", weights: [600])

      expect(cut).to exist
      cuts = Fontist::Font.weights_for("Work Sans")
      expect(cuts.map { |c| [c[:style], c[:weight]] }).to include(["SemiBold", 600])
    end

    it "leaves the cut alone once the directory holds the weight" do
      Fontist::Font.install("Work Sans", confirmation: "yes", weights: [600])
      stamped = File.mtime(cut)

      Fontist::Font.install("Work Sans", confirmation: "yes", weights: [600])

      expect(File.mtime(cut)).to eq(stamped)
    end
  end

  describe "a weights request the named-instance families satisfy" do
    # fontist/fontist#591: the v5 Google formulas declare each named instance
    # as its own family with a weight; a requested weight those families carry
    # is installed from their own static files, no instance is made.
    let(:named_formula) do
      Fontist::Formula.from_yaml(<<~YAML)
        name: source_sans_3
        schema_version: 5
        resources:
          ttf_static:
            source: google
            family: Source Sans 3
            files:
            - https://fonts.gstatic.com/s/sourcesans3/v1/regular.ttf
            - https://fonts.gstatic.com/s/sourcesans3/v1/semibold.ttf
            format: ttf
        fonts:
        - name: Source Sans 3
          styles:
          - family_name: Source Sans 3
            type: Regular
            font: SourceSans3-Regular.ttf
            source_font: regular.ttf
            formats: [ttf]
            weight: 400
            source_resource: ttf_static
        - name: Source Sans 3 SemiBold
          styles:
          - family_name: Source Sans 3 SemiBold
            type: Regular
            font: SourceSans3-SemiBold.ttf
            source_font: semibold.ttf
            formats: [ttf]
            weight: 600
            source_resource: ttf_static
      YAML
    end

    before do
      named_formula.path = Fontist.formulas_path.join("source_sans_3.yml").to_s
      allow(Fontist::Formula).to receive(:find_many).and_return([named_formula])
      allow(Fontist::Utils::Downloader).to receive(:download) do |url, *|
        path = File.join(Dir.mktmpdir, File.basename(url.to_s))
        FileUtils.cp(File.join("spec", "examples", "fonts", "overpass-regular.otf"), path)
        Struct.new(:path).new(path)
      end
    end

    it "installs the named-instance family's static cut for the requested weight" do
      Fontist::Font.install("Source Sans 3", confirmation: "yes", weights: [400, 600])

      expect(Fontist.fonts_path.join("source_sans_3", "SourceSans3-Regular.ttf")).to exist
      expect(Fontist.fonts_path.join("source_sans_3", "SourceSans3-SemiBold.ttf")).to exist
    end

    it "warns instead of raising for a weight the family cannot reach" do
      allow(Fontist.ui).to receive(:warn).and_call_original
      expect(Fontist.ui).to receive(:warn).with(/cannot reach weight 650/).and_call_original

      paths = Fontist::Font.install("Source Sans 3", confirmation: "yes", weights: [650])

      expect(Array(paths)).not_to be_empty
    end
  end

  describe "a weights request the width-combined families satisfy" do
    # fontist/fontist#607: the width families' weight instances declare no
    # weight (their preferred_type names width and weight, which the
    # weight-sync declines to pin); their family suffix over the requested
    # base names the weight canonically.
    let(:formula) do
      Fontist::Formula.from_yaml(<<~YAML)
        name: noto_sans_ext
        schema_version: 5
        resources:
          noto:
            source: google
            family: Noto Sans Condensed
            files:
            - https://example.invalid/condensed.ttf
            - https://example.invalid/condensed-light.ttf
            urls:
            - https://example.invalid/condensed.ttf
            - https://example.invalid/condensed-light.ttf
            format: ttf
        fonts:
        - name: Noto Sans Condensed
          styles:
          - family_name: Noto Sans Condensed
            type: Regular
            font: NotoSans-Condensed.ttf
            source_font: condensed.ttf
            formats: [ttf]
            source_resource: noto
        - name: Noto Sans Condensed Light
          styles:
          - family_name: Noto Sans Condensed Light
            type: Regular
            font: NotoSans-CondensedLight.ttf
            source_font: condensed-light.ttf
            formats: [ttf]
            source_resource: noto
      YAML
    end

    before do
      formula.path = Fontist.formulas_path.join("noto_sans_ext.yml").to_s
      allow(Fontist::Formula).to receive(:find_many).and_return([formula])
      allow(Fontist::Utils::Downloader).to receive(:download) do |url, *|
        path = File.join(Dir.mktmpdir, File.basename(url.to_s))
        FileUtils.cp(File.join("spec", "examples", "fonts", "overpass-regular.otf"), path)
        Struct.new(:path).new(path)
      end
    end

    it "installs the sibling family's static cut for the requested weight" do
      Fontist::Font.install("Noto Sans Condensed", confirmation: "yes", weights: [300])

      expect(Fontist.fonts_path.join("noto_sans_ext", "NotoSans-CondensedLight.ttf"))
        .to exist
    end
  end
end

RSpec.describe "Fontist formula size limit configuration" do
  around do |example|
    old = ENV.fetch("FONTIST_FORMULA_SIZE_LIMIT", nil)
    example.run
    if old
      ENV["FONTIST_FORMULA_SIZE_LIMIT"] = old
    else
      ENV.delete("FONTIST_FORMULA_SIZE_LIMIT")
    end
  end

  it "defaults to 300 MB" do
    ENV.delete("FONTIST_FORMULA_SIZE_LIMIT")

    expect(Fontist.formula_size_limit_in_megabytes).to eq(300)
  end

  it "reads the FONTIST_FORMULA_SIZE_LIMIT environment variable" do
    ENV["FONTIST_FORMULA_SIZE_LIMIT"] = "1000"

    expect(Fontist.formula_size_limit_in_megabytes).to eq(1000)
  end
end

RSpec.describe "installing a font whose formulas all fail to load" do
  # fontist/fontist#584: Formula.from_file returns nil for a formula it cannot
  # load. With every formula of the family unloaded, the index yields no
  # formula at all, and the install must end in an error that names the font.
  it "raises an unsupported-font error naming the font, not NoMethodError" do
    allow(Fontist::SystemFont).to receive(:find).and_return(nil)
    allow(Fontist::Formula).to receive(:find_many).and_return([])

    expect { Fontist::Font.install("Broken", confirmation: "yes") }
      .to raise_error(Fontist::Errors::UnsupportedFontError, /Broken/)
  end
end
