# frozen_string_literal: true

require "emfsvg/visitors"

module Emfsvg
  # Counts record occurrences, including no-op handlers, by wire class.
  # The metafile header is separate from its records and is not counted.
  module Coverage
    def self.call(metafiles)
      counts = { "handled" => {}, "unhandled" => {} }
      metafiles.each do |metafile|
        metafile.each do |record|
          klass = RecordAccess.wire_class(record)
          group = Visitors::EmrVisitor::HANDLERS.key?(klass) ? "handled" : "unhandled"
          counts[group][klass.name] = counts[group].fetch(klass.name, 0) + 1
        end
      end
      counts.transform_values { |records| records.sort.to_h }
    end
  end
end
