require "lutaml/model"

module Fontist
  class IndexEntry < Lutaml::Model::Serializable
    attribute :path, :string
    attribute :full_name, :string
    attribute :family_name, :string
    attribute :style, :string
    attribute :type, :string
    attribute :source_font, :string

    key_value do
      map "path", to: :path
      map "full_name", to: :full_name
      map "family_name", to: :family_name
      map "style", to: :style
      map "type", to: :type
      map "source_font", to: :source_font
    end
  end

  class Index < Lutaml::Model::Collection
    instances :entries, IndexEntry

    key_value do
      map_instances to: :entries
    end

    def self.from_file(path)
      return new unless File.exist?(path)

      content = File.read(path)
      from_yaml(content)
    end

    def to_file(path)
      File.write(path, to_yaml)
    end

    def self.rebuild
      return rebuild_native if Fontist::Engine.available?

      # Load formulas once and share across all indexes
      formulas = Formula.all

      Fontist::Indexes::DefaultFamilyFontIndex.rebuild_with_formulas(formulas).to_file
      Fontist::Indexes::PreferredFamilyFontIndex.rebuild_with_formulas(formulas).to_file
      Fontist::Indexes::FilenameIndex.rebuild_with_formulas(formulas).to_file

      # DO NOT call reset_cache here - it deletes the index files we just created!
      # reset_cache is called in test cleanup hooks (fresh_home, empty_home, etc.)
      # to delete old index files between tests
    end

    # The native rebuild: the collection scan and the key normalization run
    # in the selected Rust kernel tier (Fontist::Engine.build_indexes) over
    # the raw YAML documents — the Lutaml model construction, which dominates
    # the rebuild, never happens. The returned hashes feed the same index
    # classes, so the written files are byte-identical to the Ruby rebuild's
    # (the corpus parity spec pins it).
    def self.rebuild_native
      prefix = File.join(Fontist.formulas_path.to_s, "")
      paths = Dir[Fontist.formulas_path.join("**/*.yml").to_s]
      files = {}
      paths.each do |path|
        files[path.delete_prefix(prefix)] = File.read(path)
      end

      result = Fontist::Engine.build_indexes(files, prefix)
      result.unreadable.each do |entry|
        Fontist.ui.debug("Index: skipped #{entry.path} (#{entry.message})")
      end

      { Fontist::Indexes::DefaultFamilyFontIndex => :default_family,
        Fontist::Indexes::PreferredFamilyFontIndex => :preferred_family,
        Fontist::Indexes::FilenameIndex => :filename }.each do |index, name|
        # The index files are a plain key -> paths map (FormulaKeyToPath's
        # key_value schema), so the returned hash serializes into exactly
        # the Ruby rebuild's shape.
        index.from_yaml(result.public_send(name).to_yaml).to_file
      end
    end

    def self.reset_cache
      Fontist::Indexes::DefaultFamilyFontIndex.reset_cache
      Fontist::Indexes::PreferredFamilyFontIndex.reset_cache
      Fontist::Indexes::FilenameIndex.reset_cache
    end
  end
end
