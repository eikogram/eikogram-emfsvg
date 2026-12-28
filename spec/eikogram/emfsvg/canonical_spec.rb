# frozen_string_literal: true

require "spec_helper"
require "rexml/document"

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

    ["&#xD800;", "&#99999999;"].each do |reference|
      it "reports invalid numeric reference #{reference} as a format error" do
        expect { canonical("<svg><text>#{reference}</text></svg>") }.to raise_error(Eikogram::Emfsvg::FormatError)
        expect { canonical(%(<svg title="#{reference}"/>)) }.to raise_error(Eikogram::Emfsvg::FormatError)
      end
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

    it "rejects a short attribute that would expand into a huge fixed-point number" do
      svg = %(<svg><rect x="1e100000"/></svg>)

      expect { canonical(svg) }.to raise_error(Eikogram::Emfsvg::FormatError, /exponent/)
    end

    it "rejects oversized exponents in path data and inline CSS" do
      expect { canonical(%(<path d="M0 0L-1E+000309 1"/>)) }.to raise_error(Eikogram::Emfsvg::FormatError, /exponent/)
      expect { canonical(%(<g style="opacity:1e309"/>)) }.to raise_error(Eikogram::Emfsvg::FormatError, /exponent/)
    end

    it "rejects an exponent too large for native decimal conversion" do
      expect { described_class.number("1e#{'9' * 100}") }.to raise_error(Eikogram::Emfsvg::FormatError, /exponent/)
    end

    it "accepts a zero-padded exponent at the limit and rounds tiny numbers to zero" do
      expect(described_class.number("1E+000308")).to eq("1#{'0' * 308}")
      expect(described_class.number("-1e-100000")).to eq("0")
    end

    it "normalises scalar attributes and keeps units" do
      expect(body(%(<svg width="100.0000%" x="1.5000px" stroke-width="1.0000"/>)))
        .to eq(%(<svg stroke-width="1" width="100%" x="1.5px"/>\n))
    end

    it "preserves custom property names in numeric attributes while rounding fallback values" do
      svg = %(<path opacity="var(--fade01, .50000)" stroke-width="calc(var(--size-002, 3.0000px) * 1.25000)"/>)
      once = canonical(svg)

      expect(once)
        .to end_with(%(<path opacity="var(--fade01, 0.5)" stroke-width="calc(var(--size-002, 3px) * 1.25)"/>\n))
      expect(canonical(once)).to eq(once)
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

  describe "inline declarations" do
    it "preserves semicolons, whitespace and URL-like text in quoted strings" do
      svg = %(<text id="paint" style="font-family: 'A; B: C'; content: &quot;X; URL(#paint)&quot;; ) +
            %(fill: url(#paint); opacity: .5000;"/>)
      once = canonical(svg)

      expect(once).to end_with(%(<text id="id1" style="font-family:'A; B: C';content:&quot;X; URL(#paint)&quot;;) +
                               %(fill:url(#id1);opacity:0.5"/>\n))
      expect(canonical(once)).to eq(once)
    end

    it "keeps escaped quotes, comments and nested semicolons inside a declaration" do
      svg = %(<text style="font-family:'A\\'s; B'; --theme: fn(a; b); color: red /* a; b */; opacity:1.000;"/>)

      expect(body(svg))
        .to eq(%(<text style="font-family:'A\\'s; B';--theme:fn(a; b);color:red /* a; b */;opacity:1"/>\n))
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
    it "matches URL functions case-insensitively and keeps fragment names case-sensitive" do
      svg = <<~SVG
        <svg>
        <linearGradient id="paint"/>
        <path fill="URL(#paint)" style="stroke:UrL('#paint')" mask="URL(#Paint)"/>
        <style>.a{fill:uRL(#paint)} .b{fill:URL(#id1)}</style>
        </svg>
      SVG
      once = canonical(svg)

      expect(once).to include(<<~SVG)
        <linearGradient id="id2"/>
        <path fill="url(#id2)" mask="URL(#Paint)" style="stroke:url(#id2)"/>
        <style>.a{fill:url(#id2)} .b{fill:URL(#id1)}</style>
      SVG
      expect(canonical(once)).to eq(once)
    end

    it "reserves dangling uppercase URL fragments in attributes" do
      svg = %(<path id="paint" fill="URL(#id1)" stroke="Url(#paint)"/>)

      expect(body(svg)).to eq(%(<path id="id2" fill="URL(#id1)" stroke="url(#id2)"/>\n))
    end

    it "rewrites CSS ID selectors without changing colours, strings or comments" do
      svg = <<~SVG
        <svg>
        <style>#a, rect#abc:hover{fill:#abc;clip-path:url(#a);content:'#a'} /* #a */ @media print {#a{fill:red}}</style>
        <rect id="a"/><g id="abc"/>
        </svg>
      SVG
      once = canonical(svg)

      expect(once).to include(<<~SVG)
        <style>#id1, rect#id2:hover{fill:#abc;clip-path:url(#id1);content:'#a'} /* #a */ @media print {#id1{fill:red}}</style>
        <rect id="id1"/>
        <g id="id2"/>
      SVG
      expect(canonical(once)).to eq(once)
    end

    it "rewrites SMIL begin and end references in timing lists while keeping offsets" do
      svg = %(<svg><rect id="r"><animate id="an" begin="r.click; 1.5s" end="r.mouseout+0.5s"/></rect>) +
            %(<set begin="an.end; r.repeat(2)-1s" end="indefinite"/></svg>)
      once = canonical(svg)

      expect(once).to include(%(<animate id="id2" begin="id1.click; 1.5s" end="id1.mouseout+0.5s"/>),
                              %(<set begin="id2.end; id1.repeat(2)-1s" end="indefinite"/>))
      expect(canonical(once)).to eq(once)
    end

    it "keeps dangling CSS and SMIL references from capturing renamed elements" do
      svg = %(<svg><style>#id1{fill:red}</style><rect id="r"/><set begin="id2.end" end="id3.click"/></svg>)
      once = canonical(svg)

      expect(once).to include(%(<rect id="id4"/>))
      expect(canonical(once)).to eq(once)
    end

    it "matches escaped CSS identifiers and preserves selectors for unknown IDs" do
      svg = %(<svg><style>#a\\.b, #a\\:b, #missing\\.name{fill:blue}</style><g id="a.b"/><g id="a:b"/></svg>)

      expect(body(svg)).to include(%(<style>#id1, #id2, #missing\\.name{fill:blue}</style>))
    end

    it "keeps ARIA ID references and lists connected to renamed elements" do
      svg = %(<svg aria-labelledby="title desc" aria-describedby="id1"><title id="title"/><desc id="desc"/></svg>)
      once = canonical(svg)

      expect(once).to include(%(<svg aria-describedby="id1" aria-labelledby="id2 id3">),
                              %(<title id="id2"/>), %(<desc id="id3"/>))
      expect(canonical(once)).to eq(once)
    end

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
    it "keeps namespace and text entities declared in the internal DOCTYPE subset" do
      doctype = %(<!DOCTYPE svg [<!ENTITY ns_svg "http://www.w3.org/2000/svg"><!ENTITY nbsp '&#160;'>]>)
      svg = %(#{doctype}<svg xmlns="&ns_svg;"><text title="a&nbsp;b">a&nbsp;b</text></svg>)
      once = canonical(svg)
      root = REXML::Document.new(once).root

      expect(root.namespace).to eq("http://www.w3.org/2000/svg")
      expect(root.elements[1].text).to eq("a\u00a0b")
      expect(root.elements[1].attributes["title"]).to eq("a\u00a0b")
      expect(canonical(once)).to eq(once)
    end

    it "distinguishes declared entity references from escaped literals and CDATA" do
      doctype = %(<!DOCTYPE svg [<!ENTITY word "text">]>)
      svg = %(#{doctype}<svg><text>&word; &amp;word; <![CDATA[&word;]]></text></svg>)
      once = canonical(svg)

      expect(REXML::Document.new(once).root.elements[1].text).to eq("text &word; &word;")
      expect(canonical(once)).to eq(once)
    end

    it "keeps declared entities intact inside list, numeric and style attributes" do
      doctype = %(<!DOCTYPE svg [<!ENTITY path "M0 0"><!ENTITY w01 "20"><!ENTITY paint "red">]>)
      svg = %(#{doctype}<svg width="&w01;"><path d="&path;" style="fill:&paint;"/></svg>)
      once = canonical(svg)
      root = REXML::Document.new(once).root

      expect(root.attributes["width"]).to eq("20")
      expect(root.elements[1].attributes["d"]).to eq("M0 0")
      expect(root.elements[1].attributes["style"]).to eq("fill:red")
      expect(canonical(once)).to eq(once)
    end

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
    it "strips illegal bytes from CDATA without creating a premature closing delimiter" do
      svg = "<svg><text><![CDATA[a]]\x01>b]]></text></svg>"

      expect(body(svg)).to eq("<svg>\n<text>a]]&gt;b</text>\n</svg>\n")
    end

    it "strips XML-illegal characters from attributes, text and CDATA before writing XML" do
      svg = %(<svg><text class="a&#1;b">a&#1;b<![CDATA[\x02c\uFFFF]]></text><text>&#xFFFE;</text></svg>)
      once = canonical(svg)

      expect(once).to include(%(<text class="ab">abc</text>\n<text/>))
      expect { REXML::Document.new(once) }.not_to raise_error
      expect(canonical(once)).to eq(once)
    end

    it "turns CDATA into escaped text and keeps text whitespace exactly" do
      expect(body(%(<svg><text>  a&amp;<![CDATA[<b> & "c"]]><tspan> d </tspan></text></svg>)))
        .to eq(%(<svg>\n<text>  a&amp;&lt;b&gt; &amp; "c"<tspan> d </tspan></text>\n</svg>\n))
    end

    it "escapes attributes with the SvgBuilder rules" do
      expect(body(%(<text font-family="A&amp;B &lt;&quot;x&quot;&gt; &#39;q&#x27;"/>)))
        .to eq(%(<text font-family="A&amp;B &lt;&quot;x&quot;&gt; 'q'"/>\n))
    end

    it "preserves referenced line feeds and tabs in attributes without escaping them in text" do
      svg = %(<svg><g aria-label="a&#10;b&#9;c"/><text>a&#10;b&#9;c</text></svg>)
      once = canonical(svg)

      expect(once.delete_prefix(described_class::XML_DECLARATION))
        .to eq(%(<svg>\n<g aria-label="a&#10;b&#9;c"/>\n<text>a\nb\tc</text>\n</svg>\n))
      expect(canonical(once)).to eq(once)
    end

    it "normalises literal attribute whitespace before decoding hexadecimal references" do
      svg = %(<g aria-label='a\r\nb\tc\nd&#xA;e&#x9;f&#xD;g &amp;#9;'/>)
      once = canonical(svg)

      expect(once).to end_with(%(<g aria-label="a b c d&#10;e&#9;f&#13;g &amp;#9;"/>\n))
      expect(canonical(once)).to eq(once)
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
