# frozen_string_literal: true

require "spec_helper"
require "yaml"
require_relative "../scripts/support/resource_calibration"

# A re-anchor of the released baseline may move its provenance and raw samples,
# but the ceilings it enforces are reviewed values. Raising or lowering them
# must show up here, in a spec diff, rather than only inside the YAML fixture.
RSpec.describe "spec/fixtures/resource_limits/emfsvg-v1.yml" do
  let(:baseline) { YAML.safe_load_file(File.expand_path("fixtures/resource_limits/emfsvg-v1.yml", __dir__)) }

  it "is a valid baseline whose ceilings derive from its samples" do
    expect { Eikogram::Emfsvg::ResourceCalibration::Baseline.validate!(baseline) }.not_to raise_error
  end

  it "keeps the reviewed derived limits" do
    expect(baseline.fetch("derived_limits"))
      .to eq("timeout_seconds" => 7, "rss_cap_mib" => 282, "as_cap_mib" => 1457)
  end

  it "keeps the reviewed outer caps, grace interval and repetitions" do
    expect(baseline.fetch("outer_caps"))
      .to eq("timeout_seconds" => 30.0, "rss_cap_mib" => 512.0, "as_cap_mib" => 2048.0)
    expect(baseline.fetch("grace_seconds")).to eq(0.2)
    expect(baseline.fetch("repetitions")).to eq(3)
  end
end
