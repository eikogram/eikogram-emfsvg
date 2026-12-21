# frozen_string_literal: true

module Eikogram
  module Emfsvg
    module SpecSupport
      module EllipticalArcFallback
        module_function

        def flatten(data)
          commands = Eikogram::Emfsvg::Svg::PathData::Parser.parse(data)
          Eikogram::Emfsvg::Translation::Handlers::PathFlattener.flatten(commands).first
        end
      end
    end
  end
end
