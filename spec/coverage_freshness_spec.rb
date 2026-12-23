# frozen_string_literal: true

require "spec_helper"

# The committed record counters must match the pinned parity corpus. They
# drift when a handler is added or removed, or when the corpus pin moves.
RSpec.describe "docs/coverage/emf_records.json" do
  let(:committed_path) { File.expand_path("../#{Eikogram::Emfsvg::Coverage::REPORT_PATH}", __dir__) }

  before do
    skip "EMF_FIXTURE_ROOT is unset; set it to the pinned corpus checkout to check the record counters" unless
      ENV["EMF_FIXTURE_ROOT"]
  end

  it "matches the report regenerated from the pinned corpus" do
    paths = Eikogram::Emfsvg::SpecSupport::ParityCorpus.new.source_paths
    regenerated = Eikogram::Emfsvg::Coverage.render_files(paths)

    expect(File.read(committed_path)).to eq(regenerated),
                                         "#{Eikogram::Emfsvg::Coverage::REPORT_PATH} is stale: run rake coverage:report"
  end
end
