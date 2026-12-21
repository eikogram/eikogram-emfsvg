# frozen_string_literal: true

require "spec_helper"
require_relative "../scripts/support/font_qualification"

RSpec.describe "Compatibility tooling font providers" do
  let(:corpus) { Eikogram::Emfsvg::SpecSupport::ParityCorpus.new }
  let(:paths) do
    names = %w[test-183.emf test-185.emf]
    corpus.source_paths.select { |path| names.include?(File.basename(path)) }
  end

  def golden(path)
    File.read(File.join(__dir__, "fixtures/golden", "#{File.basename(path, '.emf')}.svg"))
  end

  it "renders both glyph-index fixtures byte-for-byte through the shared helper without warnings" do
    expect(paths.size).to eq(2)
    paths.each do |path|
      actual = nil
      expect { actual = Eikogram::Emfsvg::Compat.generate_emfsvg(path) }.not_to output.to_stderr
      expect(Eikogram::Emfsvg::SpecSupport::ParityComparison.c_reference_bytes(actual)).to eq(golden(path))
    end
  end

  it "preserves an explicitly supplied provider and other rendering options" do
    provider = ->(_family) {}
    expect(FontQualification).not_to receive(:for_corpus)
    expect(Eikogram::Emfsvg).to receive(:from_file).with("input.emf", font_provider: provider,
                                                                      width: 42).and_return("svg")

    expect(Eikogram::Emfsvg::Compat.generate_emfsvg("input.emf", font_provider: provider, width: 42)).to eq("svg")
  end

  it "preserves an explicitly disabled provider" do
    expect(FontQualification).not_to receive(:for_corpus)
    expect(Eikogram::Emfsvg).to receive(:from_file).with("input.emf", font_provider: nil).and_return("svg")

    expect(Eikogram::Emfsvg::Compat.generate_emfsvg("input.emf", font_provider: nil)).to eq("svg")
  end

  %w[run_compat_check.rb run_emf_svg_compare.rb].each do |script|
    it "keeps glyph text in #{script}'s Ruby output" do
      selected = paths
      allow(Eikogram::Emfsvg::SpecSupport::ParityCorpus).to receive(:new).and_return(double(source_paths: selected))
      allow(Eikogram::Emfsvg::Compat).to receive(:validate_reference!)
      allow(Eikogram::Emfsvg::Compat).to receive(:generate_reference) { |path| golden(path) }
      allow(Eikogram::Emfsvg).to receive(:from_file).and_wrap_original do |method, path, **options|
        method.call(path, **options).tap do |svg|
          expect(Eikogram::Emfsvg::SpecSupport::ParityComparison.c_reference_bytes(svg)).to eq(golden(path))
        end
      end
      stub_const("ARGV", [])

      summary = script == "run_emf_svg_compare.rb" ? /^Byte-equal: +2$/ : /Compatibility matrix \(2 fixtures\)/
      expect do
        expect { load File.expand_path("../scripts/#{script}", __dir__) }.to output(summary).to_stdout
      end.not_to output.to_stderr
    end
  end

  it "passes the qualified provider to diff_fixture's byte renderer" do
    path = paths.first
    expected_svg = golden(path)
    # Feed glyph-index bytes at the SVG-to-EMF boundary, which normally emits Unicode text.
    allow(Eikogram::Emfsvg).to receive(:from_svg).and_return(File.binread(path))
    allow(Eikogram::Emfsvg).to receive(:from_bytes).and_wrap_original do |method, bytes, **options|
      throw :rendered, method.call(bytes, **options)
    end
    stub_const("ARGV", [File.join(__dir__, "fixtures/golden", "#{File.basename(path, '.emf')}.svg")])
    # Stop at the rendered bytes; the optional Nokogiri reporting frontend is outside this contract.
    context = Object.new
    allow(context).to receive(:require).and_call_original
    allow(context).to receive(:require).with("nokogiri")
    script = File.expand_path("../scripts/diff_fixture.rb", __dir__)

    expect do
      actual = catch(:rendered) { context.instance_eval(File.read(script), script) }
      expect(Eikogram::Emfsvg::SpecSupport::ParityComparison.c_reference_bytes(actual)).to eq(expected_svg)
    end.not_to output.to_stderr
  end
end
