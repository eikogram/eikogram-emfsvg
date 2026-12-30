# frozen_string_literal: true

require "spec_helper"
require_relative "../scripts/support/ledger_report"

RSpec.describe "docs/ledger/report.json" do
  let(:committed_path) { File.expand_path("../#{Eikogram::Emfsvg::LedgerReport::REPORT_PATH}", __dir__) }

  it "matches the pinned EMF counts and golden SVGs" do
    corpus = Eikogram::Emfsvg::SpecSupport::ParityCorpus.new
    regenerated = if corpus.root
                    Eikogram::Emfsvg::LedgerReport.render_files(corpus.source_paths)
                  else
                    path = File.expand_path("../#{Eikogram::Emfsvg::Coverage::REPORT_PATH}", __dir__)
                    Eikogram::Emfsvg::LedgerReport.render(JSON.parse(File.binread(path)), corpus.fixtures.size)
                  end

    expect(File.binread(committed_path)).to eq(regenerated), "docs/ledger/report.json is stale: run rake ledger:report"
  end
end
