# frozen_string_literal: true

require "spec_helper"
require "fontisan"
require "rbconfig"
require_relative "../scripts/support/font_qualification"
require_relative "../scripts/support/calibration_conversion_child"

RSpec.describe FontQualification do
  include Eikogram::Emfsvg::SpecSupport::FontQualificationFixture

  around do |example|
    Dir.mktmpdir("font-qualification") do |directory|
      @directory = directory
      @contract = qualification_contract(directory)
      example.run
    end
  end

  let(:qualifier) { described_class.new(@contract) }

  it "rejects a changed font before running any resolver or native command" do
    File.binwrite(@contract.fetch("fonts").fetch("arial_regular").fetch("path"), "different font")
    expect { qualifier }.to raise_error(/File checksum mismatch/)
  end

  it "requires an explicit license provenance statement" do
    @contract.fetch("fonts").fetch("verdana_bold")["license_provenance"] = " "
    expect { qualifier }.to raise_error(/Missing license provenance for verdana_bold/)
  end

  it "isolates the C inventory and binds David to Verdana in its generated configuration" do
    extra = File.join(@directory, "unqualified.ttf")
    File.write(extra, "unqualified")
    previous = ENV.fetch("FONTCONFIG_FILE", nil)
    output = File.join(@directory, "long-path-" * 14)
    Dir.mkdir(output)
    faces = nil
    qualifier.with_fontconfig(output) do |env|
      document = REXML::Document.new(File.read(env.fetch("FONTCONFIG_FILE")))
      expect(REXML::XPath.match(document, "//include")).to be_empty
      directories = REXML::XPath.match(document, "//dir").map(&:text)
      expect(directories.size).to eq(1)
      faces = directories.first
      selected = Dir.children(faces).map { |entry| File.join(faces, entry) }
      expect(selected.size).to eq(4)
      @contract.fetch("fonts").each do |role, font|
        expect(File.identical?(File.join(faces, "#{role}.ttf"), font.fetch("path"))).to be(true)
      end
      expect(selected.none? { |path| File.identical?(path, extra) }).to be(true)
      expect(REXML::XPath.first(document, "//test[@name='family']/string").text).to eq("David")
      expect(REXML::XPath.first(document, "//edit[@name='family']/string").text).to eq("Verdana")
    end
    expect(File.exist?(faces)).to be(false)
    expect(ENV.fetch("FONTCONFIG_FILE", nil)).to eq(previous)
  end

  it "attests actual file and cmap bytes including intentionally absent glyph155" do
    font = @contract.fetch("fonts").fetch("verdana_regular")
    result = qualifier.attest_font("verdana_regular", "David", "David", font.fetch("path"))
    expect(result.fetch("sha256")).to eq(font.fetch("sha256"))
    expect(result.fetch("cmap_sha256")).to eq(font.fetch("cmap_sha256"))
    expect(result.fetch("required_mappings").fetch(155)).to be_nil
    expect(result.fetch("bytes")).to eq(File.size(font.fetch("path")))
  end

  it "reads cmap mappings through Fontisan's public API" do
    font = @contract.fetch("fonts").fetch("verdana_regular")
    cmap = File.binread(font.fetch("path")).byteslice(28..)
    mapper = Eikogram::Emfsvg::GlyphIndexMapper.new
    allow(Eikogram::Emfsvg::GlyphIndexMapper).to receive(:new).and_return(mapper)
    allow(Fontisan::Tables::Cmap).to receive(:read).and_call_original
    expect(mapper).not_to receive(:parse_cmap_reverse)

    qualifier.attest_font("verdana_regular", "David", "David", font.fetch("path"))

    expect(Fontisan::Tables::Cmap).to have_received(:read).with(cmap)
  end

  it "keeps the last codepoint when reversing duplicate glyph mappings" do
    font = @contract.fetch("fonts").fetch("verdana_regular")
    mappings = FontQualification::REQUIRED.fetch("David").compact.invert
    mappings[0x002E] = 15
    cmap = Struct.new(:unicode_mappings).new(mappings)
    allow(Fontisan::Tables::Cmap).to receive(:read).and_return(cmap)

    expect { qualifier.attest_font("verdana_regular", "David", "David", font.fetch("path")) }
      .to(raise_error { |error| expect(error.message).to match(/\b15\s*=>\s*44\b/) })
  end

  it "rejects a matching file hash whose required cmap mapping is incompatible" do
    font = qualification_font(File.join(@directory, "wrong.ttf"), { 675 => 0x0041 })
    @contract.fetch("fonts")["arial_regular"] = font
    expect { qualifier.attest_font("arial_regular", "Arial", "Arial", font.fetch("path")) }
      .to raise_error(/Incompatible glyph mappings/)
  end

  it "rejects a changed cmap checksum even when the whole-file checksum matches" do
    font = @contract.fetch("fonts").fetch("arial_regular")
    font["cmap_sha256"] = "0" * 64
    expect { qualifier.attest_font("arial_regular", "Arial", "Arial", font.fetch("path")) }
      .to raise_error(/cmap checksum mismatch/)
  end

  it "exercises public Ruby vectors through parsed cmaps, preserving RTL and missing glyph truncation" do
    expect(qualifier.ruby_vectors.map { |vector| vector.fetch("output") }).to eq(["אבגד", "“ƒΩ≈", "", "", ","])
  end

  let(:glyph_index_bytes) do
    svg = '<svg xmlns="http://www.w3.org/2000/svg" width="50" height="50">' \
          '<text x="1" y="20" font-family="Arial" font-size="12">abcd</text></svg>'
    model = Eikogram::Emf.parse(Eikogram::Emfsvg.from_svg(svg))
    record = model.records.map(&:wire).grep(Eikogram::Emf::Emr::Binary::Records::ExtTextOutW).first
    record.f_options = Eikogram::Emfsvg::GlyphIndexMapper::ETO_GLYPH_INDEX
    record.trailing = [672, 673, 674, 675].pack("v*") + record.trailing.to_s.byteslice(8..)
    Eikogram::Emf.serialize(model)
  end

  it "renders glyph-index bytes identically for file parity and calibration using the exported contract" do
    previous = ENV.fetch("EMFSVG_FONT_CONTRACT", nil)
    contract_path = File.join(@directory, "contract.json")
    File.write(contract_path, JSON.generate(@contract))
    ENV["EMFSVG_FONT_CONTRACT"] = contract_path
    provider = described_class.for_corpus.font_provider
    bytes = glyph_index_bytes
    path = File.join(@directory, "glyphs.emf")
    File.binwrite(path, bytes)
    rendered = Eikogram::Emfsvg.from_file(path, font_provider: provider)
    expect(rendered).to include("<![CDATA[אבגד]]>")
    expect(Eikogram::Emfsvg::ResourceCalibration::ConversionChild.convert(bytes))
      .to include("svg" => rendered, "warnings" => [], "exception" => nil)
  ensure
    ENV["EMFSVG_FONT_CONTRACT"] = previous
  end

  it "reports a font changed between calibration renders instead of recording empty glyph text" do
    previous = ENV.fetch("EMFSVG_FONT_CONTRACT", nil)
    path = File.join(@directory, "contract.json")
    File.write(path, JSON.generate(@contract))
    ENV["EMFSVG_FONT_CONTRACT"] = path
    child = Eikogram::Emfsvg::ResourceCalibration::ConversionChild
    expect(child.convert(glyph_index_bytes).fetch("svg")).to include("<![CDATA[אבגד]]>")

    font = @contract.fetch("fonts").fetch("arial_regular").fetch("path")
    File.binwrite(font, "changed")
    result = child.convert(glyph_index_bytes)
    expect(result.fetch("exception"))
      .to include("class" => "RuntimeError", "message" => "File checksum mismatch for #{font}")
    expect(result).to include("svg" => nil, "output_bytes" => 0)
  ensure
    ENV["EMFSVG_FONT_CONTRACT"] = previous
  end

  it "rejects a changed corpus font before rendering" do
    path = File.join(@directory, "contract.json")
    File.write(path, JSON.generate(@contract))
    File.binwrite(@contract.fetch("fonts").fetch("verdana_regular").fetch("path"), "changed")
    expect { described_class.for_corpus(path).font_provider }.to raise_error(/File checksum mismatch/)
  end

  it "rejects inventory contamination before attesting provider choices" do
    @contract.fetch("fonts")["extra"] = qualification_font(File.join(@directory, "extra.ttf"), {})
    expect { qualifier.attest_fonts }.to raise_error(/inventory differs/)
  end

  it "rejects a missing face before exposing a provider" do
    @contract.fetch("fonts").delete("verdana_bold")
    expect { qualifier.font_provider }.to raise_error(/inventory differs/)
  end

  it "removes a stale success report when an input fails validation" do
    @contract["output_directory"] = @directory
    report = File.join(@directory, "qualification.json")
    File.write(report, "previous success")
    @contract.fetch("fonts").fetch("arial_regular")["sha256"] = "0" * 64
    contract_path = File.join(@directory, "contract.json")
    File.write(contract_path, JSON.generate(@contract))
    script = File.expand_path("../scripts/qualify_fonts.rb", __dir__)
    _stdout, stderr, status = Open3.capture3(RbConfig.ruby, script, contract_path)
    expect(status.exitstatus).to eq(1)
    expect(stderr).to include("File checksum mismatch")
    expect(File.exist?(report)).to be(false)
  end

  it "qualifies all four fonts and five Ruby vectors in a fresh child without C inputs" do
    stdout, stderr, status = qualification_cli(@contract, @directory, "--ruby-only")
    expect(status.exitstatus).to eq(0), stderr
    result = JSON.parse(stdout)
    expect(result.fetch("mode")).to eq("ruby_only")
    expect(result.fetch("scope")).to start_with("Ruby glyph vectors only")
    expect(result.fetch("c_reference")).to include("status" => "not_run")
    expect(result.fetch("fonts").map { |font| font.fetch("role") }).to eq(described_class::ROLES)
    expect(result.fetch("fonts").map { |font| font.fetch("sha256") })
      .to eq(@contract.fetch("fonts").values.map { |font| font.fetch("sha256") })
    expect(result.fetch("ruby_vectors").map { |vector| vector.fetch("output") }).to eq(["אבגד", "“ƒΩ≈", "", "", ","])
    expect(JSON.parse(File.read(File.join(@directory, "qualification.json")))).to eq(result)
    expect(result.fetch("fonts").map { |font| font.fetch("pattern") })
      .to eq(["Arial", "Arial:weight=bold", "David", "David:weight=bold"])
    expect(result.fetch("fonts").map { |font| font.fetch("path") })
      .to eq(@contract.fetch("fonts").values.map { |font| File.realpath(font.fetch("path")) })
    expect(result.fetch("fonts").map { |font| font.fetch("cmap_sha256") })
      .to eq(@contract.fetch("fonts").values.map { |font| font.fetch("cmap_sha256") })
    expect(result).not_to have_key("fontconfig_sha256")
    expect(File.exist?(File.join(@directory, "fonts.conf"))).to be(false)
  end

  it "selects the requested regular face independently of contract order" do
    @contract["fonts"] = @contract.fetch("fonts").to_a.reverse.to_h
    provider = qualifier.font_provider
    expect(provider.call("Arial")).to eq(File.binread(@contract.fetch("fonts").fetch("arial_regular").fetch("path")))
    expect(provider.call("David")).to eq(File.binread(@contract.fetch("fonts").fetch("verdana_regular").fetch("path")))
  end

  it "preserves exact family and weight keys without shell or batch argument forwarding" do
    fonts = @contract.fetch("fonts")
    # Distinguish bold bytes from regular even though both meet the required mappings.
    { "Arial" => "arial_bold", "David" => "verdana_bold" }.each do |family, role|
      mappings = described_class::REQUIRED.fetch(family).merge(900 => 0x2603)
      fonts[role] = qualification_font(File.join(@directory, "#{family} bold.ttf"), mappings)
    end
    expect(Open3).not_to receive(:capture3)
    provider = qualifier.font_provider
    expect(provider.call("Arial:weight=bold")).to eq(File.binread(fonts.fetch("arial_bold").fetch("path")))
    expect(provider.call("David:weight=bold")).to eq(File.binread(fonts.fetch("verdana_bold").fetch("path")))
    expect(provider.call("Arial")).to eq(File.binread(fonts.fetch("arial_regular").fetch("path")))
    expect(provider.call("David")).to eq(File.binread(fonts.fetch("verdana_regular").fetch("path")))
  end

  it "reports the unexpected provider key instead of silently choosing Verdana" do
    provider = qualifier.font_provider
    expect { provider.call("unrecognized-family") }.to raise_error(KeyError, /unrecognized-family/)
    expect { provider.call("Arial:weight=unknown") }.to raise_error(KeyError, /Arial:weight=unknown/)
  end

  it "keeps the default pinned C hash check and removes stale reports on native failure" do
    native = File.join(@directory, "unqualified-reference")
    File.write(native, "a different native binary")
    @contract["c_reference"] = { "binary" => native, "library" => native }
    report = File.join(@directory, "qualification.json")
    File.write(report, "previous success")
    _stdout, stderr, status = qualification_cli(@contract, @directory)
    expect(status.exitstatus).to eq(1)
    expect(stderr).to include("File checksum mismatch for #{native}")
    expect(File.exist?(report)).to be(false)
  end

  it "removes a stale Ruby-only report when cmap validation fails" do
    report = File.join(@directory, "qualification.json")
    File.write(report, "previous success")
    @contract.fetch("fonts").fetch("verdana_bold")["cmap_sha256"] = "0" * 64
    _stdout, stderr, status = qualification_cli(@contract, @directory, "--ruby-only")
    expect(status.exitstatus).to eq(1)
    expect(stderr).to include("cmap checksum mismatch for verdana_bold")
    expect(File.exist?(report)).to be(false)
  end

  it "runs the native vectors in the default report mode" do
    configuration = File.join(@directory, "fonts.conf")
    @contract["output_directory"] = @directory
    previous = ENV.values_at("FONTCONFIG_FILE", "FONTCONFIG_PATH")
    allow(qualifier).to receive_messages(attest_fonts: [], ruby_vectors: [])
    expect(qualifier).to receive(:native_vectors)
      .with({ "FONTCONFIG_FILE" => configuration, "FONTCONFIG_PATH" => @directory })
      .and_return({ "fixtures" => [183, 185] })
    result = qualifier.probe
    expect(ENV.values_at("FONTCONFIG_FILE", "FONTCONFIG_PATH")).to eq(previous)
    expect(result.fetch("fontconfig_sha256")).to eq(Digest::SHA256.file(configuration).hexdigest)
    expect(result.fetch("mode")).to eq("full")
    expect(result.fetch("scope")).to start_with("Ruby and pinned C glyph vectors only")
    expect(result.fetch("c_reference")).to eq("fixtures" => [183, 185])
  end

  it "rejects unknown CLI options" do
    _stdout, stderr, status = qualification_cli(@contract, @directory, "--ruby-onyl")
    expect(status.exitstatus).to eq(1)
    expect(stderr).to include("invalid option: --ruby-onyl")
    expect(File.exist?(File.join(@directory, "qualification.json"))).to be(false)
  end

  it "rejects extra CLI arguments" do
    _stdout, stderr, status = qualification_cli(@contract, @directory, "unexpected")
    expect(status.exitstatus).to eq(1)
    expect(stderr).to include("Expected one contract path")
    expect(File.exist?(File.join(@directory, "qualification.json"))).to be(false)
  end
end
