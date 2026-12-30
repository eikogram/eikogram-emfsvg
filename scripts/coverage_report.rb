# frozen_string_literal: true

# EMF→SVG coverage report: converts every corpus EMF with one shared
# Eikogram::Emfsvg::Coverage::Recorder and writes the merged counts as
# deterministic JSON (sorted keys, no paths, no timestamps).
#
# Usage:
#   bundle exec ruby scripts/coverage_report.rb [OUTPUT.json]
#   bundle exec rake coverage:emf[OUTPUT.json]
#
# With EMF_FIXTURE_ROOT set, the corpus is the 208 accepted fixtures resolved
# and verified by spec/support/parity_corpus.rb. Without it the report covers
# spec/fixtures/image1.emf only. See spec/fixtures/README.adoc.

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
$LOAD_PATH.unshift(File.expand_path("../spec", __dir__))
require "eikogram/emfsvg"
require "fileutils"
require "json"
require "support/parity_corpus"

module Eikogram
  module Emfsvg
    # Builds and writes the EMF→SVG coverage report.
    module CoverageReport
      FALLBACK_EMF = File.expand_path("../spec/fixtures/image1.emf", __dir__).freeze
      DEFAULT_OUTPUT = "tmp/coverage/emf_to_svg.json"

      class << self
        # EMF paths to report on: the parity corpus when EMF_FIXTURE_ROOT is
        # set, otherwise the bundled fallback fixture.
        def corpus_paths(env = ENV)
          root = env["EMF_FIXTURE_ROOT"]
          return [FALLBACK_EMF] if root.nil? || root.empty?

          SpecSupport::ParityCorpus.new(root: root).source_paths
        end

        # @param paths [Array<String>] EMF files to convert
        # @return [Hash] report data with string keys, sorted at every level
        def build(paths)
          recorder = Coverage::Recorder.new
          paths.each { |path| Emfsvg.from_file(path, recorder: recorder) }
          report(recorder.to_h, paths.length)
        end

        # @return [String] the report as pretty JSON ending in a newline
        def to_json(report)
          "#{JSON.pretty_generate(report)}\n"
        end

        def write(path, paths: corpus_paths)
          FileUtils.mkdir_p(File.dirname(path))
          File.write(path, to_json(build(paths)))
          path
        end

        private

        def report(counts, fixture_count)
          records = deep_stringify(counts)
          sort_keys({ "fixture_count" => fixture_count,
                      "records" => records.transform_values { |entry| entry.slice("seen", "handled", "unhandled") },
                      "record_elements" => records.transform_values { |entry| entry.fetch("elements") },
                      "totals" => totals(records),
                      "unexercised_handlers" => unexercised(records) })
        end

        # Sorts hash keys at every level; arrays keep their own order.
        def sort_keys(value)
          case value
          when Hash then value.sort.to_h { |key, inner| [key, sort_keys(inner)] }
          else value
          end
        end

        def totals(records)
          %w[seen handled unhandled].to_h { |key| [key, records.values.sum { |entry| entry.fetch(key) }] }
        end

        # HANDLERS entries whose record class was never handled in the corpus.
        def unexercised(records)
          names = Visitors::EmrVisitor::HANDLERS.keys.map { |klass| klass.name.split("::").last }
          names.uniq.sort.select { |name| records.fetch(name, {}).fetch("handled", 0).zero? }
        end

        def deep_stringify(value)
          case value
          when Hash then value.to_h { |key, inner| [key.to_s, deep_stringify(inner)] }
          else value
          end
        end
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.first || Eikogram::Emfsvg::CoverageReport::DEFAULT_OUTPUT
  begin
    Eikogram::Emfsvg::CoverageReport.write(output)
    puts "Wrote #{output}"
  rescue Eikogram::Emfsvg::SpecSupport::ParityCorpus::SetupError => e
    warn e.message
    exit 1
  end
end
