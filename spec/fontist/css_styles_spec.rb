require "spec_helper"

RSpec.describe Fontist::Css::Styles do
  let(:formula) do
    path = File.join("spec", "fixtures", "formulas", "Formulas",
                     "noto_sans_cjk.yml")
    Fontist::Formula.from_file(path, cache: false)
  end

  it "resolves a formula's faces like the Ruby reference tier" do
    styles = formula.all_fonts.flat_map(&:styles)
    names = styles.map { |s| (s.preferred_type || s.type).to_s }
    reference = Fontist::RubyTier.css_faces(names)

    faces = described_class.faces(formula)

    expect(faces.map { |face| [face.weight, face.italic, face.style.object_id] })
      .to eq(reference.map { |weight, italic, index| [weight, italic, styles[index].object_id] })
  end
end
