# frozen_string_literal: true

require "spec_helper"

RSpec.describe Fontist::Engine do
  def with_env(values)
    saved = values.keys.to_h { |key| [key, ENV[key]] }
    values.each do |key, value|
      value.nil? ? ENV.delete(key) : ENV[key] = value
    end
    described_class.reset!
    yield
  ensure
    saved.each do |key, value|
      value.nil? ? ENV.delete(key) : ENV[key] = value
    end
    described_class.reset!
  end

  it "resolves auto to the first available Rust tier, else Ruby" do
    with_env("FONTIST_ENGINE" => nil, "FONTIST_PURE_RUBY" => nil,
             "FONTIST_NATIVE" => nil, "FONTIST_FFI" => nil) do
      expected = if Fontist::Native.available?
                   :native
                 elsif Fontist::Ffi.available?
                   :ffi
                 else
                   :ruby
                 end
      expect(described_class.tier).to eq(expected)
      expect(described_class.tier_module).to eq(
        case expected
        when :native then Fontist::Native
        when :ffi then Fontist::Ffi
        else Fontist::RubyTier
        end,
      )
      expect(described_class.available_tiers.first).to eq(expected) unless
        expected == :ruby
    end
  end

  it "forces the Ruby tier with FONTIST_ENGINE=ruby" do
    with_env("FONTIST_ENGINE" => "ruby") do
      expect(described_class.tier).to eq(:ruby)
      expect(described_class.available?).to be(false)
      expect(described_class.tier_module).to eq(Fontist::RubyTier)
      expect(described_class.canonical_for("Bold Italic")).to eq(700)
    end
  end

  it "forces the Ruby tier with the legacy FONTIST_PURE_RUBY=1" do
    with_env("FONTIST_ENGINE" => nil, "FONTIST_PURE_RUBY" => "1") do
      expect(described_class.tier).to eq(:ruby)
      expect(Fontist::Native.available?).to be(false)
      expect(Fontist::Ffi.available?).to be(false)
    end
  end

  it "leaves only Ruby when both Rust tiers are disabled" do
    with_env("FONTIST_ENGINE" => nil, "FONTIST_NATIVE" => "0",
             "FONTIST_FFI" => "0") do
      expect(described_class.available_tiers).to eq([:ruby])
      expect(described_class.tier).to eq(:ruby)
    end
  end

  it "rejects an unknown selection" do
    with_env("FONTIST_ENGINE" => "cobol") do
      expect { described_class.tier }.to raise_error(
        Fontist::Engine::Error, /FONTIST_ENGINE must be one of/
      )
    end
  end

  it "raises for an unavailable forced tier when strict" do
    with_env("FONTIST_ENGINE" => "ffi", "FONTIST_FFI" => "0",
             "FONTIST_ENGINE_STRICT" => "1") do
      expect { described_class.tier }.to raise_error(
        Fontist::Engine::TierUnavailable, /FONTIST_ENGINE=ffi/
      )
    end
  end

  it "falls back to Ruby for an unavailable forced tier without strict" do
    with_env("FONTIST_ENGINE" => "ffi", "FONTIST_FFI" => "0",
             "FONTIST_ENGINE_STRICT" => nil) do
      expect(described_class.tier).to eq(:ruby)
    end
  end

  it "lets an explicit selection win over the legacy pure-Ruby flag only
     when the tier is available" do
    with_env("FONTIST_ENGINE" => "native", "FONTIST_NATIVE" => "0",
             "FONTIST_ENGINE_STRICT" => "1") do
      expect { described_class.tier }.to raise_error(
        Fontist::Engine::TierUnavailable, /native tier is not available/
      )
    end
  end
end
