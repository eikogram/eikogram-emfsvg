# frozen_string_literal: true

require "spec_helper"
require "nokogiri"
require "rexml/document"
require "rexml/parsers/pullparser"

RSpec.describe "SvgBuilder seeded XML properties" do
  let(:header_bytes) do
    bytes = Emfsvg::SpecSupport::FixturePath.read_fixture("image1.emf")
    bytes.byteslice(0, bytes.unpack1("@4V"))
  end

  it "rejects a literal CDATA terminator in ordinary text" do
    expect { parse_svg("<text>]]></text>") }
      .to raise_error(REXML::ParseException, /forbidden in character data/)
  end

  it "accepts escaped text and legal CDATA and attribute content" do
    root = parse_svg('<text data="]]>">]]&gt;<![CDATA[]]]]></text>')
    expect(root.texts.map(&:value).join).to eq("]]>]]")
    expect(root.attributes["data"]).to eq("]]>")
  end

  it "applies XML whitespace normalization separately to text and attributes" do
    value = "a\tb\nc\rd\r\ne &amp;"
    svg = build_svg(value)
    expect(parse_svg(svg).text).to eq("a\tb\nc\nd\ne &amp;")
    expect(Nokogiri::XML(svg, &:strict).root["data"]).to eq("a b c d e &amp;")
  end

  # Local RNGs make every failure reproducible independently of RSpec's seed.
  random = Random.new(0x5A6B2026)
  alphabet = ["a", "Z", "0", " ", "&", "<", ">", '"', "'", "]]> came after &amp;",
              "\t", "\n", "\r", "é", "中", "😀", "\uD7FF", "\uE000", "\uFFFD"]
  prefixes = [nil, "", "svg", "xml", "xmlns", "x:y", "1svg", "a b", 'x"/><evil/>', "<&", "é", "\0"]

  500.times do |index|
    valid = Array.new(random.rand(1..40)) { alphabet.sample(random: random) }.join
    prefix = index < prefixes.length ? prefixes[index] : "#{prefixes.sample(random: random)}#{valid}"
    # Surrogates are separated by ASCII so none can accidentally form a pair.
    units = [random.rand(0xD800..0xDBFF), 65, random.rand(0xDC00..0xDFFF), 66]
    suffix = Array.new(random.rand(1..20)) { [38, 60, 62, 34, 39, 0x00E9, 0x4E2D].sample(random: random) }
    units += suffix

    it "preserves legal text and attributes after XML normalization (seed 0x5A6B2026, case #{index})" do
      svg = build_svg(valid)
      normalized_text = valid.gsub(/\r\n?/, "\n")
      expect(parse_svg(svg).text).to eq(normalized_text)
      # REXML leaves literal attribute whitespace unnormalized. libxml2
      # replaces each tab and newline with a space after line-end normalization.
      expect(Nokogiri::XML(svg, &:strict).root["data"]).to eq(normalized_text.tr("\t\n", " "))
    end

    it "renders lone UTF-16 surrogates with namespace #{prefix.inspect} (case #{index})" do
      svg = Emfsvg.to_svg(text_metafile(units), namespace: prefix)
      root = parse_svg(svg)
      expect(root.namespace).to eq("http://www.w3.org/2000/svg")
      expect(root.get_elements(".//text").map(&:text).join).to eq("?A?B#{suffix.pack('U*')}")
    end
  end

  illegal_characters = ((0..31).to_a - [9, 10, 13] + [0xFFFE, 0xFFFF]).map do |point|
    ["XML-illegal character U+#{point.to_s(16).upcase.rjust(4, '0')}", [point].pack("U")]
  end
  invalid_encodings = [
    ["invalid UTF-8", "\xFF"],
    ["truncated UTF-8", "\xE2\x82"],
    ["binary encoding", "\xFF".b],
    ["lone high surrogate", "\xED\xA0\x80"],
    ["lone low surrogate", "\xED\xBF\xBF"]
  ]

  (illegal_characters + invalid_encodings).each do |description, value|
    it "emits legal XML for #{description} in text and attributes" do
      pending "SvgBuilder does not sanitize XML-illegal characters. Fixed by the follow-up card " \
              "'SvgBuilder: sanitize XML-illegal characters and regenerate the resource-limit baseline'"
      svg = build_svg("before#{value}after")
      root = parse_svg(svg)
      expect(root.text).not_to be_empty
      expect(root.attributes["data"]).not_to be_empty
      expect(Nokogiri::XML(svg, &:strict).root["data"]).not_to be_empty
    end
  end

  ["\u0001", "]]><injected/>", "\uFFFE"].each do |text|
    it "emits well-formed ExtTextOut CDATA for #{text.inspect}" do
      pending "ExtTextOut emits raw CDATA in emr_visitor.rb; fixing that path is outside this card's file scope"
      root = parse_svg(Emfsvg.to_svg(text_metafile(text.encode("UTF-16LE").unpack("v*"))))
      expect(root.get_elements(".//text").map(&:text).join).to eq(text)
    end
  end

  def build_svg(value)
    builder = Emfsvg::SvgBuilder.new
    builder.tag("text", { "data" => value }) { builder.text(value) }
    builder.to_s
  end

  def parse_svg(svg)
    # REXML does not reject every forbidden character inside CDATA.
    utf8 = svg.dup.force_encoding(Encoding::UTF_8)
    expect(utf8).to be_valid_encoding
    expect(utf8.codepoints).to all(satisfy do |point|
      [9, 10, 13].include?(point) || (0x20..0xD7FF).cover?(point) ||
        (0xE000..0xFFFD).cover?(point) || (0x10000..0x10FFFF).cover?(point)
    end)
    # REXML accepts a literal CDATA terminator in ordinary character data.
    # Pull events expose the source text before entity decoding.
    parser = REXML::Parsers::PullParser.new(utf8)
    while parser.has_next?
      event = parser.pull
      if event.text? && event[0].include?("]]>")
        raise REXML::ParseException, "Literal ]]> is forbidden in character data"
      end
    end
    REXML::Document.new(utf8).root.tap { |root| expect(root).not_to be_nil }
  end

  def text_metafile(units)
    text = units.pack("v*")
    size = (76 + text.bytesize + 3) / 4 * 4
    record = [84, size, 0, 0, 10, 10, 1].pack("V2l<4V") + [1.0, 1.0].pack("e2") +
             [0, 0, units.length, 76, 0, 0, 0, 10, 10, 0].pack("l<2V3l<4V") + text
    record << ("\0" * (size - record.bytesize))
    bytes = header_bytes + record + [14, 20, 0, 0, 20].pack("V*")
    bytes[48, 8] = [bytes.bytesize, 3].pack("V2")
    Emf.parse(bytes)
  end
end
