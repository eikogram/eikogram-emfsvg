# frozen_string_literal: true

require "spec_helper"
require "support/parity_corpus"

# Explicit live audit: EMFSVG_LIVE_REFERENCE=1 bundle exec rspec spec/fidelity_regression_spec.rb
RSpec.describe "EMF→SVG fidelity vs libemf2svg (regression floor)", :live_reference do
  it "matches the pinned corpus semantically against the configured C reference" do
    Eikogram::Emfsvg::Compat.validate_reference!
    fixtures = Eikogram::Emfsvg::SpecSupport::ParityCorpus.new.source_paths
    expect(fixtures).not_to be_empty

    fixtures.each do |emf_path|
      svg = Eikogram::Emfsvg::Compat.generate_emfsvg(emf_path)
      emfsvg_svg = Eikogram::Emfsvg::SpecSupport::ParityComparison.c_reference_bytes(svg)
      ref_svg = Eikogram::Emfsvg::Compat.generate_reference(emf_path)
      comparison = Eikogram::Emfsvg::SvgMatcher.compare(emfsvg_svg, ref_svg, tolerance: 1.0)

      expect(comparison.equal).to be(true), "#{File.basename(emf_path)}: #{comparison.reason || 'semantic mismatch'}"
    end
  end
end
