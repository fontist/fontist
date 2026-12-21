require "spec_helper"

RSpec.describe Fontist::Utils::Omnizip do
  describe ".archive_class" do
    it "resolves the archive class of the installed omnizip" do
      klass = described_class.archive_class
      expect(klass).to be_a(Class)
      expect(klass.method_defined?(:files)).to be(true)
    end
  end
end
