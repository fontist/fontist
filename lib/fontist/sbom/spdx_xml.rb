# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "lutaml/model"

module Fontist
  module Sbom
    # XML rendering of the SPDX 3.0.1 JSON-LD graph. SPDX 3.0.1 defines the
    # JSON-LD serialization as normative; this XML mirrors the same graph
    # nodes and properties element by element.
    module SpdxXml
      class Namespace < Lutaml::Xml::W3c::XmlNamespace
        uri "https://spdx.org/rdf/3.0.1/"
        element_form_default :qualified
      end

      class HashElement < Lutaml::Model::Serializable
        attribute :type, :string, default: "Hash"
        attribute :algorithm, :string
        attribute :hash_value, :string

        xml do
          root "verifiedUsing"
          map_attribute "type", to: :type
          map_attribute "algorithm", to: :algorithm
          map_attribute "hashValue", to: :hash_value
        end
      end

      class Element < Lutaml::Model::Serializable
        attribute :type, :string
        attribute :id, :string
        attribute :spdx_id, :string
        attribute :creation_info, :string
        attribute :relationship_from, :string
        attribute :relationship_type, :string
        attribute :spec_version, :string
        attribute :created, :string
        attribute :created_by, :string, collection: true, default: []
        attribute :created_using, :string, collection: true, default: []
        attribute :name, :string
        attribute :profile_conformance, :string, collection: true, default: []
        attribute :element, :string, collection: true, default: []
        attribute :root_element, :string, collection: true, default: []
        attribute :software_sbom_type, :string, collection: true, default: []
        attribute :software_package_version, :string
        attribute :software_download_location, :string
        attribute :software_home_page, :string
        attribute :software_primary_purpose, :string
        attribute :software_copyright_text, :string
        attribute :software_attribution_text, :string
        attribute :software_source_info, :string
        attribute :supplied_by, :string
        attribute :content_type, :string
        attribute :comment, :string
        attribute :license_expression, :string
        attribute :to, :string, collection: true, default: []
        attribute :verified_using, HashElement, collection: true, default: []

        xml do
          root "element"
          map_attribute "type", to: :type
          map_attribute "id", to: :id, render_nil: false
          map_attribute "spdxId", to: :spdx_id, render_nil: false
          map_attribute "creationInfo", to: :creation_info, render_nil: false
          map_attribute "from", to: :relationship_from, render_nil: false
          map_attribute "relationshipType", to: :relationship_type,
                                            render_nil: false
          map_element "specVersion", to: :spec_version, render_nil: false
          map_element "created", to: :created, render_nil: false
          map_element "createdBy", to: :created_by
          map_element "createdUsing", to: :created_using
          map_element "name", to: :name, render_nil: false
          map_element "profileConformance", to: :profile_conformance
          map_element "element", to: :element
          map_element "rootElement", to: :root_element
          map_element "software_sbomType", to: :software_sbom_type
          map_element "software_packageVersion", to: :software_package_version,
                                                 render_nil: false
          map_element "software_downloadLocation",
                      to: :software_download_location, render_nil: false
          map_element "software_homePage", to: :software_home_page,
                                           render_nil: false
          map_element "software_primaryPurpose", to: :software_primary_purpose,
                                                 render_nil: false
          map_element "software_copyrightText", to: :software_copyright_text,
                                                render_nil: false
          map_element "software_attributionText",
                      to: :software_attribution_text, render_nil: false
          map_element "software_sourceInfo", to: :software_source_info,
                                             render_nil: false
          map_attribute "suppliedBy", to: :supplied_by, render_nil: false
          map_element "contentType", to: :content_type, render_nil: false
          map_element "comment", to: :comment, render_nil: false
          map_element "simplelicensing_licenseExpression",
                      to: :license_expression, render_nil: false
          map_element "to", to: :to
          map_element "verifiedUsing", to: :verified_using
        end
      end

      class Elements < Lutaml::Model::Serializable
        attribute :elements, Element, collection: true, default: []

        xml do
          root "elements"
          map_element "element", to: :elements
        end
      end

      class Document < Lutaml::Model::Serializable
        attribute :spec_version, :string
        attribute :elements, Elements

        xml do
          root "spdxDocument"
          namespace Namespace
          map_attribute "specVersion", to: :spec_version
          map_element "elements", to: :elements, render_nil: false
        end
      end

      class << self
        def xml(lockfile)
          to_document(lockfile).to_xml(declaration: "1.0")
        end

        def to_document(lockfile)
          spdx = Spdx.document(lockfile)
          Document.new(
            spec_version: Spdx::SPEC_VERSION,
            elements: Elements.new(
              elements: spdx.graph.map { |node| to_element(node) },
            ),
          )
        end

        private

        def to_element(node)
          case node
          when Spdx::CreationInfo
            Element.new(
              type: node.type,
              id: node.id,
              spec_version: node.spec_version,
              created: node.created,
              created_by: node.created_by,
              created_using: node.created_using,
            )
          when Spdx::Tool, Spdx::Organization
            Element.new(
              type: node.type,
              spdx_id: node.spdx_id,
              creation_info: node.creation_info,
              name: node.name,
            )
          when Spdx::DocumentElement
            Element.new(
              type: node.type,
              spdx_id: node.spdx_id,
              creation_info: node.creation_info,
              name: node.name,
              profile_conformance: node.profile_conformance,
              element: node.element,
              root_element: node.root_element,
            )
          when Spdx::SbomElement
            Element.new(
              type: node.type,
              spdx_id: node.spdx_id,
              creation_info: node.creation_info,
              name: node.name,
              software_sbom_type: node.software_sbom_type,
              element: node.element,
              root_element: node.root_element,
            )
          when Spdx::Package
            Element.new(
              type: node.type,
              spdx_id: node.spdx_id,
              creation_info: node.creation_info,
              name: node.name,
              software_package_version: node.software_package_version,
              software_download_location: node.software_download_location,
              software_home_page: node.software_home_page,
              software_primary_purpose: node.software_primary_purpose,
              software_copyright_text: node.software_copyright_text,
              software_attribution_text: node.software_attribution_text,
              software_source_info: node.software_source_info,
              supplied_by: node.supplied_by,
              comment: node.comment,
              verified_using: to_hashes(node.verified_using),
            )
          when Spdx::File
            Element.new(
              type: node.type,
              spdx_id: node.spdx_id,
              creation_info: node.creation_info,
              name: node.name,
              content_type: node.content_type,
              software_primary_purpose: node.software_primary_purpose,
              software_copyright_text: node.software_copyright_text,
              comment: node.comment,
              verified_using: to_hashes(node.verified_using),
            )
          when Spdx::LicenseExpression
            Element.new(
              type: node.type,
              spdx_id: node.spdx_id,
              creation_info: node.creation_info,
              license_expression: node.license_expression,
            )
          when Spdx::Relationship
            Element.new(
              type: node.type,
              spdx_id: node.spdx_id,
              creation_info: node.creation_info,
              relationship_from: node.from,
              relationship_type: node.relationship_type,
              to: node.to,
            )
          end
        end

        def to_hashes(hashes)
          Array(hashes).map do |hash|
            HashElement.new(
              type: hash.type || "Hash",
              algorithm: hash.algorithm,
              hash_value: hash.hash_value,
            )
          end
        end
      end
    end
  end
end

# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
