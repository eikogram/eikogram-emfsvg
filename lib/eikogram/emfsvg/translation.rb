# frozen_string_literal: true

module Eikogram
  module Emfsvg
    # SVG → EMF translation layer. Consumes Svg::* value objects,
    # produces an Eikogram::Emf::Model::Metafile via wire record construction.
    module Translation
      autoload :EmfRenderer, "eikogram/emfsvg/translation/emf_renderer"
      autoload :HeaderBuilder, "eikogram/emfsvg/translation/header_builder"
      autoload :RecordEmitter, "eikogram/emfsvg/translation/record_emitter"
      autoload :Context, "eikogram/emfsvg/translation/context"
      autoload :HandlerRegistry, "eikogram/emfsvg/translation/handler_registry"
      autoload :Handlers, "eikogram/emfsvg/translation/handlers"
      autoload :Scaler, "eikogram/emfsvg/translation/scaler"
      autoload :DecimalDetector, "eikogram/emfsvg/translation/decimal_detector"
      autoload :LocalOrigin, "eikogram/emfsvg/translation/local_origin"
    end
  end
end
