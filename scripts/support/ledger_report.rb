# frozen_string_literal: true

require "leptris"
require "yaml"
require "eikogram/emfsvg"

module Eikogram
  module Emfsvg
    module LedgerReport
      REPORT_PATH = "docs/ledger/report.json"
      LEDGER_DIR = File.expand_path("../../data/ledger", __dir__).freeze
      GOLDEN_DIR = File.expand_path("../../spec/fixtures/emfsvg_golden", __dir__).freeze

      module_function

      def render_files(emf_paths, svg_paths = golden_paths)
        files = emf_paths.lazy.map { |path| Eikogram::Emf.parse(File.binread(path)) }
        render(Coverage.call(files), emf_paths.size, svg_paths)
      end

      def golden_paths
        Dir.glob(File.join(GOLDEN_DIR, "*.svg"))
      end

      def render(coverage, emf_count, svg_paths = golden_paths)
        report = {
          "emf_to_svg" => summarize(record_counts(coverage), "emf_to_svg", "records", emf_count),
          "svg_to_emf" => summarize(element_counts(svg_paths), "svg_to_emf", "elements", svg_paths.size)
        }
        Coverage.render(report)
      end

      def record_counts(coverage)
        counts = Hash.new(0)
        coverage.each_value do |group|
          group.each do |name, count|
            counts[name.delete_prefix("#{Eikogram::Emf::Emr::Binary::Records}::")] += count
          end
        end
        counts
      end

      def element_counts(paths)
        counts = Hash.new(0)
        paths.each do |path|
          document = Leptris::XML.parse(File.binread(path), options: Leptris::XML::ParseOptions.noblanks)
          count_elements(document.root, counts)
        end
        counts
      end

      # Count registered classes, including definitions and their nested images.
      # The document wrapper and pattern <use> references have no element class.
      def count_elements(node, counts)
        klass = Svg::Element::REGISTRY[node.name]
        counts[klass.name.delete_prefix("#{Svg::Elements}::")] += 1 if klass
        node.element_children.each { |child| count_elements(child, counts) }
      end

      def summarize(counts, direction, kind, fixtures)
        ledger = YAML.safe_load_file(File.join(LEDGER_DIR, "#{direction}.yml"))
        totals = ledger.values.to_h { |entry| [entry.fetch("status"), 0] }
        entries = counts.sort.to_h do |name, count|
          entry = ledger.fetch(name) { raise KeyError, "Missing #{name} in #{direction}.yml" }
          status = entry.fetch("status")
          totals[status] += count
          [name, { "count" => count, "status" => status }]
        end
        { "fixtures" => fixtures, kind => entries, "totals" => totals.sort.to_h }.sort.to_h
      end
    end
  end
end
