# frozen_string_literal: true

require "spec_helper"
require "support/parity_corpus"
require_relative "../scripts/support/font_qualification"

# Byte determinism of the canonical serialization described in
# docs/canonical_svg.adoc. Two conversions of the same input must produce the
# same bytes, and the bytes must carry no time, host or path data.
RSpec.describe "canonical serialization" do
  # Shapes a generator could leak: ISO-8601 stamps, clock times, RFC 2822 dates.
  time_patterns = {
    "ISO-8601 date and time" => /\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}/,
    "clock time" => /\b\d{1,2}:\d{2}:\d{2}\b/,
    "RFC 2822 date" => /(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun), +\d{1,2} +(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)/
  }.freeze
  path_patterns = {
    "POSIX home or temp path" => %r{/(?:Users|home|tmp|var|private)/},
    "Windows drive path" => /\b[A-Za-z]:\\/,
    "file URL" => %r{file:///?}
  }.freeze

  describe "EMF to SVG over the parity corpus" do
    corpus_ready = ENV.key?("EMF_FIXTURE_ROOT")
    emf_paths = corpus_ready ? Eikogram::Emfsvg::SpecSupport::ParityCorpus.new.source_paths : []
    # Determinism does not depend on which fonts are installed, so the
    # qualified font set is used when CI provides it and is optional otherwise.
    font_provider = ENV.key?("EMFSVG_FONT_CONTRACT") ? FontQualification.for_corpus.font_provider : nil

    # The corpus is external test data. CI (.github/workflows/rake.yml)
    # provisions it, so a missing corpus fails there; a local run without it
    # skips, as the other corpus specs do.
    it "needs EMF_FIXTURE_ROOT to cover the corpus" do
      unless corpus_ready || ENV.key?("CI")
        skip "corpus not configured (EMF_FIXTURE_ROOT unset; see spec/fixtures/README.adoc)"
      end

      expect(corpus_ready).to be(true), "set EMF_FIXTURE_ROOT (see spec/fixtures/README.adoc)"
      expect(emf_paths).not_to be_empty
    end

    emf_paths.each do |emf|
      name = File.basename(emf, ".emf")

      context name do
        let(:first) { Eikogram::Emfsvg.from_file(emf, font_provider: font_provider) }

        it "converts to identical bytes twice" do
          second = Eikogram::Emfsvg.from_file(emf, font_provider: font_provider)
          expect(second.b == first.b).to be(true)
        end

        time_patterns.each do |label, pattern|
          it "carries no #{label}" do
            expect(first.scrub).not_to match(pattern)
          end
        end

        path_patterns.each do |label, pattern|
          it "carries no #{label}" do
            expect(first.scrub).not_to match(pattern)
          end
        end
      end
    end
  end

  describe "SVG to EMF over the emfsvg_golden SVGs" do
    svg_paths = Dir.glob(File.expand_path("fixtures/emfsvg_golden/*.svg", __dir__))

    it "finds the committed SVG fixtures" do
      expect(svg_paths).not_to be_empty
    end

    svg_paths.each do |svg|
      it "serializes #{File.basename(svg)} to identical EMF bytes twice" do
        source = File.binread(svg)
        first = Eikogram::Emfsvg.from_svg(source)
        second = Eikogram::Emfsvg.from_svg(source)
        expect(second.b == first.b).to be(true)
      end
    end
  end
end
