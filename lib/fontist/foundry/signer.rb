# The checks mirror the package/provenance on-disk formats and stay
# linear; structural metrics do not apply.
# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "openssl"

module Fontist
  module Foundry
    # A generated signing key pair and its fingerprint-based key id.
    class KeyPair
      attr_reader :algorithm, :private_key_pem, :public_key_pem, :key_id

      def initialize(algorithm:, private_key_pem:, public_key_pem:, key_id:)
        @algorithm = algorithm
        @private_key_pem = private_key_pem
        @public_key_pem = public_key_pem
        @key_id = key_id
      end
    end

    # Detached manifest signing with OpenSSL keys (Ed25519, RSA-SHA256 or
    # ECDSA P-256/SHA-256). A foundry holds the private key; customers pin
    # the public key out of band and pass it to `fontist foundry verify` /
    # `fontist foundry setup`.
    module Signer
      ALGORITHMS = %w[ed25519 rsa-sha256 ecdsa-sha256].freeze
      DIGEST_ALGORITHMS = %w[rsa-sha256 ecdsa-sha256].freeze

      module_function

      def generate(algorithm: "ed25519")
        unless ALGORITHMS.include?(algorithm.to_s)
          raise Error, "Unsupported signing algorithm: #{algorithm.inspect}. " \
                       "Use one of: #{ALGORITHMS.join(', ')}"
        end

        key = generate_key(algorithm.to_s)
        private_pem = key.private_to_pem
        public_pem = key.public_to_pem
        KeyPair.new(
          algorithm: algorithm.to_s,
          private_key_pem: private_pem,
          public_key_pem: public_pem,
          key_id: fingerprint(public_pem),
        )
      rescue OpenSSL::PKey::PKeyError => e
        raise Error, "Could not generate #{algorithm} key: #{e.message}"
      end

      def sign(data, private_key_pem:, key_id: nil)
        key = load_key(private_key_pem)
        algorithm = algorithm_for(key)
        raw = if DIGEST_ALGORITHMS.include?(algorithm)
                key.sign(OpenSSL::Digest.new("SHA256"), data)
              else
                key.sign(nil, data)
              end
        id = key_id.to_s.empty? ? fingerprint(public_pem_for(key)) : key_id
        Signature.new(
          algorithm: algorithm,
          key_id: id,
          signature: [raw].pack("m0"),
        ).validate!
      rescue OpenSSL::PKey::PKeyError => e
        raise Error, "Could not sign manifest: #{e.message}"
      end

      def verify?(data, signature, public_key_pem:)
        key = load_key(public_key_pem)
        return false unless signature.algorithm == algorithm_for(key)

        raw = signature.signature.to_s.unpack1("m")
        return false if raw.nil? || raw.empty?

        digest = if DIGEST_ALGORITHMS.include?(signature.algorithm)
                   OpenSSL::Digest.new("SHA256")
                 end
        key.verify(digest, raw, data)
      rescue OpenSSL::PKey::PKeyError, ArgumentError, Error
        false
      end

      def fingerprint(public_key_pem)
        key = OpenSSL::PKey.read(public_key_pem)
        public_key = OpenSSL::PKey.read(key.public_to_pem)
        "sha256:#{OpenSSL::Digest::SHA256.hexdigest(public_key.public_to_der)}"
      rescue OpenSSL::PKey::PKeyError => e
        raise Error, "Invalid public key: #{e.message}"
      end

      def public_key_pem_from_private(private_key_pem)
        key = OpenSSL::PKey.read(private_key_pem)
        key.public_to_pem
      rescue OpenSSL::PKey::PKeyError => e
        raise Error, "Invalid signing key: #{e.message}"
      end

      def read_private_key(path)
        raise Error, "Signing key not found: #{path}" unless File.file?(path)

        content = File.read(path)
        OpenSSL::PKey.read(content)
        content
      rescue OpenSSL::PKey::PKeyError => e
        raise Error, "Invalid signing key #{path}: #{e.message}"
      end

      # Accept either PEM content or a path to a public key file.
      def resolve_public_key(value)
        if value.to_s.include?("BEGIN")
          value.to_s
        elsif File.file?(value.to_s)
          File.read(value.to_s)
        else
          raise Error, "Public key not found: #{value}"
        end
      end

      def algorithm_for(key)
        oid = key.oid.to_s.downcase
        return "ed25519" if oid == "ed25519"
        return "rsa-sha256" if key.is_a?(OpenSSL::PKey::RSA)
        return "ecdsa-sha256" if key.is_a?(OpenSSL::PKey::EC)

        raise Error, "Unsupported signing key type: #{key.oid.inspect}"
      end

      def generate_key(algorithm)
        case algorithm
        when "ed25519"
          OpenSSL::PKey.generate_key("ED25519")
        when "rsa-sha256"
          OpenSSL::PKey::RSA.generate(3072)
        when "ecdsa-sha256"
          OpenSSL::PKey::EC.generate("prime256v1")
        else
          raise Error, "Unsupported signing algorithm: #{algorithm.inspect}"
        end
      end

      def load_key(pem)
        OpenSSL::PKey.read(pem)
      rescue OpenSSL::PKey::PKeyError => e
        raise Error, "Invalid OpenSSL key: #{e.message}"
      end

      def public_pem_for(key)
        OpenSSL::PKey.read(key.public_to_pem).public_to_pem
      end
    end
  end
end
# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
