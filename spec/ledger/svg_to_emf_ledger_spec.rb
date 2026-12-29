# frozen_string_literal: true

require "spec_helper"
require "yaml"

RSpec.describe "SVG to EMF lossiness ledger" do
  let(:path) { File.expand_path("../../data/ledger/svg_to_emf.yml", __dir__) }
  let(:ledger) { YAML.safe_load_file(path) }
  let(:elements) { Eikogram::Emfsvg::Svg::Elements }

  it "covers every default handler registration" do
    registered = Eikogram::Emfsvg::Translation::EmfRenderer::DEFAULT_HANDLERS.keys
    expect(registered).not_to be_empty
    expect(ledger.keys).to include(*registered.map { |klass| klass.name.delete_prefix("#{elements}::") })
  end

  it "lists each element class and each attribute read by Stylable exactly once" do
    classes = elements.constants(false).select { |name| elements.const_get(name, false).is_a?(Class) }
    attributes = Hash.new { |node, key| node[key] = nil }
    elements::Stylable.parse_style(attributes)
    keys = Psych.parse_file(path).root.children.each_slice(2).map { |key, _entry| key.value }

    expect(keys).to match_array(classes.map(&:to_s) + attributes.keys)
  end

  { "rx" => [5, 0], "ry" => [0, 5] }.each do |radius, dimensions|
    it "documents the corner approximation when only #{radius} is supplied" do
      svg = <<~SVG
        <svg xmlns="http://www.w3.org/2000/svg" width="100" height="50">
          <rect width="80" height="40" #{radius}="5"/>
        </svg>
      SVG
      records = Eikogram::Emf.parse(Eikogram::Emfsvg.from_svg(svg)).records.map(&:wire)
      corner = records.grep(Eikogram::Emf::Emr::Binary::Records::RoundRect).first.szl_corner

      expect([corner.cx.to_i, corner.cy.to_i]).to eq(dimensions)
      expect(ledger.fetch("Rect")).to include("status" => "approximated", "note" => include("rx", "ry", "zero"))
    end
  end

  it "records valid EMF targets, a status and a reason for every entry" do
    records = Eikogram::Emf::Emr::Binary::Records.constants(false).map(&:to_s)
    aggregate_failures do
      ledger.each do |name, entry|
        expect(entry).to match(
          "target" => match(/\S/),
          "status" => match(/\A(?:lossless|approximated|dropped)\z/),
          "note" => match(/\S/)
        ), "Invalid ledger entry for #{name}: #{entry.inspect}"
        targets = entry.fetch("target").split(", ")
        allowed = entry["status"] == "dropped" ? ["none"] : records
        expect(targets - allowed).to be_empty, "Unknown EMF target for #{name}: #{targets - allowed}"
      end
    end
  end
end
