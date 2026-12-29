# frozen_string_literal: true

module Eikogram
  module Emfsvg
    module Svg
      # Subclasses of Svg::Element for the supported SVG shape vocabulary.
      # Each subclass parses its typed attributes at construction time
      # (no leptris node is retained). Register in Svg::Element's
      # registry so Svg::Element.from_node dispatches correctly.
      module Elements
        autoload :Stylable, "eikogram/emfsvg/svg/elements/stylable"
        autoload :Rect, "eikogram/emfsvg/svg/elements/rect"
        autoload :Circle, "eikogram/emfsvg/svg/elements/circle"
        autoload :Ellipse, "eikogram/emfsvg/svg/elements/ellipse"
        autoload :Line, "eikogram/emfsvg/svg/elements/line"
        autoload :Polyline, "eikogram/emfsvg/svg/elements/polyline"
        autoload :Polygon, "eikogram/emfsvg/svg/elements/polygon"
        autoload :Path, "eikogram/emfsvg/svg/elements/path"
        autoload :Group, "eikogram/emfsvg/svg/elements/group"
        autoload :Defs, "eikogram/emfsvg/svg/elements/defs"
        autoload :ClipPath, "eikogram/emfsvg/svg/elements/clip_path"
        autoload :Text, "eikogram/emfsvg/svg/elements/text"
        autoload :Image, "eikogram/emfsvg/svg/elements/image"
        autoload :Pattern, "eikogram/emfsvg/svg/elements/pattern"
      end
    end
  end
end

# Eager-load element subclasses so they register with Svg::Element at
# require time. The registry dispatch (Svg::Element.for) relies on all
# subclasses having called Element.register() by the time parsing starts.
require "eikogram/emfsvg/svg/elements/stylable"
require "eikogram/emfsvg/svg/elements/rect"
require "eikogram/emfsvg/svg/elements/circle"
require "eikogram/emfsvg/svg/elements/ellipse"
require "eikogram/emfsvg/svg/elements/line"
require "eikogram/emfsvg/svg/elements/polyline"
require "eikogram/emfsvg/svg/elements/polygon"
require "eikogram/emfsvg/svg/elements/path"
require "eikogram/emfsvg/svg/elements/group"
require "eikogram/emfsvg/svg/elements/defs"
require "eikogram/emfsvg/svg/elements/clip_path"
require "eikogram/emfsvg/svg/elements/text"
require "eikogram/emfsvg/svg/elements/image"
require "eikogram/emfsvg/svg/elements/pattern"

# Load every element class so each registers, then seal the table: from here
# it is GLOBAL READ-ONLY -- one deep-frozen table for every Ractor -- and a
# later `Element.register` lands in the calling Ractor's own registry.
# Leaving the registrations until parse time would fill a class-level table
# from a worker Ractor, which cannot reach it.
Eikogram::Emfsvg::Svg::Element.seal_registry
