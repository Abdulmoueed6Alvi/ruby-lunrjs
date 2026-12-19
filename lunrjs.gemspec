# frozen_string_literal: true

require_relative "lib/lunrjs/version"

Gem::Specification.new do |spec|
  spec.name = "lunrjs"
  spec.version = Lunrjs::VERSION
  spec.authors = ["Abdul Moueed Alvi"]
  spec.summary = "Build and search lunr.js indexes in pure Ruby, no Node.js needed."
  spec.description = "A Ruby port of lunr.js #{Lunrjs::LUNR_VERSION}: full-text search with stemming, stop words, " \
                     "field and document boosts, wildcards, fuzzy terms and required/prohibited terms. The index " \
                     "JSON is the same as lunr.js writes, so a site can build its search index in Ruby (Jekyll, " \
                     "Middleman, Rails) and load it in the browser with lunr.Index.load, without Node.js or ExecJS."
  spec.homepage = "https://github.com/Abdulmoueed6Alvi/ruby-lunrjs"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.0"

  spec.metadata = {
    "homepage_uri" => spec.homepage,
    "source_code_uri" => spec.homepage,
    "changelog_uri" => "#{spec.homepage}/blob/main/CHANGELOG.md",
    "bug_tracker_uri" => "#{spec.homepage}/issues",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir["lib/**/*.rb"] + %w[README.md LICENSE CHANGELOG.md]
  spec.require_paths = ["lib"]
end
