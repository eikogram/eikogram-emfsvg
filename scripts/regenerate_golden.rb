# frozen_string_literal: true

# Generate and verify both complete baselines in staging before promotion.
# Usage: bundle exec ruby scripts/regenerate_golden.rb (--check | --write)
# Requires EMF_FIXTURE_ROOT, EMF2SVG_REF_PATH and EMF2SVG_REF_LIB_DIR.
# See spec/fixtures/README.adoc for reference and corpus setup.

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
$LOAD_PATH.unshift(File.expand_path("../spec", __dir__))
require "eikogram/emfsvg"
require "support/emfsvg_compat"
require "support/parity_corpus"
require "support/golden_regeneration"

begin
  unless [["--write"], ["--check"]].include?(ARGV)
    raise ArgumentError, "Usage: ruby scripts/regenerate_golden.rb (--check | --write)"
  end

  Eikogram::Emfsvg::Compat.validate_reference!
  regeneration = Eikogram::Emfsvg::SpecSupport::GoldenRegeneration.new(
    corpus: Eikogram::Emfsvg::SpecSupport::ParityCorpus.new,
    project_root: Eikogram::Emfsvg::SpecSupport::ParityCorpus::PROJECT_ROOT,
    manifest_path: Eikogram::Emfsvg::SpecSupport::ParityCorpus::MANIFEST_PATH,
    reference: Eikogram::Emfsvg::Compat.method(:generate_reference),
    svg_to_emf: Eikogram::Emfsvg.method(:from_svg), renderer: Eikogram::Emfsvg.method(:from_bytes)
  )
  exit(regeneration.run(check: ARGV.include?("--check")) ? 0 : 1)
rescue Eikogram::Emfsvg::Compat::SetupError, Eikogram::Emfsvg::SpecSupport::ParityCorpus::SetupError,
       Eikogram::Emfsvg::SpecSupport::GoldenRegeneration::Error, ArgumentError, SystemCallError => e
  warn "Golden regeneration failed: #{e.message}"
  exit 1
end
