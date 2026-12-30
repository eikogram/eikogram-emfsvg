# frozen_string_literal: true

require "spec_helper"
require "support/parity_corpus"

RSpec.describe "Canonical SVG bytes" do
  fixtures = Eikogram::Emfsvg::SpecSupport::FixturePath
  directory = fixtures.fixture("canonical")
  corpus = Eikogram::Emfsvg::SpecSupport::ParityCorpus.new
  sample = corpus.manifest.fetch("fixed_sample")
  # Cases committed in addition to the parity sample.
  extra_cases = %w[test-065 test-067 test-167]
  let(:bytes) { fixtures.read_fixture("image1.emf") }

  it "covers the fixed parity sample including image1" do
    expect(sample).to include("image1")
    expect(Dir.children(directory).sort).to eq((sample + extra_cases).map { |name| "#{name}.svg" }.sort)
  end

  sample.each do |name|
    it "matches the canonical bytes for #{name}.emf" do
      expected = File.binread(File.join(directory, "#{name}.svg"))
      original = fixtures.read_fixture("emfsvg_golden", "#{name}.svg")
      expect(Eikogram::Emfsvg::Canonical.call(original).b).to eq(expected)
    end
  end

  extra_cases.each do |name|
    it "canonicalizes the committed renderer output for #{name}.svg" do
      svg = fixtures.read_fixture("emfsvg_golden", "#{name}.svg")
      expect(Eikogram::Emfsvg::Canonical.call(svg).b).to eq(fixtures.read_fixture("canonical", "#{name}.svg"))
    end
  end

  it "keeps the default renderer bytes and canonicalizes only on request" do
    expect(Eikogram::Emfsvg::Options.new.canonical).to be(false)
    metafile = Eikogram::Emf.parse(bytes)
    original = fixtures.read_fixture("emfsvg_golden", "image1.svg")
    expect(Eikogram::Emfsvg.to_svg(metafile).b).to eq(original)
    expect(Eikogram::Emfsvg.to_svg(metafile, canonical: false).b).to eq(original)
    expect(Eikogram::Emfsvg.to_svg(metafile, canonical: true).b).to eq(File.binread(File.join(directory, "image1.svg")))
  end

  it "renders image1.emf to the canonical oracle on both runs" do
    expected = fixtures.read_fixture("canonical", "image1.svg")
    first = Eikogram::Emfsvg.from_bytes(bytes, canonical: true)
    second = Eikogram::Emfsvg.from_bytes(bytes, canonical: true)
    expect(first.b).to eq(expected)
    expect(second.b).to eq(first.b)
  end

  it "keeps the default renderer bytes when canonicalization is omitted or disabled" do
    golden = fixtures.read_fixture("golden", "image1.svg")
    expect(Eikogram::Emfsvg.from_bytes(bytes).b).to eq(golden)
    expect(Eikogram::Emfsvg.from_bytes(bytes, canonical: false).b).to eq(golden)
  end
end
