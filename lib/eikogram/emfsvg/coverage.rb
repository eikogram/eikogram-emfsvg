# frozen_string_literal: true

require "json"

module Eikogram
  module Emfsvg
    # Conversion coverage: what a render did with each EMF record class.
    #
    # Coverage.call counts record occurrences across a corpus, including
    # no-op handlers, by wire class. The metafile header is separate from its
    # records and is not counted. With elements: true, render each metafile
    # and count opening tags by the record that emitted them. Classes that
    # emit nothing have an empty map. The committed report lives at REPORT_PATH
    # and is refreshed with `rake coverage:report` over the pinned parity
    # corpus.
    module Coverage
      autoload :Recorder, "eikogram/emfsvg/coverage/recorder"

      REPORT_PATH = "docs/coverage/emf_records.json"

      module_function

      def call(metafiles, elements: false)
        recorder = Recorder.new
        metafiles.each do |metafile|
          if elements
            Renderer.call(metafile, Options.new, recorder: recorder)
          else
            metafile.each do |record|
              klass = RecordAccess.wire_class(record)
              recorder.record(klass, handled: Visitors::EmrVisitor::HANDLERS.key?(klass))
            end
          end
        end
        report_counts(recorder, elements: elements)
      end

      def report_counts(recorder, elements:)
        counts = { "handled" => {}, "unhandled" => {} }
        counts["elements"] = {} if elements
        recorder.wire_classes.sort_by(&:name).each do |klass|
          entry = recorder[klass]
          counts["handled"][klass.name] = entry.handled if entry.handled.positive?
          counts["unhandled"][klass.name] = entry.unhandled if entry.unhandled.positive?
          counts["elements"][klass.name] = entry.elements.sort.to_h if elements
        end
        counts
      end
      private_class_method :report_counts

      # The report for the EMF files at `paths`, as the bytes written to
      # REPORT_PATH. Files are parsed one at a time.
      def render_files(paths)
        metafiles = paths.lazy.map { |path| Eikogram::Emf.parse(File.binread(path)) }
        render(call(metafiles, elements: true))
      end

      def render(report)
        "#{JSON.pretty_generate(report)}\n"
      end
    end
  end
end
