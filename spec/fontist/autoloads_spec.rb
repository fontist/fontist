# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Fontist autoloads" do
  def each_autoload(mod, visited, failures)
    return if visited[mod]

    visited[mod] = true

    mod.constants(false).sort.each do |name|
      next unless mod.autoload?(name)

      resolve_autoload(mod, name, visited, failures)
    end
  end

  def resolve_autoload(mod, name, visited, failures)
    value = mod.const_get(name)
    each_autoload(value, visited, failures) if value.is_a?(Module)
  rescue StandardError, LoadError => e
    failures << "#{mod.name}::#{name}: #{e.class}: #{e.message}"
  end

  it "defines every autoloaded constant" do
    failures = []
    each_autoload(Fontist, {}.compare_by_identity, failures)

    expect(failures).to be_empty
  end

  it "autoloads the macOS and SIL importers from their real files" do
    expect(Fontist::Import::MacosImporter).to be_a(Class)
    expect(Fontist::Import::SilImporter).to be_a(Class)
  end
end
