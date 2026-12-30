# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Pinned external parity inventory" do
  subject(:corpus) { Eikogram::Emfsvg::SpecSupport::ParityCorpus.for_specs }

  it "verifies every source and committed artifact at the pinned corpus revision" do
    expect(corpus.verify!).to equal(corpus)
    expect(corpus.fixtures.size).to eq(208)
    expect(corpus.corrupted.size).to eq(21)
    expect(corpus.extension_fixtures.size).to eq(10)
    expect(corpus.manifest.dig("extension", "baseline")).to eq("emfsvg")
    expect(corpus.manifest.dig("provenance", "corpus", "extension_directory")).to eq("spec/fixtures/emf-color-text")
  end

  it "retains the exact 208/209/426 comparison composition" do
    expect(corpus.manifest.fetch("groups")).to eq(
      "golden" => 208, "round_trip" => 209, "compatibility" => 426, "extension" => 10,
      "compatibility_composition" => {
        "ruby_to_c_golden" => 208, "c_artifact_integrity" => 208, "fixed_sample" => 9, "aggregate_inventory" => 1
      }
    )
  end

  it "documents the pinned corpus, extension artifacts and local checkout in the compatibility matrix" do
    matrix = File.read(File.expand_path("../docs/compatibility_matrix.adoc", __dir__))
    setup = matrix.partition("== Reproduce the checks").last.partition("\n== ").first.gsub(/\s+/, " ")
    pin = corpus.manifest.dig("provenance", "corpus")
    svg_count = (2 * corpus.fixtures.size) + corpus.extension_fixtures.size

    aggregate_failures do
      expect(setup).to include(pin.fetch("revision"))
      expect(setup).to include("#{svg_count} SVG artifacts", pin.fetch("extension_directory"))
      expect(setup).to include("tmp/repos/eikogram/eikogram-emf-ruby", "parity_manifest_spec.rb",
                               "extension_golden_spec.rb")
    end
  end
end
