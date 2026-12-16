require "spec_helper"

RSpec.describe Fontist::Css::Styles do
  let(:formula) do
    path = File.join("spec", "fixtures", "formulas", "Formulas",
                     "noto_sans_cjk.yml")
    Fontist::Formula.from_file(path, cache: false)
  end

  it "resolves a formula's faces through the native tier like the Ruby tier" do
    skip "fontist native extension has no css_faces" unless
      Fontist::Native.available? && Fontist::Native.respond_to?(:css_faces)

    native = described_class.faces(formula)
    allow(Fontist::Native).to receive(:available?).and_return(false)
    ruby = described_class.faces(formula)

    expect(native.map(&:tuple)).to eq(ruby.map(&:tuple))
    expect(native.map(&:style)).to eq(ruby.map(&:style))
  end
end
