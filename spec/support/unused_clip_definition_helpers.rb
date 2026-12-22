# frozen_string_literal: true

module Eikogram
  module Emfsvg
    module SpecSupport
      module UnusedClipDefinitionHelpers
        def convert(body)
          bytes = Eikogram::Emfsvg.from_svg(%(<svg width="40" height="40">#{body}</svg>))
          [Eikogram::Emfsvg.from_bytes(bytes), Eikogram::Emf.parse(bytes).records.map(&:wire)]
        end
      end
    end
  end
end
