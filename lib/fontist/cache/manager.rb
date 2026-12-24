module Fontist
  module Cache
    # Central cache manager for font index caching operations
    class Manager
      class << self
        # The cache directory and the stores are determined lazily and live
        # in per-Ractor context information (fontist/fontist#643).
        def cache_dir
          Fontist.context.local_fetch(:cache_manager_dir) do
            Fontist.root_path.join("cache")
          end
        end

        # Public API for cache operations
        def get(key, namespace: nil)
          store(namespace).get(key)
        end

        def set(key, value, ttl: nil, namespace: nil)
          Fontist::RactorSupport.assert_main_ractor!("Fontist cache write")
          store(namespace).set(key, value, ttl: ttl)
        end

        def delete(key, namespace: nil)
          Fontist::RactorSupport.assert_main_ractor!("Fontist cache write")
          store(namespace).delete(key)
        end

        def clear(namespace: nil)
          Fontist::RactorSupport.assert_main_ractor!("Fontist cache write")
          return clear_all unless namespace

          store(namespace).clear
        end

        # Convenience methods for directory-level caching
        def get_directory_fonts(directory_path)
          get("directory:#{directory_path}", namespace: :indexes)
        end

        def set_directory_fonts(directory_path, fonts)
          set("directory:#{directory_path}", fonts, ttl: 3600,
                                                    namespace: :indexes)
        end

        private

        def store(namespace)
          stores = Fontist.context.local_fetch(:cache_manager_stores) { {} }
          stores[namespace ||= :default] ||=
            Store.new(cache_dir.join(namespace.to_s))
        end

        def clear_all
          Dir.glob(cache_dir.join("*")).each do |path|
            next if [".", ".."].include?(path)

            begin
              FileUtils.rm_rf(path)
            rescue StandardError
              nil
            end
          end
        end
      end
    end
  end
end
