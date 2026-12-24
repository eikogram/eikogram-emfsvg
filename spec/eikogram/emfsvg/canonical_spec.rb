# frozen_string_literal: true

require "spec_helper"

RSpec.describe Eikogram::Emfsvg::Canonical do
  def canonical(svg)
    described_class.call(svg)
  end

  def body(svg)
    canonical(svg).delete_prefix(described_class::XML_DECLARATION)
  end

  describe "document form" do
    it "replaces the XML declaration, drops comments and ends with LF" do
      svg = %(<?xml version="1.0"  encoding="UTF-8" standalone="no"?>\r\n<!-- made 2026-12-21 -->\r\n<svg><g/></svg>)

      expect(canonical(svg)).to eq(%(<?xml version="1.0" encoding="UTF-8"?>\n<svg>\n<g/>\n</svg>\n))
    end

    it "writes empty elements in one form" do
      expect(body(%(<svg><path d="M 0 0" /><rect></rect><g>\n</g></svg>)))
        .to eq(%(<svg>\n<path d="M 0 0"/>\n<rect/>\n<g/>\n</svg>\n))
    end

    it "drops processing instructions and keeps a DOCTYPE" do
      svg = %(<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "x.dtd"><?pi data?><svg/>)

      expect(body(svg)).to eq(%(<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "x.dtd">\n<svg/>\n))
    end

    it "reads a binary string holding UTF-8 bytes, as File.binread returns" do
      expect(body("<svg><text>caf\xC3\xA9</text></svg>".b)).to eq("<svg>\n<text>café</text>\n</svg>\n")
    end

    it "rejects bytes that are not valid UTF-8" do
      expect { canonical("<svg><text>\xFF</text></svg>".b) }.to raise_error(Eikogram::Emfsvg::FormatError)
    end

    it "rejects mismatched tags" do
      expect { canonical("<svg><g></svg>") }.to raise_error(Eikogram::Emfsvg::FormatError)
    end
  end

  describe "attribute order" do
    it "puts xmlns, then xmlns:* by prefix, then id, then the rest by name" do
      svg = %(<svg width="1" xmlns:xlink="L" id="a" height="2" xmlns="S" xmlns:dc="D" fill="none"/>)

      expect(body(svg))
        .to eq(%(<svg xmlns="S" xmlns:dc="D" xmlns:xlink="L" id="id1" fill="none" height="2" width="1"/>\n))
    end
  end

  describe "numbers" do
    {
      "473.0000" => "473",
      "0.5000" => "0.5",
      "-0.0000" => "0",
      "-0" => "0",
      "007.10" => "7.1",
      ".5" => "0.5",
      "-.25" => "-0.25",
      "+3" => "3",
      "1." => "1",
      "1e3" => "1000",
      "2.5E-2" => "0.025",
      "1.23456" => "1.2346",
      "0.00005" => "0",
      "0.00015" => "0.0002",
      "-0.00001" => "0"
    }.each do |input, expected|
      it "normalises #{input} to #{expected}" do
        expect(described_class.number(input)).to eq(expected)
      end
    end

    it "normalises scalar attributes and keeps units" do
      expect(body(%(<svg width="100.0000%" x="1.5000px" stroke-width="1.0000"/>)))
        .to eq(%(<svg stroke-width="1" width="100%" x="1.5px"/>\n))
    end

    it "re-tokenises path data with one space and no commas" do
      expect(body(%(<path d="M 1.0000,517.0000 L-2.50,3e1 Z "/>)))
        .to eq(%(<path d="M 1 517 L -2.5 30 Z"/>\n))
    end

    it "splits compact arc flags into separate tokens" do
      compact = body(%(<path d="M0 0 A10 10 0 0110 10a5,5,30,1,0,2,2 5 5 0 10-1-1"/>))

      expect(compact).to eq(%(<path d="M 0 0 A 10 10 0 0 1 10 10 a 5 5 30 1 0 2 2 5 5 0 1 0 -1 -1"/>\n))
      expect(body(%(<path d="M 0 0 A 10 10 0 0 1 10 10 a 5 5 30 1 0 2 2 5 5 0 1 0 -1 -1"/>))).to eq(compact)
    end

    it "re-tokenises transforms" do
      expect(body(%(<g transform="matrix(1.0000, 0.0000,0.0000 1.0000 , 0.0000, -0.0000) scale( 2 )"/>)))
        .to eq(%(<g transform="matrix(1 0 0 1 0 0) scale(2)"/>\n))
    end

    it "keeps separate zero arguments even next to a malformed translate" do
      svg = %(<g transform="matrix(1 0.00 00 1 0 0) translate(0.00 00) translate(0.0000, 0.00 00) scale(0.00 00)"/>)

      expect(body(svg)).to eq(%(<g transform="matrix(1 0 0 1 0 0) translate(0 0) translate(0 0) scale(0 0)"/>\n))
    end

    it "keeps units attached to dash lengths while normalising numbers and separators" do
      svg = %(<path stroke-dasharray=" 5px,10%  2.5000em, 3e-1mm,4.0 "/>)
      once = canonical(svg)

      expect(once).to end_with(%(<path stroke-dasharray="5px 10% 2.5em 0.3mm 4"/>\n))
      expect(canonical(once)).to eq(once)
    end

    it "normalises inline numeric properties and dash lengths without changing other CSS values" do
      svg = %(<path id="paint" style="stroke-width:1.0000;opacity:-0.0000; font-size: 12.5000px !important; ) +
            %(stroke-dasharray: 5.0px,10.00%; fill:url(#paint);color:#000123;font-family:Font 2.0;"/>)
      once = canonical(svg)

      expect(once).to end_with(%(<path id="id1" style="stroke-width:1;opacity:0;font-size:12.5px !important;) +
                               %(stroke-dasharray:5px 10%;fill:url(#id1);color:#000123;font-family:Font 2.0"/>\n))
      expect(canonical(once)).to eq(once)
    end

    it "normalises CSS function arguments without rewriting identifiers or removing commas" do
      svg = %(<g style="opacity:var(--fade01, .5000);transform:translate(1.5000px, -0.00%) scale(2.0)"/>)

      expect(body(svg)).to eq(%(<g style="opacity:var(--fade01, 0.5);transform:translate(1.5px, 0%) scale(2)"/>\n))
    end

    it "leaves non-numeric attributes alone" do
      expect(body(%(<svg version="1.10" font-family="Arial 2.0"/>)))
        .to eq(%(<svg font-family="Arial 2.0" version="1.10"/>\n))
    end
  end

  describe "libemf2svg typos" do
    it "fixes the `style =` attribute spacing" do
      expect(body(%(<text style ="white-space:pre;" x="1"><![CDATA[a]]></text>)))
        .to eq(%(<text style="white-space:pre" x="1">a</text>\n))
    end

    it "reads the `0.00 00` translate argument as zero" do
      expect(body(%(<g transform="translate(0.0000, 0.00 00)"/>)))
        .to eq(%(<g transform="translate(0 0)"/>\n))
    end

    it "accepts the ` />` empty-element form" do
      expect(body(%(<path d="M 1,1" fill="none" />))).to eq(%(<path d="M 1 1" fill="none"/>\n))
    end
  end

  describe "ID renaming" do
    it "renames IDs in document order and rewrites url() and href references" do
      svg = <<~SVG
        <svg xmlns:xlink="L">
        <defs><clipPath id="clip9"><path d="M 0 0"/></clipPath><pattern id="pat"/></defs>
        <path clip-path="url(#clip9)" fill="url( #pat )" style="fill:url(#pat)"/>
        <use xlink:href="#pat" href="#clip9"/>
        <use xlink:href="#missing" mask="url(#nowhere)"/>
        </svg>
      SVG

      expect(body(svg)).to eq(<<~SVG)
        <svg xmlns:xlink="L">
        <defs>
        <clipPath id="id1">
        <path d="M 0 0"/>
        </clipPath>
        <pattern id="id2"/>
        </defs>
        <path clip-path="url(#id1)" fill="url(#id2)" style="fill:url(#id2)"/>
        <use href="#id1" xlink:href="#id2"/>
        <use mask="url(#nowhere)" xlink:href="#missing"/>
        </svg>
      SVG
    end

    it "rewrites quoted url() references" do
      svg = %(<svg><filter id="f"/><clipPath id="c"/>) +
            %(<g filter="url('#f')" style="clip-path:url(&quot;#c&quot;)" mask="url('#gone')"/></svg>)

      expect(body(svg)).to eq(<<~SVG)
        <svg>
        <filter id="id1"/>
        <clipPath id="id2"/>
        <g filter="url(#id1)" mask="url('#gone')" style="clip-path:url(#id2)"/>
        </svg>
      SVG
    end

    it "rewrites url() references inside <style> element text" do
      svg = %(<svg><clipPath id="c"/><style>.a{clip-path:url(#c)} .b{fill:url('#gone')}</style></svg>)

      expect(body(svg)).to eq(<<~SVG)
        <svg>
        <clipPath id="id1"/>
        <style>.a{clip-path:url(#id1)} .b{fill:url('#gone')}</style>
        </svg>
      SVG
    end

    it "handles IDs that already look canonical but are out of order" do
      expect(body(%(<svg><g id="id2"/><g id="id1" clip-path="url(#id2)"/></svg>)))
        .to eq(%(<svg>\n<g id="id1"/>\n<g id="id2" clip-path="url(#id1)"/>\n</svg>\n))
    end

    it "does not give a renamed ID the name of a dangling reference" do
      svg = %(<svg><rect id="a"/><use xlink:href="#id1"/><rect fill="url(#id1)"/></svg>)

      expect(body(svg)).to eq(<<~SVG)
        <svg>
        <rect id="id2"/>
        <use xlink:href="#id1"/>
        <rect fill="url(#id1)"/>
        </svg>
      SVG
    end

    it "does not give a renamed ID the name of a dangling reference in <style> text" do
      svg = %(<svg><g id="a" fill="url(#a)"/><style>.b{fill:url(#id1)}</style></svg>)

      expect(body(svg)).to eq(<<~SVG)
        <svg>
        <g id="id2" fill="url(#id2)"/>
        <style>.b{fill:url(#id1)}</style>
        </svg>
      SVG
    end

    it "keeps dangling references dangling when canonicalised twice" do
      once = canonical(%(<svg><rect id="a"/><use href="#id1"/></svg>))

      expect(canonical(once)).to eq(once)
    end
  end

  describe "namespaces" do
    it "keeps namespace URIs intact when prefixes match SVG attributes" do
      svg = %(<svg xmlns:d="http://example.org/d" xmlns:x="http://example.org/01.00" x="01.00"><d:item/></svg>)

      expect(body(svg)).to eq(<<~SVG)
        <svg xmlns:d="http://example.org/d" xmlns:x="http://example.org/01.00" x="1">
        <d:item/>
        </svg>
      SVG
    end

    it "does not interpret namespace URIs as ID references" do
      svg = %(<svg xmlns="urn:url(#paint)" xmlns:href="#id1" id="paint"/>)

      expect(body(svg)).to eq(%(<svg xmlns="urn:url(#paint)" xmlns:href="#id1" id="id1"/>\n))
    end

    it "keeps namespace prefixes on elements and attributes" do
      svg = %(<svg:svg xmlns:svg="http://www.w3.org/2000/svg" xmlns:xlink="L">) +
            %(<svg:image xlink:href="data:x" width="2.0"/></svg:svg>)

      expect(body(svg)).to eq(<<~SVG)
        <svg:svg xmlns:svg="http://www.w3.org/2000/svg" xmlns:xlink="L">
        <svg:image width="2" xlink:href="data:x"/>
        </svg:svg>
      SVG
    end
  end

  describe "text and escaping" do
    it "turns CDATA into escaped text and keeps text whitespace exactly" do
      expect(body(%(<svg><text>  a&amp;<![CDATA[<b> & "c"]]><tspan> d </tspan></text></svg>)))
        .to eq(%(<svg>\n<text>  a&amp;&lt;b&gt; &amp; "c"<tspan> d </tspan></text>\n</svg>\n))
    end

    it "escapes attributes with the SvgBuilder rules" do
      expect(body(%(<text font-family="A&amp;B &lt;&quot;x&quot;&gt; &#39;q&#x27;"/>)))
        .to eq(%(<text font-family="A&amp;B &lt;&quot;x&quot;&gt; 'q'"/>\n))
    end

    it "keeps a character-reference carriage return escaped, so a second pass does not change it" do
      svg = %(<svg><g data-x="a&#13;b"/><text>a&#13;b</text></svg>)
      once = canonical(svg)

      expect(once.delete_prefix(described_class::XML_DECLARATION))
        .to eq(%(<svg>\n<g data-x="a&#13;b"/>\n<text>a&#13;b</text>\n</svg>\n))
      expect(canonical(once)).to eq(once)
    end

    it "strips text outside text-content elements" do
      expect(body(%(<svg>\n  stray  \n<g/></svg>))).to eq(%(<svg>\nstray\n<g/>\n</svg>\n))
    end
  end

  describe "idempotence" do
    golden = Dir.glob(File.expand_path("../../fixtures/golden/*.svg", __dir__))

    it "has golden fixtures to check" do
      expect(golden).not_to be_empty
    end

    golden.each do |path|
      it "canonical(canonical(x)) == canonical(x) for #{File.basename(path)}" do
        once = described_class.call(File.read(path))

        expect(described_class.call(once)).to eq(once)
      end
    end
  end
end
