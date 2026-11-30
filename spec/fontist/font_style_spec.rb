require "spec_helper"

RSpec.describe Fontist::FontStyle do
  describe ".from_yaml" do
    let(:single_style) do
      <<~YAML
        ---
        family_name: Source Code Pro
        type: Medium
        full_name: Source Code Pro Medium
        post_script_name: SourceCodePro-Medium
        version: 2.030;PS 1.000;hotconv 16.6.51;makeotf.lib2.5.65220
        description: Lorem ipsum
        copyright: Copyright 2010, 2012 Adobe Systems Incorporated (http://www.adobe.com/),
          with Reserved Font Name ‘Source’.
        font: SourceCodePro-Medium.ttf
      YAML
    end

    it "round-trips" do
      model = described_class.from_yaml(single_style)
      expect(model.to_yaml).to eq(single_style)
    end
  end
end

RSpec.describe Fontist::FontStyle do
  describe "weight declaration" do
    it "round-trips an exception weight" do
      yaml = <<~YAML
        ---
        family_name: ITC Stone Sans
        type: Medium
        font: StoneSans-Medium.ttf
        weight: 400
      YAML

      model = described_class.from_yaml(yaml)
      expect(model.weight).to eq(400)
      expect(model.to_yaml).to eq(yaml)
    end

    it "defaults weight to nil" do
      model = described_class.new
      expect(model.weight).to be_nil
    end

    it "omits weight from serialization when unset" do
      model = described_class.new(family_name: "X", type: "Regular")
      expect(model.to_yaml).not_to include("weight")
    end
  end
end
