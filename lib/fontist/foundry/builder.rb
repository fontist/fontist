# The checks mirror the package/provenance on-disk formats and stay
# linear; structural metrics do not apply.
# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "digest"
require "fileutils"
require "time"

module Fontist
  module Foundry
    # Builds a signed, checksummed foundry package from a source directory
    # containing foundry.yaml, formula files, license terms and attribution.
    class Builder
      def initialize(source_dir, output_dir:, signing_key:, key_id: nil,
                     created_at: nil)
        @source_dir = source_dir.to_s
        @output_dir = output_dir.to_s
        @signing_key_path = signing_key.to_s
        @key_id = key_id.to_s.empty? ? nil : key_id.to_s
        @created_at = (created_at || Time.now.utc.iso8601).to_s
      end

      def call
        metadata = Metadata.from_file(
          File.join(@source_dir, "foundry.yaml"),
        )
        key_pem = Signer.read_private_key(@signing_key_path)
        public_pem = Signer.public_key_pem_from_private(key_pem)
        algorithm = Signer.algorithm_for(OpenSSL::PKey.read(key_pem))
        key_id = @key_id || Signer.fingerprint(public_pem)

        prepare_output_dir!
        file_entries = []
        formula_entries = metadata.formulas.map do |spec|
          build_formula!(metadata, spec, file_entries)
        end
        build_attribution!(metadata, formula_entries, file_entries)
        check_undeclared_formulas!(metadata)

        manifest = Manifest.new(
          schema_version: Manifest::SCHEMA_VERSION,
          name: metadata.name,
          title: metadata.title,
          description: metadata.description,
          version: metadata.version,
          homepage: metadata.homepage,
          contact: metadata.contact,
          created_at: @created_at,
          key_id: key_id,
          signature_algorithm: algorithm,
          attribution_file: Manifest::ATTRIBUTION_NAME,
          attribution_data_file: Manifest::ATTRIBUTION_DATA_NAME,
          formulas: formula_entries,
          files: file_entries.sort_by(&:path),
        ).validate!

        manifest_bytes = manifest.to_yaml
        File.binwrite(File.join(@output_dir, Manifest::MANIFEST_NAME),
                      manifest_bytes)
        signature = Signer.sign(manifest_bytes, private_key_pem: key_pem,
                                                key_id: key_id)
        File.write(File.join(@output_dir, Manifest::SIGNATURE_NAME),
                   "#{signature.to_json}\n")
        Checksums.write(
          @output_dir,
          manifest.file_paths + [Manifest::MANIFEST_NAME,
                                 Manifest::SIGNATURE_NAME],
        )
        manifest
      end

      private

      def prepare_output_dir!
        if File.exist?(@output_dir)
          unless File.directory?(@output_dir)
            raise Error, "Output path is not a directory: #{@output_dir}"
          end
          unless Dir.empty?(@output_dir)
            raise Error, "Output directory is not empty: #{@output_dir}"
          end
        else
          FileUtils.mkdir_p(@output_dir)
        end
      end

      def check_undeclared_formulas!(metadata)
        declared = metadata.formulas.map do |spec|
          Paths.safe_relative!(spec.source_formula_file)
        end
        Dir.glob(File.join(@source_dir, "formulas",
                           "*.yml")).each do |path|
          relative = Pathname.new(path)
            .relative_path_from(Pathname.new(@source_dir)).to_s.tr("\\", "/")
          next if declared.include?(relative)

          raise Error, "Formula file not declared in foundry.yaml: #{relative}"
        end
      end

      def build_formula!(metadata, spec, file_entries)
        source_path = Paths.resolve(@source_dir, spec.source_formula_file)
        unless File.file?(source_path)
          raise Error, "Formula file not found for #{spec.key}: " \
                       "#{spec.source_formula_file}"
        end

        content = File.binread(source_path)
        formula = parse_formula!(content, spec)
        package_relative = "formulas/#{spec.key}.yml"
        written = write_package_file(package_relative, content)
        file_entries << FileEntry.new(
          path: package_relative,
          sha256: written[:sha256],
          size: written[:size],
          role: "formula",
        )
        terms = build_license_terms!(metadata, spec, formula, file_entries)
        ManifestFormula.new(
          key: spec.key,
          name: formula.name.to_s,
          version: formula.font_version,
          file: package_relative,
          sha256: written[:sha256],
          license_type: formula.license_type.to_s,
          license_label: formula.license_label.to_s,
          open_license: formula.open_license,
          requires_license_agreement: formula.requires_license_agreement,
          spdx_license: formula.spdx_license,
          license_url: formula.license_url,
          copyright: formula.copyright,
          homepage: formula.homepage,
          fonts: formula.all_fonts.filter_map(&:name).uniq,
          license_terms_path: terms && terms[:path],
          license_terms_sha256: terms && terms[:sha256],
          attribution: spec.attribution,
        )
      end

      def parse_formula!(content, spec)
        formula = Formula.from_yaml(content)
        if formula.name.to_s.strip.empty?
          raise Error, "Formula '#{spec.key}' has no font family name."
        end
        if formula.schema_version && ![5, 6].include?(formula.schema_version)
          raise Error,
                "Formula '#{spec.key}' must use schema_version 5 or 6."
        end

        formula
      rescue Error
        raise
      rescue StandardError => e
        raise Error, "Invalid formula '#{spec.key}': #{e.message}"
      end

      def build_license_terms!(metadata, spec, formula, file_entries)
        source_relative = if spec.license_terms.to_s.empty?
                            metadata.license_terms
                          else
                            spec.license_terms
                          end
        if source_relative.to_s.empty?
          if formula.license_required?
            raise Error, "Formula '#{spec.key}' requires a license " \
                         "agreement; declare license_terms in foundry.yaml."
          end

          return nil
        end

        source_path = Paths.resolve(@source_dir, source_relative)
        unless File.file?(source_path)
          raise Error, "License terms file not found for #{spec.key}: " \
                       "#{source_relative}"
        end

        content = File.binread(source_path)
        if content.strip.empty?
          raise Error, "License terms file is empty for #{spec.key}: " \
                       "#{source_relative}"
        end

        package_relative = "licenses/#{spec.key}.txt"
        written = write_package_file(package_relative, content)
        file_entries << FileEntry.new(
          path: package_relative,
          sha256: written[:sha256],
          size: written[:size],
          role: "license_terms",
        )
        { path: package_relative, sha256: written[:sha256] }
      end

      def build_attribution!(metadata, formulas, file_entries)
        entries = formulas.map do |formula|
          AttributionEntry.new(
            key: formula.key,
            name: formula.name,
            license_type: formula.license_type,
            license_label: formula.license_label,
            spdx_license: formula.spdx_license,
            license_url: formula.license_url,
            copyright: formula.copyright,
            license_terms_path: formula.license_terms_path,
            fonts: formula.fonts,
            attribution: formula.attribution,
          )
        end
        document = AttributionDocument.new(
          schema_version: AttributionDocument::SCHEMA_VERSION,
          foundry: metadata.name,
          foundry_title: metadata.title,
          version: metadata.version,
          generated_at: @created_at,
          entries: entries,
        )
        data_content = document.to_yaml
        markdown_content = attribution_markdown(metadata, formulas)
        data_written = write_package_file(Manifest::ATTRIBUTION_DATA_NAME,
                                          data_content)
        markdown_written = write_package_file(Manifest::ATTRIBUTION_NAME,
                                              markdown_content)
        file_entries << FileEntry.new(
          path: Manifest::ATTRIBUTION_DATA_NAME,
          sha256: data_written[:sha256],
          size: data_written[:size],
          role: "attribution",
        )
        file_entries << FileEntry.new(
          path: Manifest::ATTRIBUTION_NAME,
          sha256: markdown_written[:sha256],
          size: markdown_written[:size],
          role: "attribution",
        )
      end

      def attribution_markdown(metadata, formulas)
        title = metadata.title.to_s.empty? ? metadata.name : metadata.title
        lines = [
          "# Attribution notices — #{title} #{metadata.version}",
          "",
          "Package: #{metadata.name} #{metadata.version}",
          "",
        ]
        formulas.each do |formula|
          lines.concat(attribution_section(formula))
        end
        "#{lines.join("\n")}\n"
      end

      def attribution_section(formula)
        title = formula.name.to_s.empty? ? formula.key : formula.name
        lines = [
          "## #{title} (`#{formula.key}`)",
          "",
          "- License: #{formula.license_label}",
        ]
        lines << "- SPDX: #{formula.spdx_license}" if formula.spdx_license
        lines << "- License URL: #{formula.license_url}" if formula.license_url
        lines << "- Copyright: #{formula.copyright}" if formula.copyright
        if formula.license_terms_path
          lines << "- License terms: #{formula.license_terms_path}"
        end
        if Array(formula.fonts).any?
          lines << "- Fonts: #{formula.fonts.join(', ')}"
        end
        lines << "- Attribution: #{formula.attribution}" if formula.attribution
        lines << ""
        lines
      end

      def write_package_file(relative, content)
        path = Paths.resolve(@output_dir, relative)
        FileUtils.mkdir_p(File.dirname(path))
        File.binwrite(path, content)
        {
          sha256: ::Digest::SHA256.hexdigest(content),
          size: content.bytesize,
        }
      end
    end
  end
end
# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
