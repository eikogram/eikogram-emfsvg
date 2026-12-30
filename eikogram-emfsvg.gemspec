# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("lib", __dir__))
require "eikogram/emfsvg/version"

Gem::Specification.new do |spec|
  spec.name = "eikogram-emfsvg"
  spec.version = Eikogram::Emfsvg::VERSION
  spec.authors = ["Ribose Inc."]
  spec.email = ["open.source@ribose.com"]

  spec.summary = "EMF <-> SVG transformer (Ruby)."
  spec.description = "Convert Microsoft Enhanced Metafile (EMF) to SVG and back. " \
                     "Consumes the `emf` gem's domain model. Replaces the FFI " \
                     "wrapper around libemf2svg with a pure-Ruby transformer."
  spec.homepage = "https://github.com/eikogram/eikogram-emfsvg"
  spec.license = "BSD-3-Clause"
  spec.required_ruby_version = ">= 3.1.0"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.adoc"
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files = Dir.glob("lib/**/*.rb") + Dir.glob("lib/**/*.txt") + %w[README.adoc LICENSE.txt]
  spec.files += %w[data/ledger/emf_to_svg.yml data/ledger/svg_to_emf.yml]
  spec.bindir = "exe"
  spec.executables = %w[eikogram-emfsvg]
  spec.require_paths = %w[lib]

  spec.add_dependency "base64"
  spec.add_dependency "bigdecimal"
  spec.add_dependency "eikogram-emf", "~> 0.2", ">= 0.2.0"
  spec.add_dependency "fontisan"
  spec.add_dependency "leptris", "~> 1.10.1"
  spec.add_dependency "libpng", "~> 1.6"
end
