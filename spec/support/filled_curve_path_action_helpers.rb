# frozen_string_literal: true

module Eikogram
  module Emfsvg
    module SpecSupport
      module FilledCurvePathActionHelpers
        def records_for(path)
          svg = %(<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20">#{path}</svg>)
          Eikogram::Emf.parse(Eikogram::Emfsvg.from_svg(svg)).records.map(&:wire)
        end
      end
    end
  end
end
