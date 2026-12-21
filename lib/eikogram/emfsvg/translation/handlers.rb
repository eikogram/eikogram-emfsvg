# frozen_string_literal: true

module Eikogram
  module Emfsvg
    module Translation
      # Handlers are stateless callables that translate one Svg::Element
      # subclass into EMF records, operating on a Context. They are
      # registered in a HandlerRegistry, keyed by element class.
      module Handlers
        autoload :SharedGdi, "eikogram/emfsvg/translation/handlers/shared_gdi"
        autoload :RectHandler, "eikogram/emfsvg/translation/handlers/rect_handler"
        autoload :EllipseHandler, "eikogram/emfsvg/translation/handlers/ellipse_handler"
        autoload :CircleHandler, "eikogram/emfsvg/translation/handlers/circle_handler"
        autoload :LineHandler, "eikogram/emfsvg/translation/handlers/line_handler"
        autoload :PolylineHandler, "eikogram/emfsvg/translation/handlers/polyline_handler"
        autoload :PolygonHandler, "eikogram/emfsvg/translation/handlers/polygon_handler"
        autoload :PathHandler, "eikogram/emfsvg/translation/handlers/path_handler"
        autoload :MappedCircularArc, "eikogram/emfsvg/translation/handlers/mapped_circular_arc"
        autoload :MappedArc, "eikogram/emfsvg/translation/handlers/mapped_arc"
        autoload :MappedPie, "eikogram/emfsvg/translation/handlers/mapped_pie"
        autoload :CircularArc, "eikogram/emfsvg/translation/handlers/circular_arc"
        autoload :EllipticalArc, "eikogram/emfsvg/translation/handlers/elliptical_arc"
        autoload :PathFlattener, "eikogram/emfsvg/translation/handlers/path_flattener"
        autoload :GroupHandler, "eikogram/emfsvg/translation/handlers/group_handler"
        autoload :TextHandler, "eikogram/emfsvg/translation/handlers/text_handler"
        autoload :ImageHandler, "eikogram/emfsvg/translation/handlers/image_handler"
        autoload :DefsHandler, "eikogram/emfsvg/translation/handlers/defs_handler"
        autoload :ClipPathHandler, "eikogram/emfsvg/translation/handlers/clip_path_handler"
      end
    end
  end
end
