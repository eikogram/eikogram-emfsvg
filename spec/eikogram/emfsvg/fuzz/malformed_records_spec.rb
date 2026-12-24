# frozen_string_literal: true

require "spec_helper"
require "English"
require "rexml/document"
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
      svg = yield
      expect(svg).to be_a(String), label
      document = REXML::Document.new(svg.dup.force_encoding(Encoding::UTF_8))
      expect(document.root&.name).to eq("svg"), label
      document
    rescue Eikogram::Emfsvg::Error, Eikogram::Emf::Error => e
      e
    end
  end

  def svg_for(records)
    bounded_outcome("records") { Eikogram::Emfsvg.from_bytes(inputs.stream(records)) }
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

  it "returns SVG or a typed error for #{iterations} seeded malformed streams" do
    iterations.times do |index|
      corruption = inputs.next_case
      bytes = corruption.fetch(:bytes)
      label = "seed=#{seed} case=#{index} " + corruption.except(:bytes).map { |key, value| "#{key}=#{value}" }.join(" ")
      bounded_outcome(label) { Eikogram::Emfsvg.from_bytes(bytes) }
    ensure
      warn "#{label} bytes_hex=#{bytes.unpack1('H*')}" if $ERROR_INFO && bytes
    end
  end

  it "skips a PolyPolygon16 sub-polygon whose count is zero" do
    zero = [0].pack("V")
    records = inputs.records.map do |record|
      next record unless record.name == :polypolygon16

      bytes = record.bytes.dup
      bytes[36, 4] = zero # a_poly_counts = [3, 0]
      Eikogram::Emfsvg::SpecSupport::MalformedRecords::Record.new(**record.to_h, bytes: bytes)
    end
    document = svg_for(records)
    expect(REXML::XPath.match(document, "//path/@d").map(&:value)).to include(match(/\AM [^M]*Z \z/))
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
