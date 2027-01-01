require "digest"
require "fileutils"
require "time"

module Fontist
  # Foundry-facing private repository and licensing delivery
  # (fontist/fontist#694).
  #
  # A foundry packages licensed font formulas, license terms and attribution
  # into a signed, checksummed package (`fontist foundry build`), publishes
  # it to a private distribution repository (`fontist foundry publish`), and
  # customers install and verify it with `fontist foundry setup`.
  module Foundry
    class Error < Errors::GeneralError; end
    class VerificationError < Error; end

    autoload :Paths, "#{__dir__}/foundry/paths"
    autoload :FormulaSpec, "#{__dir__}/foundry/metadata"
    autoload :Metadata, "#{__dir__}/foundry/metadata"
    autoload :FileEntry, "#{__dir__}/foundry/manifest"
    autoload :ManifestFormula, "#{__dir__}/foundry/manifest"
    autoload :Manifest, "#{__dir__}/foundry/manifest"
    autoload :Signature, "#{__dir__}/foundry/signature"
    autoload :AttributionEntry, "#{__dir__}/foundry/attribution"
    autoload :AttributionDocument, "#{__dir__}/foundry/attribution"
    autoload :KeyPair, "#{__dir__}/foundry/signer"
    autoload :Signer, "#{__dir__}/foundry/signer"
    autoload :Checksums, "#{__dir__}/foundry/checksums"
    autoload :Builder, "#{__dir__}/foundry/builder"
    autoload :Verifier, "#{__dir__}/foundry/verifier"
    autoload :TrustRecord, "#{__dir__}/foundry/trust_record"
    autoload :TrustStore, "#{__dir__}/foundry/trust_record"
    autoload :Git, "#{__dir__}/foundry/git"
    autoload :Publisher, "#{__dir__}/foundry/publisher"
    autoload :Installer, "#{__dir__}/foundry/installer"
    autoload :AuditFile, "#{__dir__}/foundry/auditor"
    autoload :AuditFormula, "#{__dir__}/foundry/auditor"
    autoload :AuditFoundry, "#{__dir__}/foundry/auditor"
    autoload :AuditReport, "#{__dir__}/foundry/auditor"
    autoload :Auditor, "#{__dir__}/foundry/auditor"
    autoload :CliTemplate, "#{__dir__}/foundry/cli_template"

    class << self
      def repo_path(name)
        Fontist.private_formulas_path.join(name.to_s)
      end

      def build(source_dir, output_dir:, signing_key:, key_id: nil,
                created_at: nil)
        Builder.new(source_dir, output_dir: output_dir,
                                signing_key: signing_key, key_id: key_id,
                                created_at: created_at).call
      end

      def verify(package_dir, public_key:)
        Verifier.new(package_dir, public_key: public_key).call
      end

      def audit(name = nil, trust_store: TrustStore.new)
        Auditor.new(trust_store).call(name)
      end
    end
  end
end
