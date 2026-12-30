# frozen_string_literal: true

# Run with bundle exec ruby scripts/regenerate_canonical.rb.
# The round-trip baselines are the pinned Ruby renderer bytes for these EMFs.
require "fileutils"
require_relative "../lib/eikogram/emfsvg"
require_relative "../spec/support/parity_corpus"

corpus = Eikogram::Emfsvg::SpecSupport::ParityCorpus.new
directory = File.expand_path("../spec/fixtures/canonical", __dir__)
FileUtils.mkdir_p(directory)

corpus.manifest.fetch("fixed_sample").each do |name|
  entry = corpus.fixtures.find { |fixture| fixture.fetch("name") == name }
  source = corpus.artifact_path(entry, "round_trip")
  svg = File.binread(source)
  unless Digest::SHA256.hexdigest(svg) == entry.fetch("round_trip").fetch("sha256")
    raise "Unexpected renderer bytes for #{name}"
  end

  File.binwrite(File.join(directory, "#{name}.svg"), Eikogram::Emfsvg::Canonical.call(svg))
end
