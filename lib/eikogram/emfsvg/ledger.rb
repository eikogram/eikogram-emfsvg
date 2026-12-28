# frozen_string_literal: true

require "yaml"

module Eikogram
  module Emfsvg
    # Static conversion targets, lossiness statuses and notes keyed by source name.
    module Ledger
      def self.emf_to_svg
        YAML.safe_load_file(File.expand_path("../../../data/ledger/emf_to_svg.yml", __dir__))
      end

      def self.svg_to_emf
        YAML.safe_load_file(File.expand_path("../../../data/ledger/svg_to_emf.yml", __dir__))
      end
    end
  end
end
