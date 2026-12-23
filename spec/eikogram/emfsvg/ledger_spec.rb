# frozen_string_literal: true

require "spec_helper"
require "eikogram/emfsvg/visitors"

RSpec.describe Eikogram::Emfsvg::Ledger do
  let(:ledger) { described_class.emf_to_svg }
  let(:handlers) { Eikogram::Emfsvg::Visitors::EmrVisitor::HANDLERS }
  let(:record_classes) do
    records = Eikogram::Emf::Emr::Binary::Records
    records.constants.map { |name| records.const_get(name) }
           .select { |klass| klass.is_a?(Class) && klass < Eikogram::Emf::Emr::Binary::Record }
  end

  def short_name(klass)
    klass.name.split("::").last
  end

  # Record classes (by short name) that have no entry in the ledger.
  def missing_entries(ledger, classes)
    classes.map { |klass| short_name(klass) }.uniq.sort - ledger.record_names
  end

  def entry_yaml(name, status: "dropped")
    "  #{name}:\n    status: #{status}\n    svg: none\n    note: Fixture entry.\n"
  end

  describe "the shipped EMF -> SVG ledger" do
    it "is the emf_to_svg direction" do
      expect(ledger.direction).to eq("emf_to_svg")
    end

    it "has an entry for every EmrVisitor::HANDLERS key" do
      expect(missing_entries(ledger, handlers.keys)).to eq([])
    end

    it "has an entry for every Eikogram::Emf::Emr::Binary::Records record class" do
      expect(record_classes).not_to be_empty
      expect(missing_entries(ledger, record_classes)).to eq([])
    end

    it "has no entries for record classes that do not exist" do
      expect(ledger.record_names - record_classes.map { |klass| short_name(klass) }).to eq([])
    end

    it "gives every entry a valid status, an SVG target and a note" do
      ledger.entries.each do |entry|
        expect(described_class::STATUSES).to include(entry.status), entry.record
        expect(entry.svg).to be_a(String).and(satisfy { |svg| !svg.empty? })
        expect(entry.note).to be_a(String).and(satisfy { |note| !note.empty? })
      end
    end

    it "rates records without a handler as dropped" do
      unhandled = record_classes.reject { |klass| handlers.key?(klass) }.map { |klass| short_name(klass) }

      expect(unhandled).not_to be_empty
      expect(unhandled.map { |name| ledger.fetch(name).status }.uniq).to eq(["dropped"])
    end

    it "uses svg none for every dropped record" do
      expect(ledger.with_status("dropped").map(&:svg).uniq).to eq(["none"])
    end

    it "rates the records named in the handler quirks" do
      expect(ledger.fetch("BitBlt")).to have_attributes(status: "approximated", svg: "image|path|rect")
      expect(ledger.fetch("ExtTextOutW").status).to eq("approximated")
      expect(ledger.fetch("CreateFontIndirectW").status).to eq("approximated")
      %w[CreatePalette SelectPalette SetIcmProfileW CreateColorspace SetColorspace].each do |name|
        expect(ledger.fetch(name).status).to eq("dropped"), name
      end
    end
  end

  describe "ratings checked against rendered output" do
    # Fill a self-intersecting polygon after SetPolyFillMode(mode), through
    # the visitor's public handlers, and return the SVG it emits.
    def render_polygon_with_fill_mode(mode)
      builder = Eikogram::Emfsvg::SvgBuilder.new
      visitor = Eikogram::Emfsvg::Visitors::EmrVisitor.new(
        builder, Eikogram::Emfsvg::DeviceContext.new, Eikogram::Emfsvg::ObjectTable.new,
        Eikogram::Emfsvg::TransformStack.new, nil, false, Eikogram::Emfsvg::Options.new
      )
      point = Struct.new(:x, :y)
      visitor.visit_set_poly_fill_mode(Struct.new(:poly_fill_mode).new(mode))
      pts = [[0, 0], [100, 100], [100, 0], [0, 100]].map { |x, y| point.new(x, y) }
      visitor.visit_polygon16(Struct.new(:apts).new(pts))
      builder.out
    end

    it "rates SetPolyFillMode as dropped because the fill mode never reaches the SVG" do
      alternate = render_polygon_with_fill_mode(1)
      winding = render_polygon_with_fill_mode(2)

      expect(alternate).to eq(winding)
      expect(alternate).not_to include("fill-rule")
      expect(ledger.fetch("SetPolyFillMode")).to have_attributes(status: "dropped", svg: "none")
    end

    # SVG -> EMF writes an emfsvg-draw hint into a Comment record before the
    # BitBlt it describes. Break only the hint's magic (same length, same
    # records) to see what the Comment contributes to the rendered SVG.
    def rect_emf_with_and_without_hint
      emf = Eikogram::Emfsvg.from_svg(
        %(<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">) +
        %(<rect x="10" y="10" width="20" height="30" fill="#FF0000"/></svg>)
      )
      magic = Eikogram::Emfsvg::DrawingHint::MAGIC
      expect(emf.scan(magic).size).to eq(1)

      [emf, emf.sub(magic, magic.sub(":1:", ":X:"))]
    end

    it "does not rate Comment as dropped because its drawing hint changes the SVG" do
      with_hint, without_hint = rect_emf_with_and_without_hint.map { |emf| Eikogram::Emfsvg.from_bytes(emf) }

      expect(with_hint).to include(%(<rect x="10" y="10" width="20" height="30" fill="#FF0000"/>))
      expect(without_hint).not_to include("<rect")
      expect(without_hint).to include("<path style=\"fill:#ff0000\"")
      expect(ledger.fetch("Comment").status).not_to eq("dropped")
      expect(ledger.fetch("Comment").svg).not_to eq("none")
    end

    it "lists rect among BitBlt's SVG targets because a hinted BitBlt renders as <rect>" do
      expect(Eikogram::Emfsvg.from_bytes(rect_emf_with_and_without_hint.first)).to include("<rect ")
      expect(ledger.fetch("BitBlt").svg.split("|")).to include("rect")
    end
  end

  describe "coverage check" do
    it "reports a handler added without a ledger entry" do
      partial = described_class.new("direction: emf_to_svg\nrecords:\n#{entry_yaml('Eof')}")
      added = [Eikogram::Emf::Emr::Binary::Records::Eof, Eikogram::Emf::Emr::Binary::Records::BitBlt]

      expect(missing_entries(partial, added)).to eq(["BitBlt"])
    end
  end

  describe "validation" do
    it "rejects an unknown status" do
      yaml = "direction: emf_to_svg\nrecords:\n#{entry_yaml('Eof', status: 'perfect')}"

      expect { described_class.new(yaml) }.to raise_error(described_class::InvalidError, /Eof: status "perfect"/)
    end

    it "rejects a record listed twice" do
      yaml = "direction: emf_to_svg\nrecords:\n#{entry_yaml('Eof')}#{entry_yaml('Eof', status: 'lossless')}"

      expect { described_class.new(yaml) }.to raise_error(described_class::InvalidError, /duplicate entries for Eof/)
    end

    it "rejects an entry without a note" do
      yaml = "direction: emf_to_svg\nrecords:\n  Eof:\n    status: lossless\n    svg: none\n"

      expect { described_class.new(yaml) }.to raise_error(described_class::InvalidError, /Eof: note must be/)
    end

    it "rejects unknown fields" do
      yaml = "direction: emf_to_svg\nrecords:\n#{entry_yaml('Eof')}    extra: x\n"

      expect { described_class.new(yaml) }.to raise_error(described_class::InvalidError, /unknown fields extra/)
    end

    it "rejects an empty file" do
      expect { described_class.new("") }
        .to raise_error(described_class::InvalidError, /top level must be a mapping/)
    end

    it "rejects YAML aliases" do
      yaml = "direction: emf_to_svg\nrecords:\n  Eof: &a\n    status: dropped\n    svg: none\n    note: n\n  " \
             "BitBlt: *a\n"

      expect { described_class.new(yaml) }.to raise_error(described_class::InvalidError, /alias/i)
    end

    it "rejects YAML that does not parse" do
      expect { described_class.new("records: [unclosed\n") }
        .to raise_error(described_class::InvalidError, /not valid YAML/)
    end

    it "rejects a file without records" do
      expect { described_class.new("direction: emf_to_svg\n") }
        .to raise_error(described_class::InvalidError, /records must be a non-empty mapping/)
    end
  end

  describe "packaging" do
    it "ships the ledger data in the gem" do
      root = File.expand_path("../../..", __dir__)
      files = Dir.chdir(root) { Gem::Specification.load("eikogram-emfsvg.gemspec").files }

      expect(files).to include("lib/eikogram/emfsvg/ledger.rb", "lib/eikogram/emfsvg/ledger/emf_to_svg.yml")
    end
  end
end
