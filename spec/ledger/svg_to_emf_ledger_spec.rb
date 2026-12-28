# frozen_string_literal: true

require "spec_helper"

RSpec.describe Eikogram::Emfsvg::Ledger do
  let(:ledger) { described_class.svg_to_emf }
  let(:elements) do
    Eikogram::Emfsvg::Translation::EmfRenderer::DEFAULT_HANDLERS.keys.map do |klass|
      klass.name.delete_prefix("Eikogram::Emfsvg::Svg::Elements::")
    end
  end
  let(:attributes) do
    %w[fill fill-rule stroke stroke-width stroke-dasharray stroke-linecap stroke-linejoin
       stroke-miterlimit opacity fill-opacity stroke-opacity transform clip-path
       font-family font-size font-weight font-style font-stretch font-variant text-anchor]
  end

  it "lists each registered element and presentation attribute exactly once" do
    path = File.expand_path("../../data/ledger/svg_to_emf.yml", __dir__)
    keys = Psych.parse_file(path).root.children.each_slice(2).map { |key, _entry| key.value }

    expect(keys).to match_array(elements + attributes)
  end

  it "gives every source a target, lossiness status and reason" do
    aggregate_failures do
      ledger.each do |name, entry|
        expect(entry).to match(
          "target" => match(/\S/),
          "status" => match(/\A(?:lossless|approximated|dropped)\z/),
          "note" => match(/\S/)
        ), "Invalid ledger entry for #{name}: #{entry.inspect}"
      end
    end
  end

  it "names EMF targets from the reverse ledger for every retained operation" do
    records = described_class.emf_to_svg.keys
    aggregate_failures do
      ledger.each do |name, entry|
        targets = entry.fetch("target").split(", ")
        allowed = entry.fetch("status") == "dropped" ? ["none"] : records
        expect(targets - allowed).to be_empty, "Unexpected targets for #{name}: #{targets.inspect}"
      end
    end
  end
end
