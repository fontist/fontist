lib = File.expand_path("lib", __dir__)
$LOAD_PATH.unshift(lib) unless $LOAD_PATH.include?(lib)
require "fontist/version"

Gem::Specification.new do |spec|
  spec.name          = "fontist"
  spec.version       = Fontist::VERSION
  spec.authors       = ["Ribose Inc."]
  spec.email         = ["open.source@ribose.com"]

  # rubocop:disable Layout/LineLength
  spec.summary       = "Install openly-licensed fonts on Windows, Linux and Mac!"
  spec.description   = "Install openly-licensed fonts on Windows, Linux and Mac!"
  # rubocop:enable Layout/LineLength
  spec.homepage      = "https://github.com/fontist/fontist"
  spec.license       = "BSD-2-Clause"

  spec.post_install_message = "Please run `fontist update` to fetch formulas."

  spec.required_ruby_version = Gem::Requirement.new(">= 3.0.0")

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/fontist/fontist"
  spec.metadata["changelog_uri"] = "https://github.com/fontist/fontist"
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.require_paths = ["lib"]
  spec.extensions = ["ext/fontist_native/extconf.rb"]
  # The cross-gem dock swaps in a build-only Gemfile; the installed gem does
  # not need one, so keep the package independent of that build-time file.
  spec.files         = `git ls-files -z`.split("\x0").reject do |f|
    f.match(%r{^(bin|test|spec|features)/}) || f == "Gemfile"
  end
  spec.bindir        = "exe"
  spec.executables   = ["fontist"]

  spec.add_dependency "down", "~> 5.0"
  spec.add_dependency "omnizip", "~> 0.4", ">= 0.4.33"
  spec.add_dependency "fontisan", "~> 0.4", ">= 0.4.64"
  spec.add_dependency "fuzzy_match", "~> 2.1"
  spec.add_dependency "git", "~> 6.0"
  spec.add_dependency "lutaml", "~> 0.12.48"
  spec.add_dependency "marcel", "~> 2.1.0"
  spec.add_dependency "moxml", "~> 0.6.67"
  # rb_sys/mkmf at source-gem install time (see ext/fontist_native).
  spec.add_dependency "rb_sys", "~> 0.9.130"
  spec.add_dependency "octokit", "~> 10.0"
  spec.add_dependency "paint", "~> 2.3"
  spec.add_dependency "parallel", "~> 1.24"
  spec.add_dependency "plist", "~> 3.0"
  spec.add_dependency "socksify", "~> 1.7"
  spec.add_dependency "thor", "~> 1.4"
  spec.add_dependency "unibuf", "~> 0.1"
  spec.add_dependency "yeptris", "~> 0.6.55"
end
