require "bundler/gem_tasks"
require "rspec/core/rake_task"
require "rubocop/rake_task"
require "net/http"
require "uri"
require "fileutils"

# Load custom tasks from lib/tasks
Dir.glob("lib/tasks/*.rake").each { |r| load r }

# A musl cdylib cannot link with a static C runtime. rb-sys-dock exports the
# cross target as RUST_TARGET; the release workflow sets the same flag.
rust_target = ENV["CARGO_BUILD_TARGET"] || ENV["RUST_TARGET"] || ENV.fetch("RUBY_TARGET", nil)
if rust_target.to_s.include?("musl") && !ENV.fetch("RUSTFLAGS", "").include?("crt-static")
  ENV["RUSTFLAGS"] = [ENV.fetch("RUSTFLAGS", nil),
                      "-C target-feature=-crt-static"].compact.join(" ")
end

begin
  # rb_sys/extensiontask subclasses rake-compiler's task and prints "Please
  # install rake-compiler" (then raises) when that gem is absent, so the
  # plain require of rb_sys is not enough of a guard: require rake-compiler's
  # own entry point first — a LoadError there leaves the compile task out
  # and everything else on the pure-Ruby tier.
  require "rake/extensiontask"
  require "rb_sys/extensiontask"
  gemspec = Gem::Specification.load("fontist.gemspec")
  RbSys::ExtensionTask.new("fontist_native", gemspec) do |ext|
    ext.lib_dir = "lib/fontist"

    # Runs when a platform gem's spec is assembled: the platform gem carries
    # the :ffi tier's cdylib too, next to the magnus extension, so the ffi
    # tier works without a toolchain at install time.
    ext.cross_compiling do |spec|
      Rake::Task["cdylib:vendor"].invoke
      spec.files += Dir["lib/fontist/ffi/*.{so,dylib,dll}"]
    end
  end
rescue LoadError
  # rake-compiler or rb_sys absent (a bundle without the toolchain gems):
  # the compile task is unavailable; everything else works on the
  # pure-Ruby tier.
rescue RbSys::CargoMetadataError
  # No cargo on this machine (the Arch Linux test container): the task
  # class shells out to `cargo metadata` at load time. Plain rake must
  # still work on the pure-Ruby tier.
  raise if ENV["FONTIST_NATIVE"] == "1"
end

# The :ffi tier's shared library (ext/fontist_cdylib, the C ABI of the same
# fontist-rs kernel the magnus extension binds).
namespace :cdylib do
  desc "Build ext/fontist_cdylib with cargo and install it under lib/fontist/ffi/"
  task build: :vendor

  desc "Build the cdylib for the active cross target and vendor it into lib/fontist/ffi/"
  task :vendor do
    require "rbconfig"
    ext = File.expand_path("ext/fontist_cdylib", __dir__)
    triple = ENV["CARGO_BUILD_TARGET"] || ENV.fetch("RUST_TARGET", nil)
    if triple.nil? && ENV.key?("RUBY_TARGET") # a cross build outside rb-sys-dock
      require "rb_sys/toolchain_info"
      triple = RbSys::ToolchainInfo.new(ENV.fetch("RUBY_TARGET")).rust_target
    end
    args = ["cargo", "build", "--release", "--locked",
            "--manifest-path", File.join(ext, "Cargo.toml")]
    args += ["--target", triple] if triple
    sh(*args)
    release = File.join(ENV.fetch("CARGO_TARGET_DIR", File.join(ext, "target")),
                        triple.to_s, "release")
    built = Dir[File.join(release, "{lib,}fontist_cdylib.{so,dylib,dll}")].first
    abort "cdylib not found under #{release}" unless built

    dest = File.expand_path("lib/fontist/ffi", __dir__)
    FileUtils.mkdir_p(dest)
    FileUtils.cp(built, dest)
  end
end

desc "Build the source gem for the RUBY platform"
task "gem:native:any" => %w[build]

RSpec::Core::RakeTask.new(:spec)
RuboCop::RakeTask.new

# Ensure catalogs are downloaded before running tests
task :ensure_catalogs do
  catalogs_dir = "spec/fixtures/macos_catalogs"
  required_catalogs = %w[
    com_apple_MobileAsset_Font3.xml
    com_apple_MobileAsset_Font4.xml
    com_apple_MobileAsset_Font5.xml
    com_apple_MobileAsset_Font6.xml
    com_apple_MobileAsset_Font7.xml
    com_apple_MobileAsset_Font8.xml
  ]

  missing_catalogs = required_catalogs.reject do |catalog|
    File.exist?(File.join(catalogs_dir, catalog))
  end

  if missing_catalogs.any?
    puts "Missing macOS catalog files: #{missing_catalogs.join(', ')}"
    puts "Downloading catalogs..."
    Rake::Task[:download_macos_catalogs].invoke
  else
    puts "macOS catalogs are present"
  end
end

task default: %i[ensure_catalogs spec]

desc "Download macOS font catalog XML files from Apple"
task :download_macos_catalogs do
  catalogs_dir = "spec/fixtures/macos_catalogs"
  FileUtils.mkdir_p(catalogs_dir)

  catalogs = {
    "com_apple_MobileAsset_Font3" => "https://mesu.apple.com/assets/macos/com_apple_MobileAsset_Font3/com_apple_MobileAsset_Font3.xml",
    "com_apple_MobileAsset_Font4" => "https://mesu.apple.com/assets/macos/com_apple_MobileAsset_Font4/com_apple_MobileAsset_Font4.xml",
    "com_apple_MobileAsset_Font5" => "https://mesu.apple.com/assets/macos/com_apple_MobileAsset_Font5/com_apple_MobileAsset_Font5.xml",
    "com_apple_MobileAsset_Font6" => "https://mesu.apple.com/assets/macos/com_apple_MobileAsset_Font6/com_apple_MobileAsset_Font6.xml",
    "com_apple_MobileAsset_Font7" => "https://mesu.apple.com/assets/macos/com_apple_MobileAsset_Font7/com_apple_MobileAsset_Font7.xml",
    "com_apple_MobileAsset_Font8" => "https://mesu.apple.com/assets/macos/com_apple_MobileAsset_Font8/com_apple_MobileAsset_Font8.xml",
  }

  catalogs.each do |name, url|
    target_file = File.join(catalogs_dir, "#{name}.xml")

    if File.exist?(target_file)
      puts "Skipping #{name}.xml (already exists)"
      next
    end

    puts "Downloading #{name}.xml from #{url}..."

    uri = URI.parse(url)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    request = Net::HTTP::Get.new(uri.request_uri)
    request["User-Agent"] = "Fontist Rake Task"

    response = http.request(request)
    File.write(target_file, response.body)

    puts "  ✓ Downloaded #{name}.xml"
  end

  puts "\nDownloaded all macOS font catalogs to #{catalogs_dir}/"
end
