# frozen_string_literal: true

require "spec_helper"
require "support/parity_corpus"

RSpec.describe "Canonical SVG bytes" do
  directory = Eikogram::Emfsvg::SpecSupport::FixturePath.fixture("canonical")
  corpus = Eikogram::Emfsvg::SpecSupport::ParityCorpus.new
  sample = corpus.manifest.fetch("fixed_sample")

  it "covers the fixed parity sample including image1" do
    expect(sample).to include("image1")
    expect(Dir.children(directory).sort).to eq(sample.map { |name| "#{name}.svg" }.sort)
  end

  sample.each do |name|
    it "matches the canonical bytes for #{name}.emf" do
      expected = File.binread(File.join(directory, "#{name}.svg"))
      original = Eikogram::Emfsvg::SpecSupport::FixturePath.read_fixture("emfsvg_golden", "#{name}.svg")
      expect(Eikogram::Emfsvg::Canonical.call(original).b).to eq(expected)
    end
  end

  it "keeps the default renderer bytes and canonicalizes only on request" do
    expect(Eikogram::Emfsvg::Options.new.canonical).to be(false)
    metafile = Eikogram::Emf.parse(Eikogram::Emfsvg::SpecSupport::FixturePath.read_fixture("image1.emf"))
    original = Eikogram::Emfsvg::SpecSupport::FixturePath.read_fixture("emfsvg_golden", "image1.svg")
    expect(Eikogram::Emfsvg.to_svg(metafile).b).to eq(original)
    expect(Eikogram::Emfsvg.to_svg(metafile, canonical: false).b).to eq(original)
    expect(Eikogram::Emfsvg.to_svg(metafile, canonical: true).b).to eq(File.binread(File.join(directory, "image1.svg")))
  end
end
