# frozen_string_literal: true

# Child helper for spec/fontist/native_index_parity_spec.rb: rebuilds the
# formula indexes in a clean process and dumps the written files.
# usage: ruby native_rebuild_child.rb FORMULAS_DIR OUT_MARSHAL
#
# spec_helper requires every spec/support file, so the body only runs when
# executed directly.
if $PROGRAM_NAME == __FILE__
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
end
