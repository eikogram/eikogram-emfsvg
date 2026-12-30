# frozen_string_literal: true

require "spec_helper"

RSpec.describe "canonical SVG bytes" do
  fixtures = Eikogram::Emfsvg::SpecSupport::FixturePath
  let(:bytes) { fixtures.read_fixture("image1.emf") }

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

  %w[test-065.svg test-067.svg test-167.svg].each do |name|
    it "canonicalizes the committed renderer output for #{name}" do
      svg = fixtures.read_fixture("emfsvg_golden", name)
      expect(Eikogram::Emfsvg::Canonical.call(svg).b).to eq(fixtures.read_fixture("canonical", name))
    end
  end
end
