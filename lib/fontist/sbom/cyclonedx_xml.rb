# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "lutaml/model"

module Fontist
  module Sbom
    # CycloneDX 1.7 XML rendering. The document is converted from the same
    # CycloneDx model used for JSON, so both serializations carry identical
    # data.
    module CycloneDxXml
      class Namespace < Lutaml::Xml::W3c::XmlNamespace
        uri "http://cyclonedx.org/schema/bom/1.7"
        element_form_default :qualified
      end

      class Property < Lutaml::Model::Serializable
        attribute :name, :string
        attribute :value, :string

        xml do
          root "property"
          map_attribute "name", to: :name
          map_content to: :value
        end
      end

      class Properties < Lutaml::Model::Serializable
        attribute :properties, Property, collection: true, default: []

        xml do
          root "properties"
          map_element "property", to: :properties
        end
      end

      class HashValue < Lutaml::Model::Serializable
        attribute :alg, :string
        attribute :content, :string

        xml do
          root "hash"
          map_attribute "alg", to: :alg
          map_content to: :content
        end
      end

      class Hashes < Lutaml::Model::Serializable
        attribute :hashes, HashValue, collection: true, default: []

        xml do
          root "hashes"
          map_element "hash", to: :hashes
        end
      end

      class License < Lutaml::Model::Serializable
        attribute :name, :string

        xml do
          root "license"
          map_element "name", to: :name
        end
      end

      class Licenses < Lutaml::Model::Serializable
        attribute :expression, :string
        attribute :license, License

        xml do
          root "licenses"
          map_element "expression", to: :expression, render_nil: false
          map_element "license", to: :license, render_nil: false
        end
      end

      class ExternalReference < Lutaml::Model::Serializable
        attribute :type, :string
        attribute :url, :string

        xml do
          root "reference"
          map_attribute "type", to: :type
          map_element "url", to: :url
        end
      end

      class ExternalReferences < Lutaml::Model::Serializable
        attribute :references, ExternalReference, collection: true, default: []

        xml do
          root "externalReferences"
          map_element "reference", to: :references
        end
      end

      class Author < Lutaml::Model::Serializable
        attribute :name, :string

        xml do
          root "author"
          map_element "name", to: :name
        end
      end

      class Supplier < Lutaml::Model::Serializable
        attribute :name, :string
        attribute :url, :string, collection: true, default: []

        xml do
          root "supplier"
          map_element "name", to: :name
          map_element "url", to: :url
        end
      end

      class Authors < Lutaml::Model::Serializable
        attribute :authors, Author, collection: true, default: []

        xml do
          root "authors"
          map_element "author", to: :authors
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
        attribute :hashes, Hashes
        attribute :licenses, Licenses
        attribute :external_references, ExternalReferences
        attribute :properties, Properties

        xml do
          root "component"
          map_attribute "type", to: :type
          map_attribute "mime-type", to: :mime_type, render_nil: false
          map_attribute "bom-ref", to: :bom_ref, render_nil: false
          map_element "supplier", to: :supplier, render_nil: false
          map_element "name", to: :name
          map_element "version", to: :version, render_nil: false
          map_element "description", to: :description, render_nil: false
          map_element "hashes", to: :hashes, render_nil: false
          map_element "licenses", to: :licenses, render_nil: false
          map_element "externalReferences", to: :external_references,
                                            render_nil: false
          map_element "properties", to: :properties, render_nil: false
        end
      end

      class Components < Lutaml::Model::Serializable
        attribute :components, Component, collection: true, default: []

        xml do
          root "components"
          map_element "component", to: :components
        end
      end

      class Tools < Lutaml::Model::Serializable
        attribute :components, Components

        xml do
          root "tools"
          map_element "components", to: :components, render_nil: false
        end
      end

      class Metadata < Lutaml::Model::Serializable
        attribute :timestamp, :string
        attribute :tools, Tools
        attribute :authors, Authors
        attribute :component, Component
        attribute :properties, Properties

        xml do
          root "metadata"
          map_element "timestamp", to: :timestamp, render_nil: false
          map_element "tools", to: :tools, render_nil: false
          map_element "authors", to: :authors, render_nil: false
          map_element "component", to: :component, render_nil: false
          map_element "properties", to: :properties, render_nil: false
        end
      end

      class DependencyRef < Lutaml::Model::Serializable
        attribute :ref, :string

        xml do
          root "dependency"
          map_attribute "ref", to: :ref
        end
      end

      class Dependency < Lutaml::Model::Serializable
        attribute :ref, :string
        attribute :depends_on, DependencyRef, collection: true, default: []

        xml do
          root "dependency"
          map_attribute "ref", to: :ref
          map_element "dependency", to: :depends_on
        end
      end

      class Dependencies < Lutaml::Model::Serializable
        attribute :dependencies, Dependency, collection: true, default: []

        xml do
          root "dependencies"
          map_element "dependency", to: :dependencies
        end
      end

      class Document < Lutaml::Model::Serializable
        attribute :serial_number, :string
        attribute :version, :integer, default: 1
        attribute :metadata, Metadata
        attribute :components, Components
        attribute :dependencies, Dependencies

        xml do
          root "bom"
          namespace Namespace
          map_attribute "version", to: :version
          map_attribute "serialNumber", to: :serial_number, render_nil: false
          map_element "metadata", to: :metadata, render_nil: false
          map_element "components", to: :components, render_nil: false
          map_element "dependencies", to: :dependencies, render_nil: false
        end
      end

      class << self
        def xml(lockfile)
          to_bom(lockfile).to_xml(declaration: "1.0")
        end

        def to_bom(lockfile)
          json = CycloneDx.document(lockfile)
          Document.new(
            serial_number: json.serial_number,
            version: json.version,
            metadata: to_metadata(json.metadata),
            components: Components.new(
              components: json.components.map { |c| to_component(c) },
            ),
            dependencies: to_dependencies(json.dependencies),
          )
        end

        private

        def to_metadata(metadata)
          Metadata.new(
            timestamp: metadata.timestamp,
            tools: Tools.new(components: Components.new(
              components: metadata.tools.components.map do |c|
                to_component(c)
              end,
            )),
            authors: Authors.new(
              authors: metadata.authors.map { |a| Author.new(name: a.name) },
            ),
            component: to_component(metadata.component),
            properties: to_properties(metadata.properties),
          )
        end

        def to_component(component)
          Component.new(
            type: component.type,
            mime_type: component.mime_type,
            bom_ref: component.bom_ref,
            supplier: to_supplier(component.supplier),
            name: component.name,
            version: component.version,
            description: component.description,
            hashes: to_hashes(component.hashes),
            licenses: to_licenses(component.licenses),
            external_references: to_external_references(
              component.external_references,
            ),
            properties: to_properties(component.properties),
          )
        end

        def to_supplier(supplier)
          return nil unless supplier

          Supplier.new(name: supplier.name, url: Array(supplier.url))
        end

        def to_hashes(hashes)
          return nil if Array(hashes).empty?

          Hashes.new(hashes: hashes.map do |hash|
            HashValue.new(alg: hash.alg, content: hash.content)
          end)
        end

        def to_licenses(choices)
          choice = Array(choices).first
          return nil unless choice

          if choice.expression
            Licenses.new(expression: choice.expression)
          elsif choice.license
            Licenses.new(license: License.new(name: choice.license.name))
          end
        end

        def to_external_references(references)
          return nil if Array(references).empty?

          ExternalReferences.new(
            references: references.map do |reference|
              ExternalReference.new(type: reference.type, url: reference.url)
            end,
          )
        end

        def to_properties(properties)
          return nil if Array(properties).empty?

          Properties.new(
            properties: properties.map do |property|
              Property.new(name: property.name, value: property.value)
            end,
          )
        end

        def to_dependencies(dependencies)
          root = dependencies.find do |dependency|
            dependency.ref == CycloneDx::ROOT_REF
          end
          return Dependencies.new(dependencies: []) unless root

          Dependencies.new(
            dependencies: [
              Dependency.new(
                ref: root.ref,
                depends_on: root.depends_on.map do |ref|
                  DependencyRef.new(ref: ref)
                end,
              ),
            ],
          )
        end
      end
    end
  end
end

# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
