# frozen_string_literal: true

require "spec_helper"
require "emfsvg/visitors"

RSpec.describe Emfsvg::Coverage::Recorder do
  let(:records) { Emf::Emr::Binary::Records }
  let(:fixture) { File.expand_path("../../fixtures/image1.emf", __dir__) }

  describe "converting image1.emf with a recorder" do
    let(:recorder) { described_class.new }
    let!(:svg) { Emfsvg.from_file(fixture, recorder: recorder) }

    it "leaves the SVG byte-identical to a conversion without one" do
      expect(svg).to eq(Emfsvg.from_file(fixture))
    end

    it "counts handled records for known classes" do
      text = recorder[records::ExtTextOutW]
      expect(text.seen).to eq(195)
      expect(text.handled).to eq(195)
      expect(text.unhandled).to eq(0)
      expect(recorder[records::Polygon16].handled).to eq(12)
      expect(recorder[records::SetMapMode].handled).to be_positive
    end

    it "counts the header once, as the record that opens <svg> and the translate <g>" do
      header = recorder[Emf::Model::Emr::Header]
      expect(header.to_h).to eq(seen: 1, handled: 1, unhandled: 0, elements: { "svg" => 1, "g" => 1 })
    end

    it "names the SVG elements each record class emitted" do
      expect(recorder[records::ExtTextOutW].elements).to eq("text" => 195)
      expect(recorder[records::Polygon16].elements).to eq("path" => 12)
      expect(recorder[records::ModifyWorldTransform].elements).to eq("g" => 34)
      expect(recorder[records::SetMapMode].elements).to be_empty
    end

    it "gives a plain-data view keyed by short record name" do
      expect(recorder.to_h["ExtTextOutW"])
        .to eq(seen: 195, handled: 195, unhandled: 0, elements: { "text" => 195 })
    end

    it "sees the header plus every record the renderer walks" do
      walked = Emf.parse(File.binread(fixture)).each.count
      expect(recorder.wire_classes.sum { |klass| recorder[klass].seen }).to eq(walked + 1)
    end
  end

  describe "a record with no handler" do
    let(:recorder) { described_class.new }
    let(:builder) { Emfsvg::SvgBuilder.new }
    let(:visitor) do
      Emfsvg::Visitors::EmrVisitor.new(
        builder, Emfsvg::DeviceContext.new, Emfsvg::ObjectTable.new, Emfsvg::TransformStack.new,
        nil, false, Emfsvg::Options.new(recorder: recorder)
      )
    end
    let(:synthetic) { Struct.new(:wire_class).new(records::WidenPath) }

    it "is counted as unhandled and emits no elements" do
      expect(Emfsvg::Visitors::EmrVisitor::HANDLERS).not_to have_key(records::WidenPath)

      2.times { visitor.visit_emr_wire_record(synthetic) }

      expect(recorder[records::WidenPath].to_h)
        .to eq(seen: 2, handled: 0, unhandled: 2, elements: {})
      expect(builder.out).to be_empty
    end
  end

  describe "#record" do
    it "scans only opening tags out of the record's output" do
      recorder = described_class.new
      output = "<g transform=\"x\">\n<path d=\"M 1 1\" /></g>\n<svg:text>a</svg:text>"
      recorder.record(records::Polygon16, handled: true, output: output)

      expect(recorder[records::Polygon16].elements).to eq("g" => 1, "path" => 1, "svg:text" => 1)
    end

    it "does not count '<' inside CDATA text as an element" do
      recorder = described_class.new
      output = "<text x=\"1\"><![CDATA[a<b x<path ]]>]]></text>\n<!-- <g> --><tspan>c</tspan>"
      recorder.record(records::ExtTextOutW, handled: true, output: output)

      expect(recorder[records::ExtTextOutW].elements).to eq("text" => 1, "tspan" => 1)
    end
  end

  describe "converting text that contains '<'" do
    it "counts only the <text> element for ExtTextOutW" do
      svg = '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">' \
            '<text x="10" y="20">a&lt;b c</text></svg>'
      recorder = described_class.new
      Emfsvg.from_bytes(Emfsvg.from_svg(svg), recorder: recorder)

      expect(recorder.to_h["ExtTextOutW"])
        .to eq(seen: 1, handled: 1, unhandled: 0, elements: { "text" => 1 })
    end
  end
end
