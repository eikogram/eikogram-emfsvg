# frozen_string_literal: true

require "spec_helper"
require_relative "../scripts/support/font_qualification"

RSpec.describe "emfsvg colour and text baselines" do
  extend Eikogram::Emfsvg::SpecSupport::FontQualificationFixture

  corpus = Eikogram::Emfsvg::SpecSupport::ParityCorpus.for_specs.verify!
  font_provider = if ENV.key?("EMFSVG_FONT_CONTRACT")
                    FontQualification.for_corpus.font_provider
                  else
                    # The glyph-index fixture uses Arial's Latin letters, starting at glyph 36 for A.
                    letters = ("A".."Z").chain("a".."z")
                    mappings = letters.to_h { |letter| [36 + letter.ord - "A".ord, letter.ord] }
                    { "Arial" => qualification_font_bytes(mappings).first }.method(:fetch)
                  end

  corpus.extension_fixtures.each do |entry|
    it "matches the emfsvg baseline for #{entry.fetch('name')} byte for byte" do
      actual = Eikogram::Emfsvg.from_file(corpus.source_path(entry), font_provider: font_provider)
      expect(actual.b).to eq(File.binread(corpus.artifact_path(entry, "svg")))
    end
  end
end
