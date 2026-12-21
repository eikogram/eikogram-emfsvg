# frozen_string_literal: true

require "yaml"

module Emfsvg
  # Static lossiness ledger: a machine-readable statement of how each EMF
  # record class is represented in SVG (lossless, approximated or dropped).
  #
  # The data lives in lib/emfsvg/ledger/emf_to_svg.yml, keyed by the short
  # name of each Emf::Emr::Binary::Records class.
  #
  #   Emfsvg::Ledger.emf_to_svg.fetch("BitBlt").status  # => "approximated"
  class Ledger
    STATUSES = %w[lossless approximated dropped].freeze
    EMF_TO_SVG_PATH = File.expand_path("ledger/emf_to_svg.yml", __dir__)
    FIELDS = %w[status svg note].freeze

    # Raised when a ledger file is malformed.
    class InvalidError < Error; end

    # One record class and how it is represented in SVG.
    Entry = Struct.new(:record, :status, :svg, :note, keyword_init: true)

    class << self
      # The shipped EMF -> SVG ledger, loaded once.
      def emf_to_svg
        @emf_to_svg ||= load(EMF_TO_SVG_PATH)
      end

      # Load and validate a ledger file.
      def load(path)
        new(File.read(path), source: path)
      end
    end

    attr_reader :direction

    def initialize(yaml, source: "ledger")
      @source = source
      reject_duplicate_records(yaml)
      data = YAML.safe_load(yaml)
      invalid!("top level must be a mapping") unless data.is_a?(Hash)

      @direction = data["direction"]
      invalid!("direction must be a string") unless @direction.is_a?(String)
      @entries = build_entries(data["records"]).freeze
    end

    # All entries keyed by record class short name.
    def entries
      @entries.values
    end

    # Record class short names, sorted.
    def record_names
      @entries.keys.sort
    end

    def fetch(record_name)
      @entries.fetch(record_name)
    end

    def key?(record_name)
      @entries.key?(record_name)
    end

    # Entries with the given status.
    def with_status(status)
      entries.select { |entry| entry.status == status }
    end

    private

    def build_entries(records)
      invalid!("records must be a non-empty mapping") unless records.is_a?(Hash) && !records.empty?

      records.to_h do |name, fields|
        [name, build_entry(name, fields)]
      end
    end

    def build_entry(name, fields)
      invalid!("record name #{name.inspect} must be a string") unless name.is_a?(String)
      invalid!("#{name}: entry must be a mapping") unless fields.is_a?(Hash)

      unknown = fields.keys - FIELDS
      invalid!("#{name}: unknown fields #{unknown.join(', ')}") unless unknown.empty?
      FIELDS.each do |field|
        value = fields[field]
        invalid!("#{name}: #{field} must be a non-empty string") unless value.is_a?(String) && !value.strip.empty?
      end
      unless STATUSES.include?(fields["status"])
        invalid!("#{name}: status #{fields['status'].inspect} is not one of #{STATUSES.join(', ')}")
      end

      Entry.new(record: name, status: fields["status"], svg: fields["svg"], note: fields["note"]).freeze
    end

    # YAML silently keeps the last of duplicate keys; check the node tree so
    # each record class has exactly one entry.
    def reject_duplicate_records(yaml)
      root = YAML.parse(yaml)&.root
      return unless root.is_a?(Psych::Nodes::Mapping)

      records = mapping_value(root, "records")
      return unless records.is_a?(Psych::Nodes::Mapping)

      names = records.children.each_slice(2).map { |key, _value| key.value if key.is_a?(Psych::Nodes::Scalar) }
      duplicates = names.compact.tally.select { |_name, count| count > 1 }.keys
      invalid!("duplicate entries for #{duplicates.join(', ')}") unless duplicates.empty?
    end

    def mapping_value(mapping, key)
      mapping.children.each_slice(2) do |k, v|
        return v if k.is_a?(Psych::Nodes::Scalar) && k.value == key
      end
      nil
    end

    def invalid!(message)
      raise InvalidError, "#{@source}: #{message}"
    end
  end
end
