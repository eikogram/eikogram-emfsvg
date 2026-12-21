# frozen_string_literal: true

module Eikogram
  module Emfsvg
    # Pure SVG domain model. No EMF knowledge lives here.
    #
    # Svg::Parser consumes a leptris-parsed SVG document and produces
    # Svg::Document / Svg::Element value objects. Translation layer
    # (Eikogram::Emfsvg::Translation) consumes these.
    module Svg
      autoload :Document, "eikogram/emfsvg/svg/document"
      autoload :Element, "eikogram/emfsvg/svg/element"
      autoload :OpenElement, "eikogram/emfsvg/svg/element"
      autoload :Parser, "eikogram/emfsvg/svg/parser"
      autoload :AttributeParser, "eikogram/emfsvg/svg/attribute_parser"
      autoload :Color, "eikogram/emfsvg/svg/color"
      autoload :Paint, "eikogram/emfsvg/svg/paint"
      autoload :Stroke, "eikogram/emfsvg/svg/stroke"
      autoload :PathData, "eikogram/emfsvg/svg/path_data"
      autoload :TransformParser, "eikogram/emfsvg/svg/transform_parser"
      autoload :ClipPathRegistry, "eikogram/emfsvg/svg/clip_path_registry"
      autoload :Elements, "eikogram/emfsvg/svg/elements"
    end
  end
end

require "eikogram/emfsvg/svg/elements"
