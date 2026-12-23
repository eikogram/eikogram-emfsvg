# frozen_string_literal: true

require "spec_helper"
require "rexml/document"

RSpec.describe Eikogram::Emfsvg::Renderer do
  def render_root(bounds, **options)
    bytes = Eikogram::Emfsvg::SpecSupport::FixturePath.read_fixture("image1.emf")
    bytes[8, 16] = bounds.pack("l<4")
    REXML::Document.new(Eikogram::Emfsvg.from_bytes(bytes, **options)).root
  end

  it "gives a translated nonzero-origin drawing a zero-origin viewBox" do
    root = render_root([10, 20, 210, 120])

    expect(root.attributes["viewBox"]).to eq("0 0 200.0000 100.0000")
    expect(root.elements[1].attributes["transform"]).to eq("translate(-10.0000, -20.0000)")
  end

  it "matches the scaled viewport for width, height and fitted overrides" do
    [{ width: 80 }, { height: 40 }, { width: 80, height: 100 }].each do |options|
      root = render_root([10, 20, 210, 120], **options)

      expect(root.attributes["viewBox"]).to eq("0 0 80.0000 40.0000")
      expect(root.attributes["width"]).to eq("80.0000")
      expect(root.attributes["height"]).to eq("40.0000")
    end
  end

  it "includes the existing viewport padding for bounds crossing the y origin" do
    root = render_root([0, -50, 200, 50])

    expect(root.attributes["viewBox"]).to eq("0 0 201.0000 101.0000")
    expect(root.attributes["width"]).to eq("201.0000")
    expect(root.attributes["height"]).to eq("101.0000")
  end

  it "keeps positive viewBox dimensions for inverted bounds" do
    root = render_root([200, 100, 0, 0])

    expect(root.attributes["viewBox"]).to eq("0 0 200.0000 100.0000")
  end
end
