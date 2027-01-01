require "lutaml/model"

module Fontist
  module Foundry
    # Detached signature envelope stored in manifest.yaml.sig. The signature
    # is over the exact bytes of manifest.yaml.
    class Signature < Lutaml::Model::Serializable
      attribute :algorithm, :string
      attribute :key_id, :string
      attribute :signature, :string

      key_value do
        map "algorithm", to: :algorithm
        map "key_id", to: :key_id
        map "signature", to: :signature
      end

      def validate!
        if algorithm.to_s.strip.empty? || key_id.to_s.strip.empty? ||
            signature.to_s.strip.empty?
          raise Error, "Signature envelope is incomplete."
        end

        self
      end
    end
  end
end
