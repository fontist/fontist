require "spec_helper"
require "fontisan"
require "digest"

RSpec.describe Fontist::Css do
  let(:fixtures) { File.expand_path("../fixtures/fonts", __dir__) }
  let(:examples) { File.expand_path("../examples/fonts", __dir__) }
  let(:probe_source) { File.join(examples, "overpass-regular.otf") }
  let(:variable_source) { File.join(fixtures, "VariableAxes.otf") }

  def install_real_font(dir, name, source)
    target = Fontist.fonts_path.join(dir, name)
    FileUtils.mkdir_p(target.dirname)
    FileUtils.cp(source, target)
    target
  end

  def install_probe
    install_real_font("unicode_probe", "UnicodeProbe.otf", probe_source)
  end

  def install_variable_axes
    install_real_font("variable_axes", "VariableAxes.otf", variable_source)
  end

  def font_faces(css)
    css.scan(/@font-face \{\n(.*?)\n\}/m).map do |match|
      match.first.lines.to_h do |line|
        key, value = line.strip.split(": ", 2)
        [key, value.to_s.chomp(";")]
      end
    end
  end

  def tree_digest(dir)
    Dir.glob(File.join(dir, "**", "*")).select { |path| File.file?(path) }
      .sort.to_h do |path|
      [path.delete_prefix("#{dir}/"), Digest::SHA256.file(path).hexdigest]
    end
  end

  def source_codepoints(path)
    Fontisan::FontLoader.load(path).table("cmap").unicode_mappings.keys.sort
  end

  css_it "emits variable-font weight, stretch and style ranges",
         formulas: %w[variable_axes] do
    install_variable_axes
    with_out_dir do |out|
      css_path = described_class.local("Variable Axes", output_dir: out)

      css = File.read(css_path)
      expect(css).to include("font-weight: 100 900;")
      expect(css).to include("font-stretch: 75% 100%;")
      expect(css).to include("font-style: oblique -10deg 0deg;")
      expect(css).to include(%{url("VariableAxes.otf") format("opentype")})
      expect(File.binread(File.join(out, "VariableAxes.otf"), 4)).to eq("OTTO")
    end
  end

  css_it "handles multiple formats and prefers woff2 in the src list",
         formulas: %w[unicode_probe] do
    install_probe
    with_out_dir do |out|
      css_path = described_class.local(
        "Unicode Probe", output_dir: out, font_format: "woff2,woff"
      )

      css = File.read(css_path)
      expect(css).to include(
        'src: url("UnicodeProbe.woff2") format("woff2"), ' \
        'url("UnicodeProbe.woff") format("woff");',
      )
      expect(File.binread(File.join(out, "UnicodeProbe.woff2"),
                          4)).to eq("wOF2")
      expect(File.binread(File.join(out, "UnicodeProbe.woff"), 4)).to eq("wOFF")
    end
  end

  css_it "produces byte-identical woff2 output across runs",
         formulas: %w[unicode_probe] do
    install_probe
    digests = Dir.mktmpdir("fontist-css-det") do |root|
      first = File.join(root, "first")
      second = File.join(root, "second")
      described_class.local("Unicode Probe", output_dir: first,
                                             font_format: "woff2")
      described_class.local("Unicode Probe", output_dir: second,
                                             font_format: "woff2")
      [tree_digest(first), tree_digest(second)]
    end
    expect(digests.first.keys).to include("fonts.css", "UnicodeProbe.woff2")
    expect(digests.first).to eq(digests.last)
  end

  css_it "splits a face into unicode-range subsets of standard blocks",
         formulas: %w[unicode_probe] do
    installed = install_probe
    codepoints = source_codepoints(installed)
    with_out_dir do |out|
      css_path = described_class.local("Unicode Probe", output_dir: out,
                                                        unicode_ranges: true)
      css = File.read(css_path)
      faces = font_faces(css)

      expect(faces.size).to be > 1
      expect(faces.map { |face| face["unicode-range"] }).to all(be_a(String))
      expect(Dir.children(out)).to include("UnicodeProbe-latin.otf",
                                           "UnicodeProbe-latin-ext.otf",
                                           "UnicodeProbe-punctuation.otf")

      latin = faces.find do |face|
        face["src"].include?("UnicodeProbe-latin.otf")
      end
      expected_latin = codepoints.select { |cp| cp <= 0xFF }
      expect(latin["unicode-range"])
        .to eq(Fontist::Css::UnicodeRanges.compact(expected_latin))
      latin_keys = source_codepoints(File.join(out, "UnicodeProbe-latin.otf"))
      expect(expected_latin - latin_keys).to be_empty
      expect(File.binread(File.join(out, "UnicodeProbe-latin.otf"), 4))
        .to eq("OTTO")

      # The unicode-range descriptors partition the source codepoints: every
      # codepoint is served by exactly one subset rule.
      covered = faces.flat_map do |face|
        ranges = Fontist::Css::UnicodeRanges.parse_ranges(face["unicode-range"])
        ranges.flat_map { |first, last| (first..last).to_a }
      end
      expect(covered.sort).to eq(codepoints)
      expect(covered.uniq.size).to eq(covered.size)
    end
  end

  css_it "supports explicit unicode ranges with deterministic woff2 subsets",
         formulas: %w[unicode_probe] do
    install_probe
    digests = Dir.mktmpdir("fontist-css-subset-det") do |root|
      first = File.join(root, "first")
      second = File.join(root, "second")
      ranges = ["U+0041-005A"]
      css = described_class.local(
        "Unicode Probe",
        output_dir: first,
        font_format: "woff2",
        unicode_ranges: ranges,
      )
      described_class.local(
        "Unicode Probe",
        output_dir: second,
        font_format: "woff2",
        unicode_ranges: ranges,
      )
      faces = font_faces(File.read(css))
      expect(faces.size).to eq(1)
      expect(faces.first["unicode-range"]).to eq("U+0041-005A")
      expect(faces.first["src"]).to include(
        %{url("UnicodeProbe-u0041-005a.woff2") format("woff2")},
      )
      subset = File.join(first, "UnicodeProbe-u0041-005a.woff2")
      expect(File.binread(subset, 4)).to eq("wOF2")
      [tree_digest(first), tree_digest(second)]
    end
    expect(digests.first.keys.sort).to eq(
      ["UnicodeProbe-u0041-005a.woff2", "fonts.css"],
    )
    expect(digests.first).to eq(digests.last)
  end

  css_it "keeps variable descriptors on unicode-range subset rules",
         formulas: %w[variable_axes] do
    install_variable_axes
    with_out_dir do |out|
      css_path = described_class.local(
        "Variable Axes", output_dir: out, unicode_ranges: ["U+0041-005A"]
      )

      face = font_faces(File.read(css_path)).first
      expect(face["font-weight"]).to eq("100 900")
      expect(face["font-stretch"]).to eq("75% 100%")
      expect(face["font-style"]).to eq("oblique -10deg 0deg")
      expect(face["unicode-range"]).to eq("U+0041-005A")
      expect(face["src"]).to include(
        %{url("VariableAxes-u0041-005a.otf") format("opentype")},
      )
    end
  end

  css_it "works through the CLI with --unicode-range and --unicode-ranges",
         formulas: %w[unicode_probe] do
    install_probe
    with_out_dir do |out|
      status, stdout, stderr = run_css(
        "Unicode Probe", "--local", "--output-dir", out,
        "--unicode-range", "U+0041-005A"
      )
      expect([status, stderr]).to eq([0, ""])
      expect(stdout).to eq("#{File.join(out, 'fonts.css')}\n")
      expect(File.read(File.join(out, "fonts.css")))
        .to include("unicode-range: U+0041-005A;")

      out2 = "#{out}-blocks"
      status2, stdout2, stderr2 = run_css(
        "Unicode Probe", "--local", "--output-dir", out2,
        "--unicode-ranges"
      )
      expect([status2, stderr2]).to eq([0, ""])
      expect(stdout2).to eq("#{File.join(out2, 'fonts.css')}\n")
      blocks_css = File.read(File.join(out2, "fonts.css"))
      expect(blocks_css.scan("@font-face").size).to be > 1
      covered = blocks_css.scan(/unicode-range: ([^;]+);/).flatten
        .flat_map { |value| Fontist::Css::UnicodeRanges.parse_ranges(value) }
        .flat_map { |first, last| (first..last).to_a }
      expect(covered).to include(0x41, 0x61, 0xE9)
    end
  end

  css_it "rejects an invalid unicode range",
         formulas: %w[unicode_probe] do
    install_probe
    with_out_dir do |out|
      expect do
        described_class.local("Unicode Probe", output_dir: out,
                                               unicode_ranges: ["nonsense"])
      end.to raise_error(Fontist::Css::InvalidOptionError, /nonsense/)

      status, out_text, err = run_css(
        "Unicode Probe", "--local", "--output-dir", out,
        "--unicode-range", "nonsense"
      )
      expect(status).not_to eq(0)
      expect(out_text).to eq("")
      expect(err).to include("Invalid unicode range 'nonsense'")
    end
  end

  css_it "reports an empty custom range selection",
         formulas: %w[unicode_probe] do
    install_probe
    with_out_dir do |out|
      expect do
        described_class.local("Unicode Probe", output_dir: out,
                                               unicode_ranges: ["U+4E00-4E01"])
      end.to raise_error(Fontist::Css::Error, /No characters/)
    end
  end

  css_it "rejects an unsupported format in a comma-separated list",
         formulas: %w[unicode_probe] do
    install_probe
    with_out_dir do |out|
      expect do
        described_class.local("Unicode Probe", output_dir: out,
                                               font_format: "woff2,eot")
      end.to raise_error(Fontist::Css::InvalidOptionError, /eot/)
    end
  end
end
