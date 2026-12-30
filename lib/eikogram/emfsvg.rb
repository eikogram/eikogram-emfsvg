# frozen_string_literal: true

require "eikogram-emf"

module Eikogram
  module Emfsvg
    autoload :VERSION, "eikogram/emfsvg/version"
    autoload :Error, "eikogram/emfsvg/error"
    autoload :FormatError, "eikogram/emfsvg/error"
    autoload :ParseError, "eikogram/emfsvg/error"
    autoload :RenderError, "eikogram/emfsvg/error"
    autoload :ResourceLimitError, "eikogram/emfsvg/error"
    autoload :Renderer, "eikogram/emfsvg/renderer"
    autoload :DeviceContext, "eikogram/emfsvg/device_context"
    autoload :ObjectTable, "eikogram/emfsvg/object_table"
    autoload :TransformStack, "eikogram/emfsvg/transform_stack"
    autoload :SvgBuilder, "eikogram/emfsvg/svg_builder"
    autoload :Options, "eikogram/emfsvg/options"
    autoload :DibDecoder, "eikogram/emfsvg/dib_decoder"
    autoload :PngEncoder, "eikogram/emfsvg/png_encoder"
    autoload :ClipRegion, "eikogram/emfsvg/clip_region"
    autoload :BsdRand, "eikogram/emfsvg/bsd_rand"
    autoload :FormatHelpers, "eikogram/emfsvg/format_helpers"
    autoload :GlyphIndexMapper, "eikogram/emfsvg/glyph_index_mapper"
    autoload :PngDecoder, "eikogram/emfsvg/png_decoder"
    autoload :DibEncoder, "eikogram/emfsvg/dib_encoder"
    autoload :Svg, "eikogram/emfsvg/svg"
    autoload :Translation, "eikogram/emfsvg/translation"
    autoload :DrawingHint, "eikogram/emfsvg/drawing_hint"
    autoload :RecordAccess, "eikogram/emfsvg/record_access"
    autoload :Native, "eikogram/emfsvg/native"
    autoload :Runtime, "eikogram/emfsvg/runtime"
    autoload :RuntimeSteps, "eikogram/emfsvg/runtime_steps"
    autoload :Coverage, "eikogram/emfsvg/coverage"
    autoload :Ledger, "eikogram/emfsvg/ledger"
    autoload :Canonical, "eikogram/emfsvg/canonical"
    autoload :Visitors, "eikogram/emfsvg/visitors"
    # Per-Ractor state (see Context: the context architecture)
    autoload :Context, "eikogram/emfsvg/context"

    const_get(:Error)

    class << self
      # The context of the calling Ractor: where CONTEXT state lives. Global
      # read-only content -- the shipped element and handler tables, the
      # encoding/colour tables, the record catalogues -- is not stored here:
      # it is deep-frozen with Ractor.make_shareable and shared with every
      # Ractor. See {Eikogram::Emfsvg::Context}.
      def context
        Context.current
      end

      # Whether the caller runs in the main Ractor. Ractor.main? arrived in
      # Ruby 3.4; Ractor.main is the 3.3-compatible spelling.
      def main_ractor?
        Ractor.current == Ractor.main
      end

      # Render an Eikogram::Emf::Model::Metafile to an SVG string.
      #
      # Options:
      #   namespace:  XML namespace prefix, e.g. "svg" (default: none)
      #   width:      override viewport width (default: from metafile header)
      #   height:     override viewport height
      #   verbose:    print record-by-record dispatch to STDERR (default: false)
      #   canonical:  normalize the finished SVG with Canonical.call (default: false)
      #   emf_plus:   attempt to render EMF+ records instead of EMF fallback
      #               (default: false — EMF+ is structured-parsed by emf but
      #               not yet rendered)
      def to_svg(metafile, **options)
        requested = Options.new(**options)
        svg = Renderer.call(metafile, requested)
        warn_skipped_records(metafile)
        requested.canonical ? Canonical.call(svg) : svg
      rescue Eikogram::Emf::Error => e
        reraise_upstream_error(e)
      end

      # Parse from bytes then render.
      def from_bytes(bytes, **options)
        check_input_size!(bytes.bytesize)
        to_svg(parse_metafile(bytes), **options)
      end

      # Parse from a file path then render.
      def from_file(path, **options)
        check_input_size!(File.size(path))
        from_bytes(File.binread(path), **options)
      end

      # Translate an Svg::Document to EMF bytes.
      def to_emf(document)
        metafile = Translation::EmfRenderer.call(document)
        Eikogram::Emf.serialize(metafile)
      end

      # Parse SVG string and translate to EMF bytes.
      def from_svg(svg_string)
        to_emf(Svg::Parser.call(svg_string))
      end

      # Parse SVG from a file path and translate to EMF bytes.
      def from_svg_file(path)
        from_svg(File.read(path))
      end

      private

      def warn_skipped_records(metafile)
        return unless metafile.respond_to?(:diagnostics)

        skipped = metafile.diagnostics.select { |diagnostic| diagnostic.disposition == :skipped }
        return if skipped.empty?

        entries = skipped.sort_by(&:record_index).map do |diagnostic|
          "index=#{diagnostic.record_index},type=#{diagnostic.record_type}," \
            "code=#{diagnostic.record_code},offset=#{diagnostic.byte_offset}"
        end
        Kernel.warn("emfsvg: skipped EMF records: #{entries.join(';')}")
      end

      def reraise_upstream_error(error)
        raise error unless defined?(Eikogram::Emf::ResourceLimitError) && error.is_a?(Eikogram::Emf::ResourceLimitError)

        raise ResourceLimitError.new(resource: error.resource, limit: error.limit, actual: error.actual), cause: error
      end

      def check_input_size!(actual)
        limit = Eikogram::Emf::Emr::Parser::MAX_INPUT_BYTES
        return if actual <= limit

        raise ResourceLimitError.new(resource: :input_bytes, limit: limit, actual: actual)
      end

      def parse_metafile(bytes)
        Eikogram::Emf.parse(bytes)
      rescue Eikogram::Emf::FormatError, Eikogram::Emf::ParseError => e
        raise ParseError, e.message, cause: e
      rescue Eikogram::Emf::Error => e
        reraise_upstream_error(e)
      end
    end
  end
end
