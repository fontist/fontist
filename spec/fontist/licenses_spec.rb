require "spec_helper"

RSpec.describe Fontist::Licenses do
  describe ".rfn_flag" do
    it "reads the RFN suffix of an SPDX expression" do
      expect(described_class.rfn_flag("OFL-1.1-RFN")).to eq("rfn")
      expect(described_class.rfn_flag("OFL-1.1-no-RFN")).to eq("no-rfn")
    end

    it "reports unspecified for licenses without an RFN flag" do
      expect(described_class.rfn_flag("MIT")).to eq("unspecified")
      expect(described_class.rfn_flag(nil)).to eq("unspecified")
    end

    it "reads flags from inside compound expressions" do
      expect(described_class.rfn_flag("MIT OR OFL-1.1-no-RFN")).to eq("no-rfn")
      expect(described_class.rfn_flag("MIT AND OFL-1.1-RFN")).to eq("rfn")
      expect(described_class.rfn_flag("OFL-1.1-RFN OR OFL-1.1-no-RFN"))
        .to eq("mixed")
    end
  end

  describe ".spdx_match?" do
    it "matches case-insensitively and by base OFL identifier" do
      expect(described_class.spdx_match?("OFL-1.1-RFN", "ofl-1.1")).to be true
      expect(described_class.spdx_match?("OFL-1.1-no-RFN",
                                         "OFL-1.1")).to be true
      expect(described_class.spdx_match?("MIT OR OFL-1.1-no-RFN", "MIT"))
        .to be true
      expect(described_class.spdx_match?("OFL-1.1-RFN", "OFL-1.1*"))
        .to be true
    end

    it "does not match unrelated licenses or empty expressions" do
      expect(described_class.spdx_match?("MIT", "OFL-1.1")).to be false
      expect(described_class.spdx_match?(nil, "MIT")).to be false
      expect(described_class.spdx_match?("MIT", "")).to be false
    end
  end

  describe ".fs_type_from_embedding and .embedding_labels" do
    it "maps restriction labels to OS/2 fsType bits and back" do
      expect(described_class.fs_type_from_embedding(["no-subsetting"]))
        .to eq(0x0100)
      expect(described_class.fs_type_from_embedding(
               %w[restricted-license preview-print editable no-subsetting
                  bitmap-only],
             )).to eq(0x030e)
      expect(described_class.embedding_labels(0x0100)).to eq(["no-subsetting"])
      expect(described_class.embedding_labels(0x030e))
        .to eq(%w[restricted-license preview-print editable no-subsetting
                  bitmap-only])
      expect(described_class.embedding_labels(0)).to eq([])
    end

    it "normalizes underscore and hyphen spellings" do
      expect(described_class.embedding_bit("restricted_license")).to eq(0x0002)
      expect(described_class.embedding_bit("no_subsetting")).to eq(0x0100)
    end
  end

  describe ".ofl_license?" do
    it "detects OFL from SPDX, URL, or license text" do
      expect(described_class.ofl_license?(spdx_license: "OFL-1.1-RFN"))
        .to be true
      expect(described_class.ofl_license?(
               license_url: "https://openfontlicense.org",
             )).to be true
      expect(described_class.ofl_license?(
               text: "SIL Open Font License, Version 1.1",
             )).to be true
      expect(described_class.ofl_license?(spdx_license: "MIT")).to be false
    end
  end
end
