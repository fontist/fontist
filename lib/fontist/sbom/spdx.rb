# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "lutaml/model"

module Fontist
  module Sbom
    # SPDX 3.0.1 JSON-LD document models and builder.
    module Spdx
      CONTEXT = "https://spdx.org/rdf/3.0.1/spdx-context.jsonld".freeze
      SPEC_VERSION = "3.0.1".freeze
      CREATION_ID = "_:creationinfo".freeze

      class HashValue < Lutaml::Model::Serializable
        attribute :type, :string, default: "Hash"
        attribute :algorithm, :string
        attribute :hash_value, :string

        key_value do
          map "type", to: :type, render_default: true
          map "algorithm", to: :algorithm
          map "hashValue", to: :hash_value
        end

        def self.hashes(values, algorithm: "sha256")
          Array(values).compact.map(&:to_s).reject(&:empty?).uniq.sort
            .map do |value|
            new(algorithm: algorithm, hash_value: value)
          end
        end
      end

      class GraphNode < Lutaml::Model::Serializable
        attribute :type, :string

        key_value do
          map "type", to: :type
        end
      end

      class CreationInfo < GraphNode
        attribute :id, :string
        attribute :spec_version, :string
        attribute :created, :string
        attribute :created_by, :string, collection: true, default: []
        attribute :created_using, :string, collection: true, default: []

        key_value do
          map "@id", to: :id
          map "type", to: :type
          map "specVersion", to: :spec_version
          map "created", to: :created
          map "createdBy", to: :created_by, render_empty: true
          map "createdUsing", to: :created_using, render_empty: true
        end
      end

      class Tool < GraphNode
        attribute :spdx_id, :string
        attribute :name, :string
        attribute :creation_info, :string

        key_value do
          map "type", to: :type
          map "spdxId", to: :spdx_id
          map "name", to: :name
          map "creationInfo", to: :creation_info
        end
      end

      class Organization < GraphNode
        attribute :spdx_id, :string
        attribute :name, :string
        attribute :creation_info, :string

        key_value do
          map "type", to: :type
          map "spdxId", to: :spdx_id
          map "name", to: :name
          map "creationInfo", to: :creation_info
        end
      end

      class DocumentElement < GraphNode
        attribute :spdx_id, :string
        attribute :creation_info, :string
        attribute :name, :string
        attribute :profile_conformance, :string, collection: true, default: []
        attribute :element, :string, collection: true, default: []
        attribute :root_element, :string, collection: true, default: []

        key_value do
          map "type", to: :type
          map "spdxId", to: :spdx_id
          map "creationInfo", to: :creation_info
          map "name", to: :name
          map "profileConformance", to: :profile_conformance, render_empty: true
          map "element", to: :element, render_empty: true
          map "rootElement", to: :root_element, render_empty: true
        end
      end

      class SbomElement < GraphNode
        attribute :spdx_id, :string
        attribute :creation_info, :string
        attribute :name, :string
        attribute :software_sbom_type, :string, collection: true, default: []
        attribute :element, :string, collection: true, default: []
        attribute :root_element, :string, collection: true, default: []

        key_value do
          map "type", to: :type
          map "spdxId", to: :spdx_id
          map "creationInfo", to: :creation_info
          map "name", to: :name
          map "software_sbomType", to: :software_sbom_type, render_empty: true
          map "element", to: :element, render_empty: true
          map "rootElement", to: :root_element, render_empty: true
        end
      end

      class Package < GraphNode
        attribute :spdx_id, :string
        attribute :creation_info, :string
        attribute :name, :string
        attribute :software_package_version, :string
        attribute :software_download_location, :string
        attribute :software_home_page, :string
        attribute :software_copyright_text, :string
        attribute :software_attribution_text, :string
        attribute :software_primary_purpose, :string
        attribute :software_source_info, :string
        attribute :supplied_by, :string
        attribute :comment, :string
        attribute :verified_using, HashValue, collection: true, default: []

        key_value do
          map "type", to: :type
          map "spdxId", to: :spdx_id
          map "creationInfo", to: :creation_info
          map "name", to: :name
          map "software_packageVersion", to: :software_package_version,
                                         render_nil: false
          map "software_downloadLocation", to: :software_download_location,
                                           render_nil: false
          map "software_homePage", to: :software_home_page, render_nil: false
          map "software_primaryPurpose", to: :software_primary_purpose,
                                         render_nil: false
          map "software_copyrightText", to: :software_copyright_text,
                                        render_nil: false
          map "software_attributionText", to: :software_attribution_text,
                                          render_nil: false
          map "software_sourceInfo", to: :software_source_info,
                                     render_nil: false
          map "suppliedBy", to: :supplied_by, render_nil: false
          map "comment", to: :comment, render_nil: false
          map "verifiedUsing", to: :verified_using
        end
      end

      class File < GraphNode
        attribute :spdx_id, :string
        attribute :creation_info, :string
        attribute :name, :string
        attribute :content_type, :string
        attribute :software_primary_purpose, :string
        attribute :software_copyright_text, :string
        attribute :comment, :string
        attribute :verified_using, HashValue, collection: true, default: []

        key_value do
          map "type", to: :type
          map "spdxId", to: :spdx_id
          map "creationInfo", to: :creation_info
          map "name", to: :name
          map "contentType", to: :content_type, render_nil: false
          map "software_primaryPurpose", to: :software_primary_purpose,
                                         render_nil: false
          map "software_copyrightText", to: :software_copyright_text,
                                        render_nil: false
          map "comment", to: :comment, render_nil: false
          map "verifiedUsing", to: :verified_using
        end
      end

      class LicenseExpression < GraphNode
        attribute :spdx_id, :string
        attribute :creation_info, :string
        attribute :license_expression, :string

        key_value do
          map "type", to: :type
          map "spdxId", to: :spdx_id
          map "creationInfo", to: :creation_info
          map "simplelicensing_licenseExpression", to: :license_expression
        end
      end

      class Relationship < GraphNode
        attribute :spdx_id, :string
        attribute :creation_info, :string
        attribute :from, :string
        attribute :to, :string, collection: true, default: []
        attribute :relationship_type, :string

        key_value do
          map "type", to: :type
          map "spdxId", to: :spdx_id
          map "creationInfo", to: :creation_info
          map "from", to: :from
          map "to", to: :to, render_empty: true
          map "relationshipType", to: :relationship_type
        end
      end

      class Document < Lutaml::Model::Serializable
        NODE_CLASSES = [
          CreationInfo, Tool, Organization, DocumentElement, SbomElement,
          Package, File, LicenseExpression, Relationship
        ].freeze

        CLASS_MAP = RactorSupport.deep_freeze(
          {
            "CreationInfo" => "Fontist::Sbom::Spdx::CreationInfo",
            "Tool" => "Fontist::Sbom::Spdx::Tool",
            "Organization" => "Fontist::Sbom::Spdx::Organization",
            "SpdxDocument" => "Fontist::Sbom::Spdx::DocumentElement",
            "software_Sbom" => "Fontist::Sbom::Spdx::SbomElement",
            "software_Package" => "Fontist::Sbom::Spdx::Package",
            "software_File" => "Fontist::Sbom::Spdx::File",
            "simplelicensing_LicenseExpression" =>
              "Fontist::Sbom::Spdx::LicenseExpression",
            "Relationship" => "Fontist::Sbom::Spdx::Relationship",
          },
        )

        attribute :context, :string
        attribute :graph, GraphNode, collection: true,
                                     polymorphic: NODE_CLASSES, default: []

        key_value do
          map "@context", to: :context
          map "@graph", to: :graph, polymorphic: {
            attribute: :type,
            class_map: CLASS_MAP,
          }
        end
      end

      class << self
        def document(lockfile)
          Builder.new(lockfile).document
        end

        def json(lockfile)
          "#{Fontist::JSON.pretty(document(lockfile).to_hash)}\n"
        end
      end

      # Assembles the SPDX 3.0.1 JSON-LD graph from a lockfile.
      class Builder
        def initialize(lockfile)
          @lockfile = lockfile
          @fingerprint = Sbom.fingerprint(lockfile)
          @base = "https://fontist.org/spdx/#{@fingerprint[0, 16]}#"
        end

        def document
          creation = creation_info
          tool = tool_node
          org = organization_node
          packages = []
          files = []
          licenses = []
          supplier_orgs = []
          relationships_data = []
          package_ids = []
          file_ids = []
          license_ids = []

          Array(@lockfile.formulas).each do |formula|
            package_id = id("package", formula.key)
            supplier_id = id("supplier", formula.key)
            supplier_orgs << Organization.new(
              type: "Organization",
              spdx_id: supplier_id,
              name: supplier_name(formula),
              creation_info: CREATION_ID,
            )
            package_ids << package_id
            formula_file_ids = []

            Array(formula.fonts).each do |font|
              Array(font.styles).each do |style|
                file_id = id(
                  "file",
                  "#{formula.key}/#{font.name}/#{style.type}/#{style.font}",
                )
                files << file_node(file_id, formula, font, style)
                formula_file_ids << file_id
                file_ids << file_id
              end
            end

            license_id = nil
            spdx = formula.spdx_license.to_s.strip
            unless spdx.empty?
              license_id = id("license", "#{formula.key}/#{spdx}")
              licenses << LicenseExpression.new(
                type: "simplelicensing_LicenseExpression",
                spdx_id: license_id,
                creation_info: CREATION_ID,
                license_expression: spdx,
              )
              license_ids << license_id
            end

            packages << package_node(package_id, formula, supplier_id)
            unless formula_file_ids.empty?
              relationships_data << [package_id, formula_file_ids.sort,
                                     "contains"]
            end
            if license_id
              relationships_data << [package_id, [license_id],
                                     "hasDeclaredLicense"]
            end
          end

          relationships = relationships_data.sort_by do |from, to, type|
            [type, from, to.join(",")]
          end.each_with_index.map do |(from, to, type), index|
            Relationship.new(
              type: "Relationship",
              spdx_id: "#{@base}relationship-#{index + 1}",
              creation_info: CREATION_ID,
              from: from,
              to: to,
              relationship_type: type,
            )
          end
          relationship_ids = relationships.map(&:spdx_id)
          sbom_id = id("sbom", "fontist")
          document_id = id("document", "fontist")

          sbom_node = SbomElement.new(
            type: "software_Sbom",
            spdx_id: sbom_id,
            creation_info: CREATION_ID,
            name: "fontist-sbom",
            software_sbom_type: ["analyzed"],
            element: (package_ids + file_ids).sort,
            root_element: package_ids.sort,
          )
          document_node = DocumentElement.new(
            type: "SpdxDocument",
            spdx_id: document_id,
            creation_info: CREATION_ID,
            name: "fontist-sbom",
            profile_conformance: %w[core software licensing],
            element: ([sbom_id] + package_ids + file_ids + license_ids +
              relationship_ids + supplier_orgs.map(&:spdx_id) +
              [tool.spdx_id, org.spdx_id]).sort,
            root_element: [sbom_id],
          )

          graph = [
            creation, tool, org, *supplier_orgs, document_node, sbom_node,
            *packages, *files, *licenses, *relationships
          ]
          Document.new(context: CONTEXT, graph: graph)
        end

        private

        def creation_info
          CreationInfo.new(
            id: CREATION_ID,
            type: "CreationInfo",
            spec_version: SPEC_VERSION,
            created: Sbom.timestamp(@lockfile),
            created_by: [id("agent", "fontist")],
            created_using: [id("tool", "fontist")],
          )
        end

        def tool_node
          Tool.new(
            type: "Tool",
            spdx_id: id("tool", "fontist"),
            name: "fontist",
            creation_info: CREATION_ID,
          )
        end

        def organization_node
          Organization.new(
            type: "Organization",
            spdx_id: id("agent", "fontist"),
            name: "Fontist",
            creation_info: CREATION_ID,
          )
        end

        def package_node(package_id, formula, supplier_id)
          Package.new(
            type: "software_Package",
            spdx_id: package_id,
            creation_info: CREATION_ID,
            name: formula.name,
            software_package_version: package_version(formula),
            software_download_location: first_resource_url(formula),
            software_home_page: formula.homepage,
            software_primary_purpose: "other",
            software_copyright_text: formula.copyright || "NOASSERTION",
            software_attribution_text: attribution_text(formula),
            software_source_info: source_info(formula),
            supplied_by: supplier_id,
            comment: package_comment(formula),
            verified_using: resource_hashes(formula),
          )
        end

        def supplier_name(formula)
          name = formula.repository.to_s.strip
          name = formula.homepage.to_s.strip if name.empty?
          name.empty? ? formula.name.to_s : name
        end

        def file_node(file_id, formula, font, style)
          File.new(
            type: "software_File",
            spdx_id: file_id,
            creation_info: CREATION_ID,
            name: style.font,
            content_type: Sbom.mime_type(style.font),
            software_primary_purpose: "file",
            software_copyright_text: style.copyright || formula.copyright ||
              "NOASSERTION",
            comment: file_comment(formula, font, style),
            verified_using: HashValue.hashes(style.file_sha256),
          )
        end

        def package_version(formula)
          version = formula.font_version.to_s.strip
          return version unless version.empty?

          versions = Array(formula.fonts).flat_map do |font|
            Array(font.styles).map { |style| style.version.to_s.strip }
          end.reject(&:empty?).uniq.sort
          return versions.join(", ") unless versions.empty?

          digest = formula.digest.to_s.strip
          digest.empty? ? "unknown" : digest
        end

        def first_resource_url(formula)
          resource = Array(formula.resources).find do |r|
            Array(r.urls).any?
          end
          url = Array(resource&.urls).first
          url.nil? ? "NOASSERTION" : url.to_s
        end

        def resource_hashes(formula)
          values = Array(formula.resources).flat_map do |resource|
            Array(resource.sha256)
          end
          HashValue.hashes(values)
        end

        def attribution_text(formula)
          spdx = formula.spdx_license.to_s.strip
          license_label = spdx.empty? ? "no SPDX identifier" : spdx
          "fontist: license_category=#{formula.license_category}; " \
            "license=#{license_label}; rfn=#{formula.rfn}"
        end

        def source_info(formula)
          parts = [
            "fontist:formula=#{formula.key}",
            "sources=#{Array(formula.sources).join(',')}",
          ]
          unless @lockfile.formula_repo_commit.to_s.empty?
            parts << "formula_repo_commit=#{@lockfile.formula_repo_commit}"
          end
          parts.join("; ")
        end

        def package_comment(formula)
          fs_types = Array(formula.fonts).flat_map do |font|
            Array(font.styles).map do |style|
              format("0x%04x", style.fs_type.to_i)
            end
          end.uniq.sort
          embeddings = Array(formula.fonts).flat_map do |font|
            Array(font.styles).flat_map { |style| Array(style.embedding) }
          end.uniq.sort
          [
            "fontist:formula=#{formula.key}",
            "fontist:license_category=#{formula.license_category}",
            "fontist:rfn=#{formula.rfn}",
            "fontist:fs_type=#{fs_types.join(',')}",
            "fontist:embedding=#{embeddings.join(',')}",
            "fontist:sources=#{Array(formula.sources).join(',')}",
          ].join("; ")
        end

        def file_comment(formula, font, style)
          resource = resource_for_style(formula, style)
          parts = [
            "fontist:formula=#{formula.key}",
            "fontist:font=#{font.name}",
            "fontist:style=#{style.type}",
            "fontist:rfn=#{formula.rfn}",
            "fontist:fs_type=#{format('0x%04x', style.fs_type.to_i)}",
            "fontist:embedding=#{Array(style.embedding).join(',')}",
            "fontist:sources=#{Array(formula.sources).join(',')}",
          ]
          if style.version
            parts << "fontist:font_version=#{style.version}"
          end
          if style.variable_font
            parts << "fontist:variable_font=true"
          end
          if resource
            parts << "fontist:resource=#{resource.name}"
            unless Array(resource.sha256).empty?
              parts << "fontist:resource_sha256=" \
                       "#{Array(resource.sha256).join(',')}"
            end
            unless Array(resource.urls).empty?
              parts << "fontist:resource_urls=#{Array(resource.urls).join(',')}"
            end
          end
          parts.join("; ")
        end

        def resource_for_style(formula, style)
          resources = Array(formula.resources)
          if style.source_resource
            named = resources.find do |resource|
              resource.name.to_s == style.source_resource.to_s
            end
            return named if named
          end
          resources.find do |resource|
            Array(resource.files).any? do |file|
              ::File.basename(file.to_s) == ::File.basename(style.font.to_s)
            end
          end || resources.first
        end

        def id(prefix, raw)
          "#{@base}#{prefix}-#{Sbom.slug(raw)}"
        end
      end
    end
  end
end

# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
