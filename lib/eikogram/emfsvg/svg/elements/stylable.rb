# frozen_string_literal: true

module Eikogram
  module Emfsvg
    module Svg
      module Elements
        # Common presentation attribute parsing shared by every shape.
        # Module function — call as `Stylable.parse_style(node)` from
        # an Element subclass's `.from_node` factory.
        #
        # Paint and Stroke are immutable value objects, and a drawing repeats
        # a handful of distinct fill/stroke combinations across thousands of
        # elements, so one instance per distinct attribute set is shared
        # instead of parsing and allocating the same objects for every
        # element.
        module Stylable
          # Distinct attribute sets remembered; past this, parsing falls back
          # to building a fresh pair, so a hostile document cannot grow it.
          PAINT_MEMO_LIMIT = 1024
          private_constant :PAINT_MEMO_LIMIT

          # The Context slot holding the calling Ractor's memo.
          PAINT_MEMO_KEY = :emfsvg_svg_paint_memo
          private_constant :PAINT_MEMO_KEY

          # CONTEXT: the memo of one Ractor. It grows while that Ractor parses
          # and carries its own lock, because every thread of a Ractor shares
          # the slot. A class-level memo would raise Ractor::IsolationError in
          # a worker, and a shared one would grow with every document any
          # Ractor ever parsed.
          class PaintMemo
            def initialize(limit)
              @limit = limit
              @pairs = {}
              @lock = Mutex.new
            end

            # The pair for +key+, building it with the block the first time
            # this Ractor asks for that key.
            def fetch(key)
              @pairs.fetch(key) { yield.tap { |pair| remember(key, pair) } }
            end

            private

            def remember(key, pair)
              @lock.synchronize { @pairs[key] = pair if @pairs.size < @limit }
            end
          end

          module_function

          def parse_style(node)
            fill, stroke = paints(
              node["fill"], node["stroke"], node["stroke-width"],
              node["stroke-dasharray"], node["stroke-linecap"], node["stroke-linejoin"],
              node["stroke-miterlimit"]
            )
            { fill: fill, stroke: stroke, clip_path: node["clip-path"] }
          end

          def paints(fill, stroke, width, dash_array, line_cap, line_join, miter_limit = nil)
            key = [fill, stroke, width, dash_array, line_cap, line_join, miter_limit].freeze
            paint_memo.fetch(key) do
              fill_paint = Svg::Paint.from_fill(fill)
              [
                fill_paint,
                Svg::Stroke.parse(stroke: stroke, width: width, dash_array: dash_array,
                                  line_cap: line_cap, line_join: line_join,
                                  miter_limit: miter_limit, fill: fill_paint)
              ].freeze
            end
          end

          # This Ractor's memo, built by the Ractor that first parses a style.
          def paint_memo
            Eikogram::Emfsvg.context.fetch(PAINT_MEMO_KEY) { PaintMemo.new(PAINT_MEMO_LIMIT) }
          end
          private_class_method :paint_memo
        end
      end
    end
  end
end
