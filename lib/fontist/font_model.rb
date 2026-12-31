require "lutaml/model"

module Fontist
  # FontModel - uses FontStyle with v5 format metadata
  class FontModel < Lutaml::Model::Serializable
    attribute :name, :string
    attribute :styles, FontStyle, collection: true
    attribute :relationships, FontRelationships

    key_value do
      map "name", to: :name
      map "styles", to: :styles
      map "relationships", to: :relationships
    end
  end
end
