require "bundler/gem_tasks"
require "rspec/core/rake_task"
require "rubocop/rake_task"
require "net/http"
require "uri"
require "fileutils"

# Load custom tasks from lib/tasks
Dir.glob("lib/tasks/*.rake").each { |r| load r }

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
