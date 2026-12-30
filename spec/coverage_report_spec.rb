# frozen_string_literal: true

require "json"
require "tmpdir"
load File.expand_path("../scripts/coverage_report.rb", __dir__)

RSpec.describe Eikogram::Emfsvg::CoverageReport do
  let(:image1) { File.expand_path("fixtures/image1.emf", __dir__) }

  def report_json(paths)
    described_class.to_json(described_class.build(paths))
  end

  it "produces the same bytes on two runs" do
    expect(report_json([image1])).to eq(report_json([image1]))
  end

  it "has the expected top-level keys" do
    report = JSON.parse(report_json([image1]))

    expect(report.keys).to eq(%w[fixture_count record_elements records totals unexercised_handlers])
    expect(report["fixture_count"]).to eq(1)
  end

  it "sorts hash keys at every level of the JSON" do
    report = JSON.parse(report_json([image1]))
    unsorted = []
    walk = lambda do |value, path|
      next unless value.is_a?(Hash)

      unsorted << path unless value.keys == value.keys.sort
      value.each { |key, inner| walk.call(inner, "#{path}/#{key}") }
    end
    walk.call(report, "")

    expect(unsorted).to be_empty
    expect(report["totals"].keys).to eq(%w[handled seen unhandled])
    expect(report["records"].values.map(&:keys).uniq).to eq([%w[handled seen unhandled]])
  end

  it "sorts record names and counts handled and unhandled records" do
    report = JSON.parse(report_json([image1]))

    expect(report["records"].keys).to eq(report["records"].keys.sort)
    expect(report["records"].values).to all(include("seen", "handled", "unhandled"))
    expect(report["totals"]["seen"]).to eq(report["totals"]["handled"] + report["totals"]["unhandled"])
    expect(report["totals"]["seen"]).to be_positive
  end

  it "maps records to SVG elements and lists handlers never exercised" do
    report = JSON.parse(report_json([image1]))

    expect(report["record_elements"].keys).to eq(report["records"].keys)
    expect(report["record_elements"].values.flat_map(&:keys)).not_to be_empty
    expect(report["unexercised_handlers"]).to eq(report["unexercised_handlers"].sort)
    exercised = report["records"].select { |_name, entry| entry["handled"].positive? }.keys
    expect(report["unexercised_handlers"] & exercised).to be_empty
  end

  it "merges counts across files" do
    one = JSON.parse(report_json([image1]))
    two = JSON.parse(report_json([image1, image1]))

    expect(two["fixture_count"]).to eq(2)
    expect(two["totals"]["seen"]).to eq(one["totals"]["seen"] * 2)
  end

  it "keeps its constants Ractor-shareable" do
    constants = described_class.constants.map { |name| described_class.const_get(name) }

    expect(constants).to all(satisfy { |value| Ractor.shareable?(value) })
  end

  describe ".corpus_paths" do
    it "falls back to image1.emf without EMF_FIXTURE_ROOT" do
      expect(described_class.corpus_paths({})).to eq([image1])
    end
  end

  describe ".write" do
    it "creates parent directories and writes the JSON" do
      Dir.mktmpdir do |dir|
        path = File.join(dir, "nested", "report.json")
        described_class.write(path, paths: [image1])

        expect(File.read(path)).to eq(report_json([image1]))
      end
    end
  end
end
