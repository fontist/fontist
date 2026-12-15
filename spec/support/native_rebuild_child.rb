# frozen_string_literal: true

require "fontist"

Fontist.formulas_path = Pathname.new(ARGV[0])
Fontist::Indexes::DefaultFamilyFontIndex.reset_cache
Fontist::Indexes::PreferredFamilyFontIndex.reset_cache
Fontist::Indexes::FilenameIndex.reset_cache
Fontist::Index.rebuild

contents = { Fontist::Indexes::DefaultFamilyFontIndex.path => nil,
             Fontist::Indexes::PreferredFamilyFontIndex.path => nil,
             Fontist::Indexes::FilenameIndex.path => nil }.keys.to_h do |path|
  [File.basename(path), File.binread(path)]
end
File.binwrite(ARGV[1], Marshal.dump(contents))
