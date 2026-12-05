require "spec_helper"

RSpec.describe Fontist::Manifest do
  describe "parsing" do
    let(:manifest_path) { "spec/examples/manifests/mscorefonts.yml" }
    it "round-trips" do
      content = "---\n#{File.read(manifest_path).split("---\n").last}"
      manifest = described_class.from_yaml(content)
      expect(manifest.to_yaml).to eq(content)
    end
  end

  describe ".from_yaml" do
    let(:instance) { described_class.from_yaml(manifest) }

    context "empty manifest" do
      let(:manifest) { {}.to_yaml }

      it "returns empty result" do
        no_fonts do
          expect(instance).to be_empty
        end
      end
    end

    context "manifest given" do
      let(:manifest) { { "Andale Mono" => ["Regular"] }.to_yaml }

      it "deserialize correctly" do
        no_fonts do
          example_font_to_fontist("AndaleMo.TTF")
          expect(instance.first.name).to eq("Andale Mono")
          expect(instance.first.styles).to eq(["Regular"])
        end
      end
    end
  end

  describe "install" do
    describe ".from_hash" do
      include_context "fresh home"
      let(:test_formula) { Fontist::Test::PlatformFonts.installable_test_formula }
      let(:test_font) { Fontist::Test::PlatformFonts.installable_test_font }
      before { example_formula(test_formula) }

      # Clean up any Andale Mono fonts before each test to prevent
      # state pollution from previous tests in the same fresh_home context
      before do
        font_path = Fontist.fonts_path.join("andale")
        FileUtils.rm_rf(font_path)

        # Also remove any Andale font files by globbing
        Dir.glob(Fontist.fonts_path.join("**", "*.ttf")).each do |file|
          FileUtils.rm_rf(file) if file.include?("andale") || file.include?("Andale")
        end

        # Reset ALL caches
        Fontist::SystemFont.reset_font_paths_cache
        Fontist::SystemFont.disable_find_styles_cache
        Fontist::Indexes::FontistIndex.reset_cache
        Fontist::Indexes::UserIndex.reset_cache
        Fontist::Indexes::SystemIndex.reset_cache
        Fontist::Index.reset_cache
        Fontist::SystemIndex.reset_cache
      end

      let(:instance) { described_class.from_hash(manifest).install }
      let(:manifest) { { test_font => "Regular" } }

      context "confirmation option passed" do
        let(:instance) do
          described_class.from_hash(manifest).install(confirmation: "yes")
        end

        it "accepts it with no error" do
          expect { instance }.not_to raise_error
        end
      end

      context "unsupported font" do
        let(:manifest) { { "Non-existing Font" => ["Regular"] } }

        it "raises non-supported font error" do
          expect { instance }.to raise_error Fontist::Errors::UnsupportedFontError
          expect { instance }.to(
            raise_error { |e| expect(e.font).to eq "Non-existing Font" },
          )
        end
      end

      context "fonts platform validation" do
        let(:manifest) { { "STIX Two Math" => nil } }
        before { example_formula("stix.yml") }

        it "installs 'STIX Two Math' font without any error" do
          expect { instance }.not_to raise_error
        end
      end

      context "incompatible platform" do
        let(:manifest) { { "Work Sans" => nil } }
        before do
          skip "The font is already available on macOS" if Fontist::Utils::System.user_os == :macos

          example_formula("work_sans_macos_only.yml")
        end

        it "raises PlatformMismatchError" do
          expect { instance }.to raise_error(Fontist::Errors::PlatformMismatchError)
        end
      end

      context "requires license confirmation and no flag passed",
              windows: false do
        it "raises licensing error" do
          # Explicitly rebuild the index to ensure the formula is found
          Fontist::Index.rebuild

          # Stub the UI class method to return "no" instead of prompting, which will
          # cause the license check to raise LicensingError. This simulates the
          # user rejecting the license agreement.
          allow(Fontist::Utils::UI).to receive(:ask).and_return("no")

          # The install method defaults to confirmation: "no"
          # This should raise LicensingError when the font requires a license
          expect { instance }.to raise_error Fontist::Errors::LicensingError
        end
      end

      context "confirmation option passed as no", windows: false do
        let(:instance) do
          described_class.from_hash(manifest).install(confirmation: "no")
        end

        it "raises licensing error" do
          # Explicitly rebuild the index to ensure the formula is found
          Fontist::Index.rebuild

          # Stub the UI class method to return "no" instead of prompting, which will
          # cause the license check to raise LicensingError. This simulates the
          # user rejecting the license agreement.
          allow(Fontist::Utils::UI).to receive(:ask).and_return("no")

          # Explicit confirmation: "no" should raise LicensingError
          expect { instance }.to raise_error Fontist::Errors::LicensingError
        end
      end

      context "no_progress option passed" do
        it "accepts it with no error" do
          expect do
            described_class.from_hash(manifest,
                                      no_progress: true,
                                      confirmation: "yes")
          end.not_to raise_error
        end
      end

      context "preferred family and no option" do
        let(:manifest) { { "TeXGyreChorus" => nil } }
        before { example_formula("tex_gyre_chorus.yml") }

        it "installs by default family" do
          expect { instance }.not_to raise_error
        end
      end

      context "with location parameter" do
        let(:manifest) { { "Andale Mono" => "Regular" } }
        before { example_formula("andale.yml") }

        context "valid locations" do
          it "installs all fonts to user location" do
            # Verify the operation completes successfully
            # (we don't need to stub paths for this test since fresh_home already provides isolation)
            result = described_class.from_hash(manifest)
              .install(confirmation: "yes", location: :user)

            # Verify installation succeeded and returns a response
            expect(result).to be_a(Fontist::ManifestResponse)
            expect(result.fonts).not_to be_empty
          end

          it "installs all fonts to system location" do
            # For system location, we need to stub the system fonts path
            # to avoid permission errors
            stub_system_fonts_path_to_new_path do
              result = described_class.from_hash(manifest)
                .install(confirmation: "yes", location: :system)

              # Verify installation succeeded - result should be a ManifestResponse or Manifest
              # (If fonts have empty paths, to_response returns Manifest instead)
              expect([Fontist::ManifestResponse,
                      Fontist::Manifest]).to include(result.class)
              expect(result.fonts).not_to be_empty
            end
          end

          it "installs all fonts to fontist location" do
            # Use the default fontist location
            result = described_class.from_hash(manifest)
              .install(confirmation: "yes", location: :fontist)

            # Verify installation succeeded
            expect(result).to be_a(Fontist::ManifestResponse)
            expect(result.fonts).not_to be_empty
          end
        end

        context "invalid locations" do
          it "shows error for invalid location but proceeds" do
            # Capture UI output to verify error is shown
            error_output = []
            allow(Fontist.ui).to receive(:error) { |msg| error_output << msg }

            result = described_class.from_hash(manifest)
              .install(confirmation: "yes", location: :invalid)

            # Verify installation still completes despite invalid location
            expect(result).to be_a(Fontist::ManifestResponse)
            # Verify error was shown
            expect(error_output).to be_any
            expect(error_output.join).to include("Invalid install location")
          end

          it "raises ArgumentError for string location parameter" do
            expect do
              described_class.from_hash(manifest)
                .install(confirmation: "yes", location: "user")
            end.to raise_error(ArgumentError, /location must be a Symbol/)
          end

          it "raises ArgumentError for custom path (string)" do
            expect do
              described_class.from_hash(manifest)
                .install(confirmation: "yes", location: "/custom/path")
            end.to raise_error(ArgumentError, /location must be a Symbol/)
          end
        end

        context "location applied to all fonts" do
          let(:manifest) do
            { "Andale Mono" => "Regular",
              "Courier New" => "Bold" }
          end
          before { example_formula("courier.yml") }

          it "passes location to each font installation" do
            # Verify that when installing with location: :user,
            # the installation succeeds and returns both fonts
            result = described_class.from_hash(manifest)
              .install(confirmation: "yes", location: :user)

            # Verify installation succeeded for both fonts
            expect(result).to be_a(Fontist::ManifestResponse)
            expect(result.fonts.count).to eq(2)

            # Verify that each font has installation results (styles with paths)
            result.fonts.each do |font_response|
              expect(font_response.styles).not_to be_empty
              # Each style should have paths
              font_response.styles.each do |style|
                expect(style.paths).not_to be_empty if style.respond_to?(:paths)
              end
            end
          end
        end
      end
    end
  end

  describe "performance optimizations" do
    include_context "fresh home"
    before { example_formula("andale.yml") }

    describe ".with_performance_optimizations" do
      it "enables read-only mode during the block and clears it afterwards" do
        fontist_index = Fontist::Indexes::FontistIndex.instance
        user_index = Fontist::Indexes::UserIndex.instance
        system_index = Fontist::Indexes::SystemIndex.instance

        described_class.with_performance_optimizations do
          expect(fontist_index.instance_variable_get(:@collection).instance_variable_get(:@read_only_mode))
            .to be true
          expect(user_index.instance_variable_get(:@collection).instance_variable_get(:@read_only_mode))
            .to be true
          expect(system_index.instance_variable_get(:@collection).instance_variable_get(:@read_only_mode))
            .to be true
        end

        # After the block, the flag must be cleared so subsequent index
        # operations re-check whether the on-disk index is up to date.
        # See: https://github.com/fontist/fontist/issues/418
        expect(fontist_index.instance_variable_get(:@collection).instance_variable_get(:@read_only_mode))
          .to be false
        expect(user_index.instance_variable_get(:@collection).instance_variable_get(:@read_only_mode))
          .to be false
        expect(system_index.instance_variable_get(:@collection).instance_variable_get(:@read_only_mode))
          .to be false
      end

      it "clears read-only mode even when the block raises" do
        fontist_index = Fontist::Indexes::FontistIndex.instance
        user_index = Fontist::Indexes::UserIndex.instance
        system_index = Fontist::Indexes::SystemIndex.instance

        expect do
          described_class.with_performance_optimizations { raise "boom" }
        end.to raise_error(RuntimeError, "boom")

        expect(fontist_index.instance_variable_get(:@collection).instance_variable_get(:@read_only_mode))
          .to be false
        expect(user_index.instance_variable_get(:@collection).instance_variable_get(:@read_only_mode))
          .to be false
        expect(system_index.instance_variable_get(:@collection).instance_variable_get(:@read_only_mode))
          .to be false
      end

      it "enables caching for find_styles lookups" do
        # Verify caching is disabled initially
        expect(Fontist::SystemFont.instance_variable_get(:@find_styles_cache_enabled))
          .to be false

        # Run the optimization block
        described_class.with_performance_optimizations do
          # Verify caching is enabled during execution
          expect(Fontist::SystemFont.instance_variable_get(:@find_styles_cache_enabled))
            .to be true
        end

        # Verify caching is disabled after execution
        expect(Fontist::SystemFont.instance_variable_get(:@find_styles_cache_enabled))
          .to be false
      end

      it "disables caching after execution even if error occurs" do
        # Enable caching before the test to simulate a pre-enabled state
        Fontist::SystemFont.enable_find_styles_cache
        expect(Fontist::SystemFont.instance_variable_get(:@find_styles_cache_enabled))
          .to be true

        error_raised = false
        begin
          described_class.with_performance_optimizations do
            raise "Test error"
          end
        rescue RuntimeError => e
          error_raised = true
          expect(e.message).to eq("Test error")
        end

        expect(error_raised).to be true

        # Verify caching was disabled despite the error
        expect(Fontist::SystemFont.instance_variable_get(:@find_styles_cache_enabled))
          .to be false
      end
    end

    describe "manifest compilation with optimizations" do
      it "compiles from_file successfully with optimizations" do
        manifest_path = File.join("spec", "examples", "manifests",
                                  "mscorefonts.yml")

        expect { described_class.from_file(manifest_path) }.not_to raise_error

        # Read-only mode is scoped to the compilation block and must be
        # cleared after the call so later operations don't see a stale flag.
        # See: https://github.com/fontist/fontist/issues/418
        fontist_index = Fontist::Indexes::FontistIndex.instance
        user_index = Fontist::Indexes::UserIndex.instance
        system_index = Fontist::Indexes::SystemIndex.instance

        expect(fontist_index.instance_variable_get(:@collection).instance_variable_get(:@read_only_mode))
          .to be false
        expect(user_index.instance_variable_get(:@collection).instance_variable_get(:@read_only_mode))
          .to be false
        expect(system_index.instance_variable_get(:@collection).instance_variable_get(:@read_only_mode))
          .to be false
      end

      it "compiles from_hash successfully with optimizations" do
        manifest = { "Andale Mono" => "Regular" }

        expect { described_class.from_hash(manifest) }.not_to raise_error

        fontist_index = Fontist::Indexes::FontistIndex.instance
        user_index = Fontist::Indexes::UserIndex.instance
        system_index = Fontist::Indexes::SystemIndex.instance

        expect(fontist_index.instance_variable_get(:@collection).instance_variable_get(:@read_only_mode))
          .to be false
        expect(user_index.instance_variable_get(:@collection).instance_variable_get(:@read_only_mode))
          .to be false
        expect(system_index.instance_variable_get(:@collection).instance_variable_get(:@read_only_mode))
          .to be false
      end

      it "uses performance optimizations during to_response" do
        no_fonts do
          # Create a manifest object without going through from_hash
          # to avoid consuming the optimization in from_hash
          manifest = described_class.from_yaml({ "Andale Mono" => "Regular" }.to_yaml)

          # Install the font first so that to_response doesn't short-circuit
          # (to_response returns early if fonts aren't installed)
          example_font_to_fontist("AndaleMo.TTF")

          Fontist::Indexes::FontistIndex.instance.reset_cache
          Fontist::Indexes::UserIndex.instance.reset_cache
          Fontist::Indexes::SystemIndex.instance.reset_cache

          expect { manifest.to_response }.not_to raise_error

          fontist_index = Fontist::Indexes::FontistIndex.instance
          user_index = Fontist::Indexes::UserIndex.instance
          system_index = Fontist::Indexes::SystemIndex.instance

          expect(fontist_index.instance_variable_get(:@collection).instance_variable_get(:@read_only_mode))
            .to be false
          expect(user_index.instance_variable_get(:@collection).instance_variable_get(:@read_only_mode))
            .to be false
          expect(system_index.instance_variable_get(:@collection).instance_variable_get(:@read_only_mode))
            .to be false
        end
      end
    end
  end

  # Regression tests for https://github.com/fontist/fontist/issues/418
  #
  # The bug: when the on-disk system/fontist index file doesn't exist yet,
  # `SystemIndexFontCollection.from_file` returns a collection with
  # `fonts == []`. `Manifest.with_performance_optimizations` then sets the
  # read-only flag *before* anything has been built, and the read-only fast
  # path returned the empty fonts array without ever building the index —
  # so `find("Arial", nil)` returned nil, and `style_paths` raised
  # `MissingFontError`. This was the actual cause of spurious "font is
  # missing" reports in metanorma CI on Windows.
  describe "fresh-index lookup (issue #418)" do
    include_context "fresh home"

    before { example_formula("andale.yml") }

    it "builds the index and finds the font on the first locations lookup" do
      # Make AndaleMo.TTF visible as a system font in the stubbed system dir.
      stub_system_fonts_path_to_new_path do
        example_font_to_system("AndaleMo.TTF")

        # Force a truly cold state: no index file on disk, fresh singletons,
        # so the collection starts with fonts == [] rather than a populated
        # array. This is the exact condition the bug triggers under.
        FileUtils.rm_f(Fontist.system_index_path.to_s)
        FileUtils.rm_f(Fontist.fontist_index_path.to_s)
        FileUtils.rm_f(Fontist.user_index_path.to_s)
        Fontist::Indexes::FontistIndex.reset_cache
        Fontist::Indexes::UserIndex.reset_cache
        Fontist::Indexes::SystemIndex.reset_cache

        expect do
          described_class.from_hash({ "Andale Mono" => nil }, locations: true)
        end.not_to raise_error
      end
    end

    it "lets a subsequent locations lookup see freshly installed fonts" do
      # Simulates the metanorma flow: install first, then immediately call
      # from_hash(locations: true) for the same manifest. Before the fix,
      # the read-only-mode leak from the install call could leave the
      # singletons stale and the lookup would fail on Windows.
      described_class.from_hash({ "Andale Mono" => "Regular" })
        .install(confirmation: "yes")

      expect do
        described_class.from_hash({ "Andale Mono" => "Regular" },
                                  locations: true)
      end.not_to raise_error
    end
  end

  # Regression test: under the read-only fast path used by
  # `with_performance_optimizations`, repeated manifest lookups in the same
  # process must not re-invoke `SystemIndexFontCollection#build` for each
  # font/style row. Before the fix, an index whose `fonts` was empty (e.g.
  # `FontistIndex` on a fresh runner) would fall through the fast path and
  # rebuild on every lookup, multiplying CI render time by 10-25x. See the
  # bipm-ubuntu run on metanorma-cli PR #413 vs the prior baseline.
  describe "read-only fast path does not rebuild indexes per lookup" do
    include_context "fresh home"

    before { example_formula("andale.yml") }

    it "calls build at most once per index across many locations lookups" do
      stub_system_fonts_path_to_new_path do
        example_font_to_system("AndaleMo.TTF")

        # Cold state — no on-disk index files, fresh singletons.
        FileUtils.rm_f(Fontist.system_index_path.to_s)
        FileUtils.rm_f(Fontist.fontist_index_path.to_s)
        FileUtils.rm_f(Fontist.user_index_path.to_s)
        Fontist::Indexes::FontistIndex.reset_cache
        Fontist::Indexes::UserIndex.reset_cache
        Fontist::Indexes::SystemIndex.reset_cache

        # Spy on every SystemIndexFontCollection instance for the duration
        # of this example.
        build_calls = 0
        allow_any_instance_of(Fontist::SystemIndexFontCollection)
          .to receive(:build).and_wrap_original do |orig, *args, **kw|
            build_calls += 1
            orig.call(*args, **kw)
          end

        manifest = { "Andale Mono" => nil }

        # First call primes the indexes via the eager cold-start build in
        # BaseFontCollectionIndex#collection.
        described_class.from_hash(manifest, locations: true)
        primed_calls = build_calls

        # Subsequent calls must not trigger additional builds. We do 10
        # rounds to amplify any per-lookup rebuild regression.
        10.times do
          described_class.from_hash(manifest, locations: true)
        end

        expect(build_calls).to eq(primed_calls),
                               "expected no additional `build` calls after the cold-start " \
                               "prime, got #{build_calls - primed_calls} extra " \
                               "(primed=#{primed_calls}, total=#{build_calls})"
      end
    end
  end

  describe "font options in an entry" do
    let(:manifest) do
      <<~YAML
        Lato:
        - Regular
        Space Mono:
          styles: [Regular]
          format: woff2
          collection_index: 1
        Mona Sans:
          instance: wght=300
      YAML
    end

    it "reads the options next to the styles" do
      fonts = described_class.from_yaml(manifest).fonts

      expect(fonts.map { |f| [f.name, f.styles, f.format, f.collection_index] })
        .to eq([["Lato", ["Regular"], nil, nil],
                ["Space Mono", ["Regular"], "woff2", 1],
                ["Mona Sans", nil, nil, nil]])
      expect(fonts.last.format_spec.instance).to eq("wght=300")
    end

    it "passes the options to the font install" do
      allow(Fontist::Formula).to receive(:find_many).and_return([])
      allow(Fontist::Font).to receive(:install)

      described_class.from_yaml(manifest).install(confirmation: "yes")

      woff2_spec = having_attributes(format: "woff2", collection_index: 1)
      expect(Fontist::Font).to have_received(:install)
        .with("Space Mono", hash_including(format_spec: woff2_spec))
      expect(Fontist::Font).to have_received(:install)
        .with("Lato", hash_including(
                        format_spec: having_attributes(format: nil),
                      ))
    end

    it "accepts the same entry from a Ruby hash with symbol keys" do
      allow_any_instance_of(described_class)
        .to receive(:to_response) { |manifest, **| manifest }

      manifest = described_class.from_hash("Space Mono" => { format: "woff2" })

      expect(manifest.fonts.map { |f| [f.name, f.format] })
        .to eq([["Space Mono", "woff2"]])
    end

    it "reads variable: false and all_variants: true options" do
      manifest = described_class.from_yaml(<<~YAML)
        Work Sans Black:
          styles: [Regular, Italic]
          variable: false
        Work Sans:
          styles: [Regular]
          all_variants: true
      YAML

      black, base = manifest.fonts
      expect(black.variable).to be false
      expect(black.format_spec.static_requested?).to be true
      expect(base.all_variants).to be true
      expect(base.format_spec.all_variants).to be true
    end

    it "accepts variable and all_variants from a Ruby hash with symbol keys" do
      manifest = described_class.from_hash(
        "Work Sans Black" => { variable: false },
        "Work Sans" => { all_variants: true },
      )

      expect(manifest.fonts.map { |f| [f.name, f.variable, f.all_variants] })
        .to eq([["Work Sans Black", false, false],
                ["Work Sans", nil, true]])
    end

    it "rejects an unknown option" do
      expect { described_class.from_yaml("Lato:\n  formt: woff2\n") }
        .to raise_error(Fontist::Errors::ManifestCouldNotBeReadError, /formt/)
    end
  end

  describe "global static/variant flags" do
    let(:manifest) do
      described_class.from_yaml(<<~YAML)
        Work Sans Black:
        - Regular
        Work Sans:
          styles: [Regular]
          variable: true
      YAML
    end

    it "applies --static to fonts without an explicit variable value" do
      manifest.fonts.each do |font|
        font.variable = false if font.variable.nil?
      end

      requested, explicit = manifest.fonts
      expect(requested.name).to eq("Work Sans Black")
      expect(requested.format_spec.static_requested?).to be true
      expect(explicit.variable).to be true
    end

    it "applies --both to fonts without an explicit all_variants value" do
      manifest.fonts.each do |font|
        font.all_variants = true unless font.all_variants
      end

      expect(manifest.fonts.map { |f| f.format_spec.all_variants })
        .to all(be true)
    end
  end

  describe "install decision honors the format spec" do
    def indexed_font(variable:)
      Fontist::SystemIndexFont.new(
        path: "/fonts/WorkSans-SemiBold.ttf",
        full_name: "Work Sans SemiBold",
        family_name: "Work Sans SemiBold",
        subfamily: "Regular",
        format: "ttf",
        variable_font: variable,
        variable_axes: variable ? %w[wght] : nil,
      )
    end

    it "installs when only a variable named instance resolves a variable: false request" do
      allow(Fontist::SystemFont).to receive(:find_styles)
        .and_return([indexed_font(variable: true)])
      allow(Fontist::Formula).to receive(:find_many).and_return([])
      allow(Fontist::Font).to receive(:install)

      described_class.from_yaml(<<~YAML)
        Work Sans SemiBold:
          styles: [Regular]
          variable: false
      YAML
        .install

      expect(Fontist::Font).to have_received(:install)
        .with("Work Sans SemiBold", hash_including(force: true))
    end

    it "skips installation when a static file resolves a variable: false request" do
      allow(Fontist::SystemFont).to receive(:find_styles)
        .and_return([indexed_font(variable: false)])
      allow(Fontist::Font).to receive(:install)

      described_class.from_yaml(<<~YAML)
        Work Sans SemiBold:
          styles: [Regular]
          variable: false
      YAML
        .install

      expect(Fontist::Font).not_to have_received(:install)
    end

    it "skips installation when no constraint is set and any match resolves" do
      allow(Fontist::SystemFont).to receive(:find_styles)
        .and_return([indexed_font(variable: true)])
      allow(Fontist::Font).to receive(:install)

      described_class.from_yaml("Work Sans SemiBold:\n- Regular\n").install

      expect(Fontist::Font).not_to have_received(:install)
    end
  end

  describe "static default on warm caches" do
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

    let(:formula_yaml) do
      <<~YAML
        name: work_sans
        schema_version: 5
        resources:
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
      YAML
    end

    it "installs the static file when only a stale variable install resolves" do
      allow(Fontist::SystemFont).to receive(:find_styles)
        .and_return([variable_entry])
      allow(Fontist::Formula).to receive(:find_many) do |_name|
        [Fontist::Formula.from_yaml(formula_yaml)]
      end
      allow(Fontist::Font).to receive(:install)

      described_class.from_yaml(<<~YAML)
        Work Sans Black:
        - Regular
      YAML
        .install

      expect(Fontist::Font).to have_received(:install)
        .with("Work Sans Black", hash_including(force: true))
    end
  end
end

RSpec.describe "a manifest entry naming weights" do
  # fontist/fontist#591: the caller states the weights its stylesheets use.
  it "carries them into the font's format spec" do
    manifest = Fontist::Manifest.from_yaml(<<~YAML)
      Work Sans:
        weights: [600, 800]
    YAML

    font = manifest.fonts.first
    expect(font.styles).to be_nil
    expect(font.weights).to eq([600, 800])
    expect(font.format_spec.weights).to eq([600, 800])
  end
end
