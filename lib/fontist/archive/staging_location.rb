module Fontist
  module Archive
    # Install location that collects a formula's installed font files under
    # a staging directory instead of the real fontist library. FontInstaller
    # performs downloads, extraction and font operations as usual.
    class StagingLocation < InstallLocations::BaseLocation
      def initialize(formula, root)
        super(formula)
        @root = Pathname.new(root)
      end

      def base_path
        @root.join(formula.key)
      end

      def location_type
        :archive
      end

      def managed_location?
        true
      end

      def install_font(source_path, target_filename)
        target = base_path.join(target_filename)
        FileUtils.mkdir_p(target.dirname)
        FileUtils.cp(source_path, target)
        target.to_s
      end

      def uninstall_font(_filename)
        nil
      end

      def font_exists?(_filename)
        false
      end

      def find_fonts(_font_name, _style = nil)
        nil
      end

      protected

      def index
        nil
      end
    end
  end
end
