# frozen_string_literal: true

require "spec_helper"
require_relative "../../scripts/support/ledger_report"

RSpec.describe Eikogram::Emfsvg::LedgerReport do
  let(:emf) { File.expand_path("../fixtures/image1.emf", __dir__) }
  let(:svg) { File.expand_path("../fixtures/emfsvg_golden/test-000.svg", __dir__) }
  let(:json) { described_class.render_files([emf], [svg]) }
  let(:report) { JSON.parse(json) }

  it "keeps report paths shareable across Ractors" do
    paths = [described_class::REPORT_PATH, described_class::LEDGER_DIR, described_class::GOLDEN_DIR]
    expect(paths).to all(satisfy { |path| Ractor.shareable?(path) })
  end

  it "counts occurrences by ledger status, including handled records that are dropped" do
    expect(report.keys).to eq(%w[emf_to_svg svg_to_emf])
    forward = report.fetch("emf_to_svg")
    expect(forward.keys).to eq(%w[fixtures records totals])
    expect(forward.fetch("fixtures")).to eq(1)
    expect(forward.fetch("records")).to include(
      "SaveDc" => { "count" => 12, "status" => "lossless" },
      "Comment" => { "count" => 214, "status" => "approximated" },
      "Eof" => { "count" => 1, "status" => "dropped" }
    )
    expect(forward.fetch("totals")).to eq("approximated" => 1717, "dropped" => 208, "lossless" => 1613)
  end

  it "counts nested SVG classes and includes zero totals for unseen statuses" do
    expect(report.fetch("svg_to_emf")).to eq(
      "elements" => {
        "Group" => { "count" => 127, "status" => "approximated" },
        "Image" => { "count" => 2, "status" => "approximated" },
        "Path" => { "count" => 6, "status" => "approximated" },
        "Text" => { "count" => 14, "status" => "approximated" }
      },
      "fixtures" => 1,
      "totals" => { "approximated" => 149, "dropped" => 0, "lossless" => 0 }
    )
  end

  it "renders identical sorted JSON bytes on consecutive runs" do
    expect(described_class.render_files([emf], [svg])).to eq(json)
    names = report.dig("emf_to_svg", "records").keys
    expect(names).to eq(names.sort)
    expect(json).to end_with("}\n")
  end

  it "fails on an observed record missing from the ledger" do
    expect do
      described_class.summarize({ "NewRecord" => 1 }, "emf_to_svg", "records", 1)
    end.to raise_error(KeyError, /NewRecord in emf_to_svg.yml/)
  end
end
