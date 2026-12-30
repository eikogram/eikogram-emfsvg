# frozen_string_literal: true

require "spec_helper"

RSpec.describe Eikogram::Emfsvg::Coverage, "record-to-element counts" do
  let(:records) { Eikogram::Emf::Emr::Binary::Records }
  let(:header) do
    bytes = Eikogram::Emfsvg::SpecSupport::FixturePath.read_fixture("image1.emf")
    Eikogram::Emf.parse(bytes).header
  end

  def metafile(*classes)
    adapters = classes.map { |klass| Eikogram::Emf::Model::Emr::Records::WireAdapter.build(klass) }
    Eikogram::Emf::Model::Metafile.new(format: :emf, header: header, records: adapters)
  end

  it "attributes nested and split opening tags to their records, excluding document wrappers" do
    file = metafile(records::IntersectClipRect, records::Rectangle, records::Ellipse,
                    records::Rectangle, records::SetPixelV, records::FlattenPath)

    report = described_class.call([file], elements: true)

    expect(report.fetch("elements")).to eq(
      records::IntersectClipRect.name => { "clipPath" => 1, "defs" => 1, "path" => 1 },
      records::Rectangle.name => { "rect" => 2 },
      records::Ellipse.name => { "ellipse" => 1 },
      records::SetPixelV.name => {},
      records::FlattenPath.name => {}
    )
    expect(report.except("elements")).to eq(described_class.call([file]))
  end

  it "counts a path when it opens, even when other records append path data" do
    file = metafile(records::BeginPath, records::LineTo, records::EndPath, records::LineTo)
    recorder = described_class::Recorder.new

    svg = Eikogram::Emfsvg::Renderer.call(file, Eikogram::Emfsvg::Options.new, recorder: recorder)

    expect(svg).to eq(Eikogram::Emfsvg.to_svg(file))
    expect(recorder[records::BeginPath].elements).to eq("path" => 1)
    expect(recorder[records::EndPath].elements).to be_empty
    expect(recorder[records::LineTo].elements).to eq("path" => 1)
  end

  it "aggregates across files in deterministic order" do
    files = [metafile(records::Rectangle), metafile(records::Ellipse, records::Rectangle)]
    report = described_class.call(files, elements: true)

    expect(report.fetch("elements")).to eq(records::Ellipse.name => { "ellipse" => 1 },
                                           records::Rectangle.name => { "rect" => 2 })
    reversed = described_class.call(files.reverse, elements: true)
    expect(described_class.render(report)).to eq(described_class.render(reversed))
  end

  it "uses the ordinary visitor without a recorder" do
    expect(Eikogram::Emfsvg::Visitors::EmrVisitor::Recording).not_to receive(:new)
    expect(described_class::Recorder).not_to receive(:new)

    Eikogram::Emfsvg.to_svg(metafile(records::Rectangle))
  end
end
