# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "lutaml/model"

module Fontist
  module Sbom
    # CycloneDX 1.7 JSON document models and builder.
    module CycloneDx
      SPEC_VERSION = "1.7".freeze
      ROOT_REF = "fontist:root".freeze

      class HashValue < Lutaml::Model::Serializable
        attribute :alg, :string
        attribute :content, :string

        key_value do
          map "alg", to: :alg
          map "content", to: :content
        end

        def self.hashes(value)
          Array(value).compact.map(&:to_s).reject(&:empty?).map do |content|
            new(alg: "SHA-256", content: content)
          end
        end
      end

      class License < Lutaml::Model::Serializable
        attribute :name, :string

        key_value do
          map "name", to: :name
        end
      end

      class LicenseChoice < Lutaml::Model::Serializable
        attribute :expression, :string
        attribute :license, License

        key_value do
          map "expression", to: :expression, render_nil: false
          map "license", to: :license, render_nil: false
        end
      end

      class ExternalReference < Lutaml::Model::Serializable
        attribute :type, :string
        attribute :url, :string

        key_value do
          map "type", to: :type
          map "url", to: :url
        end
      end

      class Property < Lutaml::Model::Serializable
        attribute :name, :string
        attribute :value, :string

        key_value do
          map "name", to: :name
          map "value", to: :value, render_empty: true
        end
      end

      class Supplier < Lutaml::Model::Serializable
        attribute :name, :string
        attribute :url, :string, collection: true, default: []

        key_value do
          map "name", to: :name
          map "url", to: :url, render_empty: false
        end
      end

      class Component < Lutaml::Model::Serializable
        attribute :type, :string
        attribute :mime_type, :string
        attribute :bom_ref, :string
        attribute :supplier, Supplier
        attribute :name, :string
        attribute :version, :string
        attribute :description, :string
        attribute :hashes, HashValue, collection: true, default: []
        attribute :licenses, LicenseChoice, collection: true, default: []
        attribute :external_references, ExternalReference, collection: true,
                                                           default: []
        attribute :properties, Property, collection: true, default: []

        key_value do
          map "type", to: :type
          map "mime-type", to: :mime_type, render_nil: false
          map "bom-ref", to: :bom_ref, render_nil: false
          map "supplier", to: :supplier, render_nil: false
          map "name", to: :name
          map "version", to: :version, render_nil: false
          map "description", to: :description, render_nil: false
          map "hashes", to: :hashes, render_empty: false
          map "licenses", to: :licenses, render_empty: false
          map "externalReferences", to: :external_references,
                                    render_empty: false
          map "properties", to: :properties, render_empty: false
        end
      end

      class Author < Lutaml::Model::Serializable
        attribute :name, :string

        key_value do
          map "name", to: :name
        end
      end

      class Tools < Lutaml::Model::Serializable
        attribute :components, Component, collection: true, default: []

        key_value do
          map "components", to: :components, render_empty: true
        end
      end

      class Metadata < Lutaml::Model::Serializable
        attribute :timestamp, :string
        attribute :tools, Tools
        attribute :authors, Author, collection: true, default: []
        attribute :component, Component
        attribute :properties, Property, collection: true, default: []

        key_value do
          map "timestamp", to: :timestamp, render_nil: false
          map "tools", to: :tools, render_nil: false
          map "authors", to: :authors, render_empty: false
          map "component", to: :component, render_nil: false
          map "properties", to: :properties, render_empty: false
        end
      end

      class Dependency < Lutaml::Model::Serializable
        attribute :ref, :string
        attribute :depends_on, :string, collection: true, default: []

        key_value do
          map "ref", to: :ref
          map "dependsOn", to: :depends_on, render_empty: true
        end
      end

      class Document < Lutaml::Model::Serializable
        attribute :bom_format, :string
        attribute :spec_version, :string
        attribute :serial_number, :string
        attribute :version, :integer, default: 1
        attribute :metadata, Metadata
        attribute :components, Component, collection: true, default: []
        attribute :dependencies, Dependency, collection: true, default: []

        key_value do
          map "bomFormat", to: :bom_format
          map "specVersion", to: :spec_version
          map "serialNumber", to: :serial_number, render_nil: false
          map "version", to: :version, render_default: true
          map "metadata", to: :metadata, render_nil: false
          map "components", to: :components, render_empty: true
          map "dependencies", to: :dependencies, render_empty: true
        end
      end

      class << self
        def document(lockfile)
          fingerprint = Sbom.fingerprint(lockfile)
          components = resource_components(lockfile) +
            font_components(lockfile)
          components = components.sort_by(&:bom_ref)

          Document.new(
            bom_format: "CycloneDX",
            spec_version: SPEC_VERSION,
            serial_number: "urn:uuid:#{Sbom.deterministic_uuid(fingerprint)}",
            version: 1,
            metadata: metadata(lockfile, fingerprint),
            components: components,
            dependencies: dependencies(components),
          )
        end

        def json(lockfile)
          "#{Fontist::JSON.pretty(document(lockfile).to_hash)}\n"
        end

        private

        def metadata(lockfile, fingerprint)
          Metadata.new(
            timestamp: Sbom.timestamp(lockfile),
            tools: Tools.new(components: [
                               Component.new(type: "application",
                                             name: "fontist",
                                             version: Fontist::VERSION),
                             ]),
            authors: [Author.new(name: "Fontist")],
            component: Component.new(
              type: "application",
              bom_ref: ROOT_REF,
              name: "fontist-fonts",
              version: Fontist::VERSION,
              properties: metadata_properties(lockfile, fingerprint),
            ),
          )
        end

        def metadata_properties(lockfile, fingerprint)
          properties = [
            Property.new(name: "fontist:lockfile_schema_version",
                         value: lockfile.schema_version.to_s),
            Property.new(name: "fontist:lockfile_fingerprint",
                         value: fingerprint),
            Property.new(name: "fontist:formula_count",
                         value: Array(lockfile.formulas).size.to_s),
          ]
          unless lockfile.formula_repo_commit.to_s.empty?
            properties << Property.new(name: "fontist:formula_repo_commit",
                                       value: lockfile.formula_repo_commit)
          end
          properties
        end

        def dependencies(components)
          refs = components.map(&:bom_ref).sort
          root = Dependency.new(ref: ROOT_REF, depends_on: refs)
          leaves = refs.map { |ref| Dependency.new(ref: ref, depends_on: []) }
          [root] + leaves
        end

        def resource_components(lockfile)
          Array(lockfile.formulas).flat_map do |formula|
            Array(formula.resources).map do |resource|
              resource_component(lockfile, formula, resource)
            end
          end
        end

        def resource_component(lockfile, formula, resource)
          properties = [
            Property.new(name: "fontist:formula", value: formula.key.to_s),
            Property.new(name: "fontist:license_category",
                         value: formula.license_category.to_s),
            Property.new(name: "fontist:rfn", value: formula.rfn.to_s),
            Property.new(name: "fontist:source",
                         value: resource_source(resource)),
          ]
          if resource.format
            properties << Property.new(name: "fontist:format",
                                       value: resource.format.to_s)
          end
          if Array(resource.files).any?
            properties << Property.new(name: "fontist:files",
                                       value: Array(resource.files).join(","))
          end
          unless lockfile.formula_repo_commit.to_s.empty?
            properties << Property.new(name: "fontist:formula_repo_commit",
                                       value: lockfile.formula_repo_commit)
          end

          name = if resource.name.to_s.empty?
                   resource_url_name(resource)
                 else
                   resource.name
                 end
          Component.new(
            type: "file",
            bom_ref: "fontist:resource:#{Sbom.slug(formula.key)}:" \
                     "#{Sbom.slug(resource.name)}",
            supplier: supplier_for(formula),
            name: name,
            version: formula.version_label,
            hashes: HashValue.hashes(resource.sha256),
            licenses: [license_choice(formula)],
            external_references: Array(resource.urls).map do |url|
              ExternalReference.new(type: "distribution", url: url.to_s)
            end,
            properties: properties,
          )
        end

        def font_components(lockfile)
          Array(lockfile.formulas).flat_map do |formula|
            Array(formula.fonts).flat_map do |font|
              Array(font.styles).map do |style|
                font_component(lockfile, formula, font, style)
              end
            end
          end
        end

        def font_component(lockfile, formula, font, style)
          resource = resource_for_style(formula, style)
          external_refs = []
          if formula.homepage
            external_refs << ExternalReference.new(type: "website",
                                                   url: formula.homepage)
          end
          if formula.license_url
            external_refs << ExternalReference.new(type: "license",
                                                   url: formula.license_url)
          end
          Array(resource&.urls).each do |url|
            external_refs << ExternalReference.new(type: "distribution",
                                                   url: url.to_s)
          end

          Component.new(
            type: "file",
            mime_type: Sbom.mime_type(style.font),
            bom_ref: font_ref(formula, font, style),
            supplier: supplier_for(formula),
            name: style.font,
            version: component_version(formula, style),
            description: style.full_name || [font.name,
                                             style.type].compact.join(" "),
            hashes: HashValue.hashes(style.file_sha256),
            licenses: [license_choice(formula)],
            external_references: external_refs,
            properties: font_properties(lockfile, formula, font, style,
                                        resource),
          )
        end

        def font_properties(lockfile, formula, font, style, resource)
          props = [
            ["fontist:formula", formula.key],
            ["fontist:family", font.name],
            ["fontist:style", style.type],
            ["fontist:license_category", formula.license_category],
            ["fontist:rfn", formula.rfn],
            ["fontist:fs_type", format("0x%04x", style.fs_type.to_i)],
            ["fontist:embedding", Array(style.embedding).join(",")],
            ["fontist:sources", Array(formula.sources).join(",")],
            ["fontist:variable_font", style.variable_font.to_s],
          ]
          if formula.spdx_license
            props << ["fontist:spdx_license",
                      formula.spdx_license]
          end
          props << ["fontist:full_name", style.full_name] if style.full_name
          if style.post_script_name
            props << ["fontist:post_script_name", style.post_script_name]
          end
          if Array(style.variable_axes).any?
            props << ["fontist:variable_axes",
                      Array(style.variable_axes).join(",")]
          end
          copyright = style.copyright || formula.copyright
          props << ["fontist:copyright", copyright] if copyright
          if resource
            props << ["fontist:resource", resource.name.to_s]
            props << ["fontist:source", resource_source(resource)]
            if Array(resource.sha256).any?
              props << ["fontist:resource_sha256",
                        Array(resource.sha256).join(",")]
            end
            if Array(resource.urls).any?
              props << ["fontist:resource_urls", Array(resource.urls).join(",")]
            end
          end
          unless lockfile.formula_repo_commit.to_s.empty?
            props << ["fontist:formula_repo_commit",
                      lockfile.formula_repo_commit]
          end
          props.map do |name, value|
            Property.new(name: name, value: value.to_s)
          end
        end

        def license_choice(formula)
          spdx = formula.spdx_license.to_s.strip
          if spdx.empty?
            category = formula.license_category.to_s.strip
            category = "unknown" if category.empty?
            LicenseChoice.new(license: License.new(name: category))
          else
            LicenseChoice.new(expression: spdx)
          end
        end

        def supplier_for(formula)
          name = formula.repository.to_s.strip
          name = formula.homepage.to_s.strip if name.empty?
          name = formula.name.to_s if name.empty?
          url = formula.homepage.to_s.strip
          Supplier.new(name: name, url: url.empty? ? [] : [url])
        end

        def resource_for_style(formula, style)
          resources = Array(formula.resources)
          if style.source_resource
            named = resources.find do |resource|
              resource.name.to_s == style.source_resource.to_s
            end
            return named if named
          end
          by_file = resources.find do |resource|
            Array(resource.files).any? do |file|
              File.basename(file.to_s) == File.basename(style.font.to_s)
            end
          end
          by_file || resources.first
        end

        def resource_source(resource)
          source = resource.source.to_s.strip
          source.empty? ? "archive" : source
        end

        def resource_url_name(resource)
          url = Array(resource.urls).first
          url ? File.basename(url.to_s.split("?").first.to_s) : "resource"
        end

        def component_version(formula, style)
          version = style.version.to_s.strip
          version.empty? ? formula.version_label : style.version
        end

        def font_ref(formula, font, style)
          "fontist:font:#{Sbom.slug(formula.key)}:#{Sbom.slug(font.name)}:" \
            "#{Sbom.slug(style.type)}:#{Sbom.slug(style.font)}"
        end
      end
    end
  end
end

# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
