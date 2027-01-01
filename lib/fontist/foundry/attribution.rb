require "lutaml/model"

module Fontist
  module Foundry
    # One attribution entry in attribution.yaml.
    class AttributionEntry < Lutaml::Model::Serializable
      attribute :key, :string
      attribute :name, :string
      attribute :license_type, :string
      attribute :license_label, :string
      attribute :spdx_license, :string
      attribute :license_url, :string
      attribute :copyright, :string
      attribute :license_terms_path, :string
      attribute :fonts, :string, collection: true, default: []
      attribute :attribution, :string

      key_value do
        map "key", to: :key
        map "name", to: :name
        map "license_type", to: :license_type
        map "license_label", to: :license_label
        map "spdx_license", to: :spdx_license, render_nil: false
        map "license_url", to: :license_url, render_nil: false
        map "copyright", to: :copyright, render_nil: false
        map "license_terms_path", to: :license_terms_path, render_nil: false
        map "fonts", to: :fonts
        map "attribution", to: :attribution, render_nil: false
      end
    end

    # Machine-readable attribution delivery, written as attribution.yaml in
    # every foundry package.
    class AttributionDocument < Lutaml::Model::Serializable
      SCHEMA_VERSION = 1

      attribute :schema_version, :integer, default: SCHEMA_VERSION
      attribute :foundry, :string
      attribute :foundry_title, :string
      attribute :version, :string
      attribute :generated_at, :string
      attribute :entries, AttributionEntry, collection: true, default: []

      key_value do
        map "schema_version", to: :schema_version
        map "foundry", to: :foundry
        map "foundry_title", to: :foundry_title, render_nil: false
        map "version", to: :version
        map "generated_at", to: :generated_at
        map "entries", to: :entries
      end
    end
  end
end
