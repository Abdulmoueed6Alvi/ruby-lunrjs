# frozen_string_literal: true

module Lunrjs
  # Which terms matched in which fields of a result, with the metadata that
  # was kept for them (for example positions). metadata is
  # { term => { field => { key => [values] } } }.
  class MatchData
    attr_reader :metadata

    def initialize(term = nil, field = nil, metadata = nil)
      cloned = {}
      (metadata || {}).each { |k, v| cloned[k] = v.dup }
      @metadata = {}
      @metadata[term] = { field => cloned } unless term.nil?
    end

    def combine(other)
      Util.js_keys(other.metadata).each do |term|
        fields = other.metadata[term]
        @metadata[term] ||= {}
        Util.js_keys(fields).each do |field|
          keys = fields[field]
          @metadata[term][field] ||= {}
          Util.js_keys(keys).each do |key|
            mine = @metadata[term][field]
            mine[key] = mine.key?(key) ? mine[key] + keys[key] : keys[key]
          end
        end
      end
    end

    def add(term, field, metadata)
      unless @metadata.key?(term)
        @metadata[term] = { field => metadata }
        return
      end
      unless @metadata[term].key?(field)
        @metadata[term][field] = metadata
        return
      end
      mine = @metadata[term][field]
      Util.js_keys(metadata).each do |key|
        mine[key] = mine.key?(key) ? mine[key] + metadata[key] : metadata[key]
      end
    end

    def to_h
      { "metadata" => @metadata }
    end
  end
end
