# frozen_string_literal: true

require "spec_helper"
require "English"
require "rexml/document"
require "set"
require "timeout"

RSpec.describe "Structurally malformed EMF records" do
  seed = Integer(ENV.fetch("EMFSVG_FUZZ_SEED", "39"))
  iterations = Integer(ENV.fetch("EMFSVG_MALFORMED_ITERATIONS", "300"))
  raise ArgumentError, "EMFSVG_MALFORMED_ITERATIONS must be at least 300" unless iterations >= 300

  let(:inputs) { Eikogram::Emfsvg::SpecSupport::MalformedRecords.new(seed) }

  before do
    # Damaged streams make the parser skip records; each skip is reported on
    # stderr. The outcome, not the warning, is under test here.
    allow(Kernel).to receive(:warn)
  end

  # Either SVG that REXML parses, or a typed error. Anything else
  # (NoMethodError, TypeError, a hang) propagates and fails the example.
  def bounded_outcome(label, timeout: 5)
    Timeout.timeout(timeout) do
      svg = begin
        yield
      rescue Eikogram::Emfsvg::Error, Eikogram::Emf::Error => e
        next e
      end
      expect(svg).to be_a(String), label
      document = REXML::Document.new(svg.dup.force_encoding(Encoding::UTF_8))
      expect(document.root&.name).to eq("svg"), label
      expect(document.root.namespace).to eq("http://www.w3.org/2000/svg"), label
      document
    end
  ensure
    warn label if $ERROR_INFO
  end

  def svg_for(records)
    bytes = inputs.stream(records)
    document = bounded_outcome("records") { Eikogram::Emfsvg.from_bytes(bytes) }
    expect(document).to be_a(REXML::Document)
    document
  end

  it "renders the uncorrupted record stream as SVG" do
    document = bounded_outcome("base stream") { Eikogram::Emfsvg.from_bytes(inputs.base_bytes) }
    expect(document).to be_a(REXML::Document)
    expect(REXML::XPath.match(document, "//path").size).to be > 5
  end

  it "replays the same corruptions for the same seed and covers every kind" do
    replay = Eikogram::Emfsvg::SpecSupport::MalformedRecords.new(seed)
    kinds = Array.new(10) do |index|
      corruption = inputs.next_case
      expect(corruption).to eq(replay.next_case), "seed=#{seed} case=#{index}"
      expect(corruption.fetch(:bytes)).not_to eq(inputs.base_bytes)
      corruption.fetch(:kind)
    end
    expect(kinds.first(5)).to match_array(Eikogram::Emfsvg::SpecSupport::MalformedRecords::KINDS)
    expect(kinds.last(5)).to match_array(Eikogram::Emfsvg::SpecSupport::MalformedRecords::KINDS)
  end

  it "returns SVG or a typed error for #{iterations} distinct seeded malformed streams" do
    # Boundary values can repeat. Bound the retries so a broken generator fails promptly.
    seen = Set.new
    (iterations * 2).times do |index|
      corruption = inputs.next_case
      bytes = corruption.fetch(:bytes)
      next unless seen.add?(bytes)

      label = "seed=#{seed} case=#{index} #{corruption.except(:bytes)}"
      expect(bytes).not_to eq(inputs.base_bytes), label
      bounded_outcome(label) { Eikogram::Emfsvg.from_bytes(bytes) }
      break if seen.size == iterations
    end
    expect(seen.size).to eq(iterations), "seed=#{seed}"
  end

  it "skips a PolyPolygon16 sub-polygon whose count is zero" do
    records = inputs.records.map do |record|
      record.name == :polypolygon16 ? record.with_field(36, 0) : record # a_poly_counts = [3, 0]
    end
    document = svg_for(records)
    expect(REXML::XPath.match(document, "//path/@d").map(&:value))
      .to include("M 10.0000,10.0000 L 30.0000,40.0000 L 50.0000,10.0000 Z ")
  end

  # cbBmiSrc is also the pixel offset into the DIB. Near 2**31 it overflows
  # String#getbyte's 32-bit long on Windows, so the image must be skipped.
  it "skips a StretchDIBits image whose BMI runs past the record" do
    base = bounded_outcome("base stream") { Eikogram::Emfsvg.from_bytes(inputs.base_bytes) }
    records = inputs.records.map do |record|
      record.name == :stretch_dibits ? record.with_field(52, 0x7FFF_FFFF) : record # cb_bmi_src
    end
    document = svg_for(records)
    expect(REXML::XPath.match(document, "//image").size).to eq(REXML::XPath.match(base, "//image").size - 1)
  end

  it "closes a path the stream ends inside" do
    cut = inputs.records.index { |record| record.name == :end_path }
    document = svg_for(inputs.records.first(cut) + [inputs.records.last])
    expect(REXML::XPath.match(document, "//path/@d").last.value).to start_with("M 20.0000,20.0000 ")
  end

  it "closes a path whose EndPath was lost before the next element" do
    lost = %i[end_path stroke_path]
    records = inputs.records.reject { |record| lost.include?(record.name) }
    document = svg_for(records)
    path = REXML::XPath.match(document, "//path").find { |node| node.attributes["d"].start_with?("M 20.0000,20.0000") }
    expect(path).not_to be_nil
    expect(path.next_element.name).to eq("rect")
    expect(REXML::XPath.match(document, "//ellipse").size).to eq(1)
  end

  context "with the pinned corpus's emf-corrupted directory" do
    corpus = Eikogram::Emfsvg::SpecSupport::ParityCorpus.new

    it "returns SVG or a typed error for every corrupted corpus file" do
      corpus.verify!
      expect(corpus.corrupted.length).to eq(21)
      corpus.corrupted.each do |entry|
        path = corpus.source_path(entry)
        bounded_outcome("corrupted=#{entry.fetch('name')}", timeout: 30) { Eikogram::Emfsvg.from_file(path) }
      end
    end
  end
end
