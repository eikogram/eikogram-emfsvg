# frozen_string_literal: true

# One-time migration of the frozen Ruby round-trip seeds. The regular
# regeneration command deliberately refuses changes to those seeds.
require_relative "../spec/support/parity_corpus"

corpus = Eikogram::Emfsvg::SpecSupport::ParityCorpus.new.verify!
manifest_path = Eikogram::Emfsvg::SpecSupport::ParityCorpus::MANIFEST_PATH
manifest = File.binread(manifest_path)
updates = corpus.fixtures.to_h do |entry|
  path = corpus.artifact_path(entry, "round_trip")
  svg = File.binread(path)
  root = /\A<\?xml [^>]+>\n<svg [^>]+ width="([\d.]+)" height="([\d.]+)">/.match(svg)
  abort "Unexpected SVG root in #{path}" unless root && !root[0].include?(" viewBox=")

  svg.insert(root.end(0) - 1, %( viewBox="0 0 #{root[1]} #{root[2]}"))
  entry.fetch("round_trip")["sha256"] = Digest::SHA256.hexdigest(svg)
  [path, svg]
end

# Preserve the manifest's comments, layout and all C reference hashes.
hashes = corpus.fixtures.to_h { |entry| entry.fetch("round_trip").values_at("path", "sha256") }
manifest.gsub!(%r{(  round_trip:\n    path: (spec/fixtures/emfsvg_golden/[^\n]+)\n    sha256: '?)\h{64}}) do
  "#{Regexp.last_match(1)}#{hashes.fetch(Regexp.last_match(2))}"
end
inventories = corpus.manifest.fetch("inventories")
inventories["round_trip_sha256"] = corpus.inventory_digest(["round_trip"])
inventories["aggregate_sha256"] = corpus.inventory_digest(%w[source golden round_trip])
manifest.gsub!(/(  (round_trip_sha256|aggregate_sha256): )\h{64}/) do
  "#{Regexp.last_match(1)}#{inventories.fetch(Regexp.last_match(2))}"
end
abort "Unexpected manifest layout" unless YAML.safe_load(manifest) == corpus.manifest

updates.each { |path, svg| File.binwrite(path, svg) }
File.binwrite(manifest_path, manifest)
corpus.class.new.verify!
