module Fontist
  module Utils
    # Archive extraction across omnizip versions: omnizip 0.4.34 flattened
    # the bundled Excavate module into Omnizip::Extraction; 0.4.33 only
    # ships the Excavate constant that omnizip re-exported.
    module Omnizip
      def self.archive_class
        if ::Omnizip::Extraction.const_defined?(:Archive)
          ::Omnizip::Extraction::Archive
        else
          ::Excavate::Archive
        end
      end
    end
  end
end
